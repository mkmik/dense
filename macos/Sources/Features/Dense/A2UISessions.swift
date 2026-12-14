import A2UICore
import A2UISwiftUI
import AppKit
import Combine
import Foundation
import Network
import OrderedJSON
import SwiftUI

/// The A2UI sessions of this app: one per Extension that has a Surface to show, over the
/// Unix socket the Extension listens on (t8y: the A2UI surfaces PRD).
///
/// Where a surface goes comes from dennet: a `Surface` of kind ui, a tab or a sidebar
/// section; what is in it comes from its Extension, as A2UI 1.0 JSON, one message per line. A session carries all of an
/// Extension's surfaces. It opens with a hello naming the surfaces it wants, and the Extension
/// answers each with a full `createSurface`; then it's plain A2UI both ways. Lines that are
/// objects with a "dense" key are dense's own: hello, and subscribe or unsubscribe as
/// surfaces come and go. Nothing is replayed after a restart: a new
/// connection asks for fresh snapshots.
///
/// An Extension's one "dense" message is the actions it publishes, the list sent last:
/// `{"dense":{"actions":[{"event":"removeWorktree","title":"Done","description":"…"}]}}`.
/// Each is in the command palette while a Space with one of its Surfaces is shown, and can be
/// bound with `keybind = KEY=extension:NAME:EVENT`; either sends `event` as a click would.
/// An action with `"opens": TRIGGER` sends nothing itself: it opens, in a sheet on the window
/// in front, the Modal whose trigger is the component TRIGGER, as a click on it does in the
/// panel. Its `event` still names it for key bindings, and is what an older dense sends.
///
/// Only the surfaces shown last are subscribed, as many as live-terminals in the config,
/// as with terminals: each costs the Extension a lookup and dense a schema check whenever
/// it changes. Those on screen always stay. An older one is unsubscribed, and subscribed
/// again the next time a view shows it.
@MainActor
final class A2UIHub: ObservableObject {
    static let shared = A2UIHub()

    /// Sessions by Extension id.
    @Published private(set) var sessions: [String: ExtensionSession] = [:]

    /// Surface names shown, the one shown last at the end; and how many views show each now.
    private var used: [String] = []
    private var showing: [String: Int] = [:]

    private var changes: AnyCancellable?

    private init() {
        let store = SpaceStore.shared
        changes = store.$extensions.combineLatest(store.$surfaces)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] extensions, surfaces in
                MainActor.assumeIsolated { self?.sync(extensions, surfaces) }
            }
    }

    /// A view shows the surface `name`: it is subscribed, if it wasn't, and kept.
    func appeared(_ name: String) {
        showing[name, default: 0] += 1
        used.removeAll { $0 == name }
        used.append(name)
        used = Self.trim(used, showing: Set(showing.keys), limit: (NSApp.delegate as? AppDelegate)?.ghostty.config.liveTerminals ?? 10)
        sync()
    }

    /// `used` without those shown longest ago, down to `limit`; those `showing` stay.
    static func trim(_ used: [String], showing: Set<String>, limit: Int) -> [String] {
        var used = used
        while used.count > limit, let old = used.firstIndex(where: { !showing.contains($0) }) {
            used.remove(at: old)
        }
        return used
    }

    /// A view no longer shows the surface `name`. It stays subscribed until shown longest ago.
    func disappeared(_ name: String) {
        showing[name, default: 1] -= 1
        if showing[name] == 0 { showing[name] = nil }
    }

    // ponytail: first Surface by order; pick the one on screen if a Space ever has two.
    /// A key binding's click (the `extension` action): the event `event`, as a button of
    /// the Extension named `name` sends it, from that Extension's first Surface in the
    /// Space `space`. False when there is no such Surface or it isn't connected. An action
    /// that opens a sheet opens it instead.
    func click(extension name: String, event: String, space: String?) -> Bool {
        let store = SpaceStore.shared
        guard let space = space.flatMap({ store.spaces[$0] }),
              let surface = space.shown(Array(store.surfaces.values)).first(where: { $0.spec.ui?.extension == name }),
              let owner = surface.uiExtension, let session = sessions[owner], session.connected
        else { return false }
        if let trigger = session.actions.first(where: { $0.event == event })?.opens {
            return session.open(trigger: trigger, surface: surface.metadata.name)
        }
        session.click(event, surface: surface.metadata.name)
        return true
    }

    private func sync() {
        let store = SpaceStore.shared
        sync(store.extensions, store.surfaces)
    }

    private func sync(_ extensions: [String: DennetExtension], _ surfaces: [String: Surface]) {
        // The Extensions with surfaces, and the names of their surfaces shown last.
        var wanted: [String: Set<String>] = [:]
        for surface in surfaces.values {
            guard let owner = surface.uiExtension else { continue }
            let name = surface.metadata.name
            wanted[owner, default: []].formUnion(used.contains(name) ? [name] : [])
        }
        for (id, session) in sessions where extensions[id] == nil {
            session.close()
            sessions[id] = nil
        }
        for (id, ext) in extensions {
            let names = wanted[id, default: []]
            if let session = sessions[id] {
                session.sync(endpoint: ext.spec.endpoint, surfaces: names)
            } else if wanted[id] != nil {
                let session = ExtensionSession(namespace: ext.metadata.namespace ?? "default", endpoint: ext.spec.endpoint)
                sessions[id] = session
                session.sync(endpoint: ext.spec.endpoint, surfaces: names)
            }
        }
    }
}

