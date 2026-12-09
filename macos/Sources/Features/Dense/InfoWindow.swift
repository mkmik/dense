import AppKit
import Combine
import SwiftUI

/// Get Info for a Space or a Surface: a window like Finder's Info window that shows every
/// field of the dennet object and lets you change them. Which fields there are, their types
/// and their help come from dennet's OpenAPI schema, so it shows fields that are not set too,
/// and fields dense itself doesn't know about. The fields are read-only until you click the
/// pen, so a stray click or keystroke changes nothing. A change is saved when you press
/// Return or leave the field, as in Finder. The window reloads when the object changes in dennet.
/// Get Info again on the same object brings its window to the front.
@MainActor
enum InfoWindow {
    private static var windows: [String: NSWindow] = [:]

    static func show(_ space: Space) {
        show(space, resource: "spaces", kind: "Space",
             changes: SpaceStore.shared.$spaces.map { $0[space.id] }.removeDuplicates().map { _ in () }.eraseToAnyPublisher())
    }

    static func show(_ surface: Surface) {
        show(surface, resource: "surfaces", kind: "Surface",
             changes: SpaceStore.shared.$surfaces.map { $0[surface.id] }.removeDuplicates().map { _ in () }.eraseToAnyPublisher())
    }

    private static func show(_ object: some DennetObject, resource: String, kind: String, changes: AnyPublisher<Void, Never>) {
        let id = "\(resource)/\(object.id)"
        if let window = windows[id] { return window.makeKeyAndOrderFront(nil) }
        let meta = object.metadata
        let model = InfoModel(
            kind: kind,
            path: "/apis/den.mkm.pub/v1alpha1/namespaces/\(meta.namespace ?? "default")/\(resource)/\(meta.name)",
            changes: changes)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.contentViewController = NSHostingController(rootView: InfoView(model: model))
        window.setContentSize(NSSize(width: 380, height: 600))
        window.title = "\(meta.name) Info"
        window.isReleasedWhenClosed = false
        window.center()
        windows[id] = window
        var token: NSObjectProtocol?
        token = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
            MainActor.assumeIsolated { windows[id] = nil }
            if let token { NotificationCenter.default.removeObserver(token) }
        }
        window.makeKeyAndOrderFront(nil)
    }
}

/// The object as dennet has it, as JSON, and dennet's schema for it.
@MainActor
final class InfoModel: ObservableObject {
    let kind: String
    let path: String
    @Published private(set) var object: [String: Any]?
    /// Why the last load or change failed, or nil.
    @Published var problem: String?
    /// Whether the fields can be changed: off until the pen is clicked.
    @Published var editing = false
    private var watch: AnyCancellable?

    /// dennet's OpenAPI schemas by name, fetched once; empty if dennet has none to give.
    private static var schemas: [String: Any]?

    init(kind: String, path: String, changes: AnyPublisher<Void, Never>) {
        self.kind = kind
        self.path = path
        // The store's lists send their value when subscribed to, so this loads it too.
        watch = changes.sink { [weak self] in Task { await self?.load() } }
    }

    func load() async {
        let store = SpaceStore.shared
        if Self.schemas == nil {
            let data = try? await store.request("GET", "/openapi/v3/apis/den.mkm.pub/v1alpha1")
            let doc = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            Self.schemas = (doc?["components"] as? [String: Any])?["schemas"] as? [String: Any] ?? [:]
        }
        do {
            object = try JSONSerialization.jsonObject(with: try await store.request("GET", path)) as? [String: Any]
        } catch {
            problem = error.localizedDescription
        }
    }

    /// Sets the field at `keys` (as in ["spec", "web", "url"]) with a merge patch; NSNull
    /// removes it. Then loads the object again, to show what dennet kept.
    func set(_ keys: [String], _ value: Any) {
        let patch = keys.reversed().reduce(value) { [$1: $0] } as? [String: Any]
        Task {
            do {
                _ = try await SpaceStore.shared.request("PATCH", path, json: patch, contentType: "application/merge-patch+json")
                problem = nil
            } catch {
                problem = "\(keys.joined(separator: ".")): \(error.localizedDescription)"
            }
            await load()
        }
    }

    /// The schema of this kind of object: the one dennet tags with its kind.
    var root: [String: Any] {
        let schemas = Self.schemas ?? [:]
        return schemas.values.lazy.compactMap { $0 as? [String: Any] }.first { schema in
            (schema["x-kubernetes-group-version-kind"] as? [[String: Any]] ?? []).contains {
                $0["kind"] as? String == self.kind && $0["version"] as? String == "v1alpha1"
            }
        } ?? [:]
    }