/// One A2UI session with one Extension. Surfaces stay as they were while it is disconnected;
/// views grey them out and turn their inputs off. It dials again every two seconds.
@MainActor
final class ExtensionSession: ObservableObject {
    let namespace: String
    private(set) var endpoint: String

    /// Whether the socket is connected, and the hello sent.
    @Published private(set) var connected = false

    /// The actions the Extension publishes on this connection.
    @Published private(set) var actions: [ExtensionAction] = []

    /// Draws the surfaces. A new one for each connection, so the snapshots that come then
    /// create surfaces afresh; the old one is kept until then, to show while disconnected.
    @Published private(set) var processor: MessageProcessor

    /// What went wrong with a surface's messages last, by surface name. Cleared when the
    /// surface is asked for again.
    @Published private(set) var errors: [String: String] = [:]

    /// The catalogs the surfaces may use: the basic catalog, and dense's own on top of it.
    let catalogs: [Catalog<ComponentImplementation>]

    /// The surfaces to show, and those asked for on the current connection.
    private var wanted: Set<String> = []
    private var subscribed: Set<String> = []
    private var conn: NWConnection?
    private var buffer = Data()
    private var closed = false
    /// When each surface was last asked for again after an error, so a surface the Extension
    /// keeps getting wrong is asked for every 10 s at most.
    private var resynced: [String: Date] = [:]
    private let urlOpener = A2UIURLOpener()

    /// Names this app to Extensions, which may use it to tell frontends apart.
    private static let frontendID = "dense-\(UUID().uuidString)"

    init(namespace: String, endpoint: String) {
        self.namespace = namespace
        self.endpoint = endpoint
        catalogs = DenseCatalog.catalogs(namespace: namespace, urlOpener: urlOpener)
        processor = MessageProcessor(catalogs: catalogs)
    }

    /// Shows `surfaces`, by name, and only those, from the Extension at `endpoint`.
    func sync(endpoint: String, surfaces: Set<String>) {
        let old = wanted
        wanted = surfaces
        if endpoint != self.endpoint {
            self.endpoint = endpoint
            conn?.cancel()
            conn = nil
            connected = false
        }
        if connected {
            for name in subscribed.subtracting(surfaces) {
                send(["unsubscribe": ["surfaceId": name]])
                deleteLocally(name)
            }
            for name in surfaces.subtracting(subscribed) { send(["subscribe": ["surfaceId": name]]) }
            subscribed = surfaces
        } else {
            for name in old.subtracting(surfaces) { deleteLocally(name) }
        }
        if conn == nil && !surfaces.isEmpty { connect() }
    }

    /// Stops for good: the Extension is gone.
    func close() {
        closed = true
        conn?.cancel()
        conn = nil
        connected = false
    }

    private func connect() {
        guard !closed else { return }
        let c = NWConnection(to: .unix(path: endpoint), using: .tcp)
        conn = c
        c.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated { self?.changed(c, state) }
        }
        c.start(queue: .main)
    }

    private func changed(_ c: NWConnection, _ state: NWConnection.State) {
        guard c === conn else { return }
        switch state {
        case .ready:
            buffer = Data()
            errors = [:]
            actions = []
            resynced = [:]
            let processor = MessageProcessor(catalogs: catalogs)
            processor.outboundListener = { [weak self] message in
                MainActor.assumeIsolated { self?.outbound(message) }
            }
            self.processor = processor
            subscribed = wanted
            let capabilities = (try? processor.getRendererCapabilities(options: .init(protocolVersion: .v10)))
                .flatMap { try? JSONEncoder().encode($0) }
                .flatMap { try? JSONSerialization.jsonObject(with: $0) } ?? [:]
            send(["hello": ["frontendId": Self.frontendID, "rendererCapabilities": capabilities, "surfaces": wanted.sorted()]])
            connected = true
            receive(c)
        case .waiting, .failed:
            // No one listening (yet): try again, as with a dropped connection.
            c.cancel()
        case .cancelled:
            conn = nil
            connected = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.conn == nil, !self.wanted.isEmpty else { return }
                    self.connect()
                }
            }
        default:
            break
        }
    }

    private func receive(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, done, error in
            MainActor.assumeIsolated {
                guard let self, c === self.conn else { return }
                if let data { self.buffer.append(data) }
                while let newline = self.buffer.firstIndex(of: UInt8(ascii: "\n")) {
                    let line = Data(self.buffer[..<newline])
                    self.buffer.removeSubrange(...newline)
                    self.handle(line)
                }
                if done || error != nil { return c.cancel() }
                self.receive(c)
            }
        }
    }

    /// One line from the Extension. A2UI lines go to the processor untouched.
    private func handle(_ line: Data) {
        guard !line.allSatisfy({ $0 == UInt8(ascii: " ") || $0 == UInt8(ascii: "\r") }),
              let json = try? JSONDecoder().decode(JSONValue.self, from: line) else { return }
        // dense's own messages: the Extension's actions.
        if let dense = json.objectValue?["dense"] {
            if let list = dense.objectValue?["actions"], let data = try? JSONEncoder().encode(list),
               let actions = try? JSONDecoder().decode([ExtensionAction].self, from: data) {
                self.actions = actions
            }
            return
        }
        // A fresh snapshot clears what went wrong before.
        if let name = json.objectValue?["createSurface"]?.objectValue?["surfaceId"]?.stringValue { errors[name] = nil }
        try? processor.processMessages(json)
    }

    /// A message for the Extension: an action, a function call or its answer, or an error.
    /// An action marks its window as the one the surface's next ShowRequest is for. An error
    /// about a surface shows on it, and asks for the surface again.
    private func outbound(_ message: RendererToAgentMessage) {
        // An action is a click, in the window in front: a ShowRequest the Extension makes
        // of it is for that window.
        if case .action(let action) = message {
            DenseCatalog.keyController?.spaceTabs.clicked(objectID(namespace, action.surfaceID))
        }
        if case .error(let error) = message {
            let fields = (try? JSONEncoder().encode(error)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            guard let name = fields?["surfaceId"] as? String, wanted.contains(name) else { return }
            errors[name] = fields?["message"] as? String ?? "Error"
            resync(name)
        }
        guard let data = try? JSONEncoder().encode(message) else { return }
        conn?.send(content: data + Data("\n".utf8), completion: .idempotent)
    }

    /// Sends the action `event` on the surface `name`, as a click on a button whose
    /// action is that event, without context, does.
    func click(_ event: String, surface name: String) {
        let action = RendererAction(name: event, surfaceID: name, sourceComponentID: "keybind",
                                    timestamp: ISO8601DateFormatter().string(from: Date()), context: [:], version: .v10)
        outbound(.action(action))
    }

    /// Opens the Modal of the surface `name` whose trigger is the component `trigger`, in a
    /// sheet on the window in front, as a click on the trigger does in the panel. False when
    /// there is no such Modal, or the window already shows a sheet.
    func open(trigger: String, surface name: String) -> Bool {
        guard let model = processor.surfaceGroupModel[name], let window = DenseCatalog.keyController?.window,
              window.attachedSheet == nil, let modal = Self.modal(trigger: trigger, in: model.rootNode)
        else { return false }
        let sheet = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        sheet.isReleasedWhenClosed = false
        let host = NSHostingController(rootView: ModalSheet(model: model, modalID: modal.id, trigger: trigger, catalogs: catalogs) {
            [weak window, weak sheet] in
            if let sheet { window?.endSheet(sheet) }
        })
        host.sizingOptions = [.preferredContentSize]
        sheet.contentViewController = host
        window.beginSheet(sheet)
        // A SwiftUI .sheet, as the panel's Modal opens, puts the focus in its first field; a
        // sheet of our own must do it itself, once SwiftUI has drawn the content.
        DispatchQueue.main.async { [weak sheet] in
            guard let sheet, let field = sheet.contentView.flatMap(Self.firstField) else { return }
            sheet.makeFirstResponder(field)
        }
        return true
    }

    // ponytail: first by view order, not on screen; use the key view loop if a Modal ever
    // puts a field before another in its views but below it on screen.
    /// The first view under `view` that one can type into.
    private static func firstField(_ view: NSView) -> NSView? {
        if let field = view as? NSTextField, field.isEditable { return field }
        if let text = view as? NSTextView, text.isEditable { return text }
        return view.subviews.lazy.compactMap(firstField).first
    }

    /// The Modal whose trigger is the component `trigger`, under `node`.
    static func modal(trigger: String, in node: Node?) -> Node? {
        guard let node else { return nil }
        if node.type == "Modal", node.child(for: "trigger")?.id == trigger { return node }
        return node.allChildNodes.lazy.compactMap { modal(trigger: trigger, in: $0) }.first
    }

    /// Asks for a surface again: drops it here, then unsubscribes and subscribes, which
    /// makes the Extension send a full snapshot.
    private func resync(_ name: String) {
        guard connected, Date().timeIntervalSince(resynced[name] ?? .distantPast) > 10 else { return }
        resynced[name] = Date()
        deleteLocally(name)
        send(["unsubscribe": ["surfaceId": name]])
        send(["subscribe": ["surfaceId": name]])
    }

    private func deleteLocally(_ name: String) {
        guard processor.surfaceGroupModel[name] != nil,
              let json = try? JSONDecoder().decode(JSONValue.self, from: JSONSerialization.data(withJSONObject: [
                  "version": "1.0", "deleteSurface": ["surfaceId": name],
              ])) else { return }
        try? processor.processMessages(json)
    }

    /// Sends one of dense's own messages.
    private func send(_ message: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: ["dense": message], options: .withoutEscapingSlashes) else { return }
        conn?.send(content: data + Data("\n".utf8), completion: .idempotent)
    }
}

/// An action an Extension publishes: the event a click on one of its buttons sends, with a
/// title for the command palette. With `opens`, it opens the Modal that component triggers.
struct ExtensionAction: Decodable, Equatable {
    let event: String
    let opens: String?
    let title: String
    let description: String?
}