    /// A schema with its reference followed, keeping its own description.
    func resolve(_ schema: Any?) -> [String: Any] {
        var schema = schema as? [String: Any] ?? [:]
        let ref = schema["$ref"] as? String ?? (schema["allOf"] as? [[String: Any]])?.first?["$ref"] as? String
        if let ref, let target = Self.schemas?[String(ref.split(separator: "/").last ?? "")] as? [String: Any] {
            schema = target.merging(schema.filter { $0.key == "description" }) { $1 }
        }
        return schema
    }

    /// The fields of an object schema, resolved, by name.
    func properties(_ schema: [String: Any]) -> [String: [String: Any]] {
        (schema["properties"] as? [String: Any] ?? [:]).mapValues(resolve)
    }
}

/// How a field's value is shown in a text field, and read back from one, by its schema's type.
enum InfoValue {
    struct Invalid: LocalizedError {
        let errorDescription: String?
    }

    static func format(_ value: Any?, type: String?, items: String? = nil) -> String {
        guard let value, !(value is NSNull) else { return "" }
        switch (type, value) {
        case ("string", let s as String): return s
        case ("array", let list as [String]) where items == "string": return list.joined(separator: ", ")
        case (_, let n as NSNumber) where type == "integer" || type == "number": return n.stringValue
        default:
            let data = try? JSONSerialization.data(
                withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys, .withoutEscapingSlashes])
            return data.flatMap { String(bytes: $0, encoding: .utf8) } ?? "\(value)"
        }
    }

    /// The value typed, or NSNull, which removes the field, for an empty field.
    static func parse(_ text: String, type: String?, items: String? = nil) throws -> Any {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return NSNull() }
        switch type {
        case "string":
            return text
        case "integer":
            guard let n = Int(trimmed) else { throw Invalid(errorDescription: "\"\(trimmed)\" is not a whole number") }
            return n
        case "number":
            guard let n = Double(trimmed) else { throw Invalid(errorDescription: "\"\(trimmed)\" is not a number") }
            return n
        case "array" where items == "string":
            let list = trimmed.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return list.isEmpty ? NSNull() : list
        default:
            do {
                return try JSONSerialization.jsonObject(with: Data(trimmed.utf8), options: .fragmentsAllowed)
            } catch {
                throw Invalid(errorDescription: "Not JSON: \(trimmed)")
            }
        }
    }
}

private struct InfoView: View {
    @ObservedObject var model: InfoModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let object = model.object {
                    content(object)
                } else if model.problem == nil {
                    ProgressView().frame(maxWidth: .infinity)
                }
                if let problem = model.problem {
                    Text(problem).foregroundStyle(.red).textSelection(.enabled)
                }
            }
            .padding(14)
        }
        .font(.system(size: 11))
        .frame(minWidth: 300, minHeight: 200)
    }

    @ViewBuilder
    private func content(_ object: [String: Any]) -> some View {
        let meta = object["metadata"] as? [String: Any] ?? [:]
        let spec = object["spec"] as? [String: Any] ?? [:]
        let status = object["status"] as? [String: Any] ?? [:]
        let schema = model.properties(model.root)
        let name = meta["name"] as? String ?? ""
        let modified = (meta["managedFields"] as? [[String: Any]] ?? []).compactMap { $0["time"] as? String }.max()

        HStack(spacing: 10) {
            Image(systemName: icon(spec)).font(.system(size: 30)).frame(width: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text((spec["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? name)
                    .font(.system(size: 13, weight: .semibold)).lineLimit(2)
                if let modified { Text("Modified: \(date(modified))").foregroundStyle(.secondary) }
            }
            Spacer()
            Button {
                // Leaving the field being typed in saves it, before it stops being a field.
                NSApp.keyWindow?.makeFirstResponder(nil)
                model.editing.toggle()
            } label: {
                Image(systemName: model.editing ? "pencil.circle.fill" : "pencil.circle").font(.system(size: 18))
            }
            .buttonStyle(.plain)
            .foregroundStyle(model.editing ? Color.accentColor : .secondary)
            .help(model.editing ? "Stop Editing" : "Edit")
        }
        Divider()

        InfoSection("General") {
            InfoGrid {
                row("Kind", model.kind)
                row("Name", name)
                row("Namespace", meta["namespace"] as? String)
                row("Created", (meta["creationTimestamp"] as? String).map(date))
                row("Deleted", (meta["deletionTimestamp"] as? String).map(date))
                row("UID", meta["uid"] as? String)
                row("Resource Version", meta["resourceVersion"] as? String)
            }
        }
        InfoSection("Spec") {
            InfoFields(model: model, keys: ["spec"], schema: schema["spec"] ?? [:], value: spec)
        }
        InfoSection("Labels") {
            InfoMap(model: model, keys: ["metadata", "labels"], value: meta["labels"] as? [String: String] ?? [:])
        }
        InfoSection("Annotations") {
            InfoMap(model: model, keys: ["metadata", "annotations"], value: meta["annotations"] as? [String: String] ?? [:])
        }
        if !status.isEmpty {
            InfoSection("Status") {
                InfoGrid {
                    ForEach(status.keys.sorted(), id: \.self) { key in
                        row(key, status[key] as? String ?? InfoValue.format(status[key], type: nil))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ label: String, _ value: String?) -> some View {
        if let value {
            GridRow {
                InfoLabel(label)
                Text(value).textSelection(.enabled)
            }
        }
    }

    private func icon(_ spec: [String: Any]) -> String {
        guard model.kind == "Surface" else { return "square.stack" }
        switch spec["kind"] as? String {
        case "web": return "globe"
        case "ui": return "square.grid.2x2"
        default: return "terminal"
        }
    }

    private func date(_ iso: String) -> String {
        (try? Date(iso, strategy: .iso8601)).map { $0.formatted(date: .abbreviated, time: .standard) } ?? iso
    }
}

/// A part of the window under a disclosure triangle, open at first, as in Finder.
private struct InfoSection<Content: View>: View {
    let title: String
    let content: Content
    @State private var open = true

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        DisclosureGroup(isExpanded: $open) {
            content.padding(.top, 4)
        } label: {
            Text(title + ":").font(.system(size: 11, weight: .semibold))
        }
    }
}

private struct InfoGrid<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 6, verticalSpacing: 5) { content }
    }
}

/// A field's name, in grey and right-aligned, as Finder's.
private struct InfoLabel: View {
    let text: String
    var help: String?

    init(_ text: String, help: String? = nil) {
        self.text = text
        self.help = help
    }

    var body: some View {
        Text(text + ":")
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .gridColumnAlignment(.trailing)
            .help(help ?? text)
    }
}

/// The fields of an object, at `keys`: those in its schema and any others it has.
private struct InfoFields: View {
    @ObservedObject var model: InfoModel
    let keys: [String]
    let schema: [String: Any]
    let value: [String: Any]

    var body: some View {
        let fields = model.properties(schema)
        InfoGrid {
            ForEach(Set(fields.keys).union(value.keys).sorted(), id: \.self) { name in
                let field = fields[name] ?? [:]
                GridRow {
                    InfoLabel(name, help: field["description"] as? String)
                    if field["properties"] != nil {
                        InfoFields(model: model, keys: keys + [name], schema: field, value: value[name] as? [String: Any] ?? [:])
                    } else {
                        InfoField(model: model, keys: keys + [name], schema: field, value: value[name])
                    }
                }
            }
        }
    }
}

/// One field: a checkbox for a boolean, else a text field, saved on Return or when left.
private struct InfoField: View {
    @ObservedObject var model: InfoModel
    let keys: [String]
    let schema: [String: Any]
    let value: Any?
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        let type = schema["type"] as? String
        let items = model.resolve(schema["items"])["type"] as? String
        if type == "boolean" {
            Toggle("", isOn: Binding(get: { value as? Bool ?? false }, set: { model.set(keys, $0 ? true : NSNull()) }))
                .labelsHidden()
                .controlSize(.small)
                .disabled(!model.editing)
        } else if !model.editing {
            Text(InfoValue.format(value, type: type, items: items))
                .textSelection(.enabled)
                .lineLimit(8)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            let shown = InfoValue.format(value, type: type, items: items)
            TextField(type == "array" && items == "string" ? "a, b, …" : "", text: $text, axis: .vertical)
                .lineLimit(1...8)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .focused($focused)
                .onAppear { text = shown }
                .onChange(of: shown) { _, new in if !focused { text = new } }
                .onChange(of: focused) { _, now in if !now { commit(shown, type, items) } }
                .onSubmit { commit(shown, type, items) }
        }
    }

    private func commit(_ shown: String, _ type: String?, _ items: String?) {
        guard text != shown else { return }
        do {
            model.set(keys, try InfoValue.parse(text, type: type, items: items))
        } catch {
            model.problem = "\(keys.joined(separator: ".")): \(error.localizedDescription)"
            text = shown
        }
    }
}

/// A map of strings, such as the annotations: a field per key, emptied to remove it, and a
/// field to add a key.
private struct InfoMap: View {
    @ObservedObject var model: InfoModel
    let keys: [String]
    let value: [String: String]
    @State private var newKey = ""

    var body: some View {
        InfoGrid {
            ForEach(value.keys.sorted(), id: \.self) { key in
                GridRow {
                    InfoLabel(key)
                    InfoField(model: model, keys: keys + [key], schema: ["type": "string"], value: value[key])
                }
            }
            if model.editing {
                GridRow {
                    Color.clear.frame(width: 0, height: 0).gridColumnAlignment(.trailing)
                    TextField("Add a key", text: $newKey)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .onSubmit {
                            let key = newKey.trimmingCharacters(in: .whitespaces)
                            guard !key.isEmpty else { return }
                            model.set(keys + [key], "")
                            newKey = ""
                        }
                }
            }
        }
    }
}
