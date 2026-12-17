import AppKit
import Combine
import Foundation
import Network

struct ObjectMeta: Decodable, Equatable {
    var name: String
    var namespace: String?
    var annotations: [String: String]?
    /// Set once the object is deleted. dennet keeps it a while (a minute) so that it can be
    /// brought back by creating it again; dense treats it as gone.
    var deletionTimestamp: String?
}

/// An object stored in dennet (`den.mkm.pub/v1alpha1`). Only the fields dense uses are
/// decoded; other fields are ignored.
protocol DennetObject: Decodable, Equatable {
    var metadata: ObjectMeta { get }
}

extension DennetObject {
    /// "namespace/name", unique across namespaces.
    var id: String { objectID(metadata.namespace, metadata.name) }
}

func objectID(_ namespace: String?, _ name: String) -> String { "\(namespace ?? "")/\(name)" }

/// One node of the sidebar tree.
struct Space: DennetObject {
    struct Spec: Decodable, Equatable {
        var parent: String?
        var order: Int32?
        var title: String?
        var subtitle: String?
        var badges: [Badge]?
        var state: String?
        var collapsed: Bool?
        /// Free-form labels. Not shown; the sidebar filter can match them with "#tag".
        var tags: [String]?
        /// Where dens for this Space's tabs start; unset means the nearest Space above's.
        var workingDir: String?
        /// Archived Spaces are hidden from the sidebar and listed in Open Space (⌘K). dennet
        /// deletes an archived Space's tabs and Dens, and archives the Spaces under it.
        var archived: Bool?
        /// Other Spaces in the namespace shown under this one too, after its children.
        var gather: [String]?
    }

    struct Badge: Decodable, Equatable {
        var text: String
        var tone: String?
    }

    var metadata: ObjectMeta
    var spec: Spec

    /// The prefix of the annotations that link a Space to what it is about, one link
    /// each: `link.den.mkm.pub/review` for its worktree's PR or MR (dowt writes it),
    /// `link.den.mkm.pub/issue` for a ticket, and so on. The name after the "/" says what
    /// the link is; any tool, or anyone with `dennet annotate`, may write one. Pasting a
    /// link into Open Space (⌘K) or the sidebar filter finds the Space. Not shown.
    static let linkPrefix = "link.den.mkm.pub/"

    var links: [String] {
        (metadata.annotations ?? [:]).compactMap { key, value in
            let link = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return key.hasPrefix(Self.linkPrefix) && !link.isEmpty ? link : nil
        }
    }
}

/// Whether a pasted query finds link: the same link, or a page under it, so a PR's
/// "…/pull/12/files" or "…/pull/12#issuecomment-1" finds "…/pull/12", but "…/pull/123"
/// doesn't. Surrounding spaces and a trailing "/" don't count.
func matchesLink(_ query: some StringProtocol, _ link: String) -> Bool {
    let link = link.hasSuffix("/") ? String(link.dropLast()) : link
    let query = query.trimmingCharacters(in: .whitespaces)
    guard !link.isEmpty, query.hasPrefix(link) else { return false }
    return query.count == link.count || "/?#".contains(query[query.index(query.startIndex, offsetBy: link.count)])
}

/// One tab inside a Space.
struct Surface: DennetObject {
    struct Spec: Decodable, Equatable {
        /// The name of the Space this tab belongs to, in the same namespace.
        var space: String
        var order: Int32?
        var title: String?
        /// The name of the Surface of the same Space this tab is glued beside, on its right.
        /// See `Space.combos`.
        var beside: String?
        /// How much of the combo's width this tab takes when glued, in percent; nil is half.
        var width: Int32?
        /// Where it goes: nil or empty for a tab, else the name of a box of the sidebar
        /// (see `SidebarBox`).
        var placement: String?
        var kind: String?
        var terminal: Terminal?
        var web: Web?
        var ui: UI?
    }

    struct Terminal: Decodable, Equatable {
        /// The name of the Den to attach to, in the same namespace.
        var den: String
    }

    /// A web page, shown in a tab by `WebPage`. dennet sees that one of `url` and `html` is set.
    struct Web: Decodable, Equatable {
        /// The page to show. A file:// URL is a file on this Mac.
        var url: String?
        /// The page itself, shown instead of `url`, and again each time it changes.
        var html: String?
        /// Whether the tab is a browser: links open in it, and it has back, forward, reload
        /// and an address field. Without it the tab shows only this page.
        var navigation: Bool?
    }

    /// A Surface an Extension draws, with A2UI: its surface whose surfaceId is this
    /// Surface's name. Shown by `UIPage` in a tab, by `A2UIView` in the sidebar.
    struct UI: Decodable, Equatable {
        /// The name of the Extension, in the same namespace.
        var `extension`: String
    }

    var metadata: ObjectMeta
    var spec: Spec

    /// The id of the Extension that draws this Surface, for one of kind ui.
    var uiExtension: String? { spec.ui.map { objectID(metadata.namespace, $0.extension) } }

    /// The box of the sidebar it goes in, or nil for a tab.
    var box: String? { spec.placement.flatMap { $0.isEmpty ? nil : $0 } }

    /// Whether it goes in a box of the sidebar rather than in the tabs.
    var inSidebar: Bool { box != nil }

    /// Whether it is of a kind dense shows: terminal, web or ui.
    var drawable: Bool { spec.terminal != nil || spec.web != nil || spec.ui != nil }
}

/// A program in a tab, or an Extension, asking dense to show a Space, or a tab of one: the
/// `dense.mkm.pub/show` annotation on that tab's (or panel's) Surface, as JSON
/// `{"space": name, "surface": name, "at": time}`, names in the Surface's namespace. A
/// tab alone is enough; its Space is found from it. The time is there only so that every
/// request is a change to the annotation, even one asking for what the last one did.
///
/// Only the window that was just typed into the tab that asks, or that just clicked the panel
/// that asks, does what it says (see
/// `SpaceTabs.obeys`), so each window keeps showing what it shows otherwise. Nothing in
/// dennet says what a window shows.
struct ShowRequest: Decodable, Equatable {
    static let annotation = "dense.mkm.pub/show"

    /// The id of the Surface that asks.
    var from = ""
    /// The ids of the Space and the tab to show.
    var space: String?
    var surface: String?

    enum CodingKeys: CodingKey { case space, surface }

    init(space: String?, surface: String?) {
        self.space = space
        self.surface = surface
    }

    /// The request on a Surface, if it has one.
    init?(_ asking: Surface) {
        guard let json = asking.metadata.annotations?[Self.annotation],
              let names = try? JSONDecoder().decode(Self.self, from: Data(json.utf8)),
              names.space != nil || names.surface != nil else { return nil }
        let namespace = asking.metadata.namespace
        from = asking.id
        space = names.space.map { objectID(namespace, $0) }
        surface = names.surface.map { objectID(namespace, $0) }
    }
}

/// A terminal session, run by den. dense creates Dens and reads their status, which den
/// (or dennet) keeps up to date.
struct Den: DennetObject {
    struct Spec: Decodable, Equatable {
        /// The program and its arguments; nil runs the user's shell.
        var command: [String]?
    }

    struct Status: Decodable, Equatable {
        /// Pending, Running, Exited, Failed or Lost.
        var phase: String?
        /// den's control socket.
        var socket: String?
        /// Whether the terminal's title is one a coding agent sets. Kept instead of the title,
        /// which an agent animates while it works, so the Den only changes when this does.
        var agentTitle = false
        /// What the program says it is doing (OSC 7501, den's `status.programStatus`), as the
        /// state dots of its records, empty when it says nothing. Kept instead of the records,
        /// whose messages and progress change while it works, so the Den only changes when
        /// the dots do. A working record with an id is not here but in `background`.
        var programs: Set<String> = []
        /// The most urgent of `programs` (see `Den.urgent`).
        var program: String? { Den.urgent(Array(programs)) }
        /// Whether a record with an id is working: a part of the program's work going on
        /// beside it, such as a Claude Code background task, shown as a small dot.
        var background = false
        /// What the records say, one line per record that says something: its title, message
        /// and progress. Not part of `==`, so the Den doesn't change when only these do; read
        /// it from `SpaceStore.notes`, which keeps it current.
        var notes: [String] = []

        static func == (a: Self, b: Self) -> Bool {
            a.phase == b.phase && a.socket == b.socket && a.agentTitle == b.agentTitle
                && a.programs == b.programs && a.background == b.background
        }

        enum CodingKeys: CodingKey { case phase, socket, title, programStatus }

        private struct Record: Decodable {
            var id: String?
            var state: String
            var msg: String?
            var title: String?
            var progress: Int?
        }

        init(phase: String? = nil, socket: String? = nil, title: String? = nil) {
            self.phase = phase
            self.socket = socket
            agentTitle = title.map(Den.agentTitle) ?? false
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(phase: try c.decodeIfPresent(String.self, forKey: .phase),
                      socket: try c.decodeIfPresent(String.self, forKey: .socket),
                      title: try c.decodeIfPresent(String.self, forKey: .title))
            for r in (try? c.decodeIfPresent([Record].self, forKey: .programStatus)) ?? [] {
                let note = [r.title, r.msg, r.progress.map { "\($0)%" }]
                    .compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ")
                if !note.isEmpty { notes.append(note) }
                if r.id != nil && r.state == "working" {
                    background = true
                } else if r.id == nil && r.state == "working" && r.msg?.hasSuffix("still running") == true {
                    // ponytail: Claude Code's wording. Its main record stays working after its
                    // turn ends while background tasks run, saying "1 shell still running":
                    // that is the user's turn. Idle, not done: den clears a done record when the
                    // user types, but never this working one, so done would stay green until the
                    // background work ends. Breaks quietly if Claude Code rewords it.
                    programs.insert("idle")
                } else {
                    programs.insert(Den.dot(r.state))
                }
            }
        }
    }

    var metadata: ObjectMeta
    var spec: Spec?
    var status: Status?

    /// Whether the den runs and has a socket to attach to.
    var running: Bool { status?.phase == "Running" && status?.socket?.isEmpty == false }

    /// Whether the den runs a coding agent: a word of its command is one, as in
    /// ["claude"] or ["/bin/zsh", "-lic", "claude --resume ID; exec /bin/zsh -l"], or one
    /// started in its shell has set the terminal's title (see `agentTitle`).
    // ponytail: only these names, and only Claude Code's titles; an agent that leaves the
    // title alone, like codex, is seen only from the command. If guessing falls short, den
    // could report the terminal's foreground program in its status.
    var agent: Bool {
        status?.agentTitle == true || (spec?.command ?? []).contains { arg in
            arg.split(whereSeparator: { $0.isWhitespace || $0 == ";" || $0 == "&" || $0 == "|" })
                .contains { ["claude", "codex"].contains($0.split(separator: "/").last.map(String.init) ?? "") }
        }
    }
}

extension Den {
    /// The state dot for an OSC 7501 state: blocked is waiting on the user, working is busy,
    /// done is finished and not looked at yet; idle and error are the same words.
    static func dot(_ state: String) -> String {
        switch state {
        case "blocked": return "waiting"
        case "working": return "busy"
        default: return state
        }
    }

    /// The dot that most needs the user, of `dots`: waiting, then error, done, busy, idle.
    /// Unknown words count as idle. nil when `dots` is empty.
    static func urgent(_ dots: [String]) -> String? {
        let order = ["idle", "busy", "done", "error", "waiting"]
        return dots.max { (order.firstIndex(of: $0) ?? 0) < (order.firstIndex(of: $1) ?? 0) }
    }

    /// Whether a terminal title is one Claude Code sets: a glyph, a space, then the task,
    /// as in "✳ logo" when it waits or "◐ more" while it works (the glyph spins).
    static func agentTitle(_ title: String) -> Bool {
        guard let glyph = title.unicodeScalars.first, title.unicodeScalars.dropFirst().first == " " else { return false }
        return "✳✢✶✻✽◐◓◑◒".unicodeScalars.contains(glyph) || (0x2801...0x28FF).contains(glyph.value)
    }
}

/// Another machine running dennet. Cluster-scoped: its objects show up here in the
/// namespace named after it. Named so as not to clash with Foundation's Host.
struct DennetHost: DennetObject {
    struct Spec: Decodable, Equatable {
        /// The ssh destination: [user@]host, an alias from ~/.ssh/config, or ssh://...
        var ssh: String
        /// The dennet socket there, if not where dennet puts it by default.
        var socketPath: String?
        /// den there; without it, den is found on the PATH of a login, interactive shell there.
        var denPath: String?
    }

    var metadata: ObjectMeta
    var spec: Spec
}

/// A program that shows its own UI in dense, such as ccwt: the Surfaces of kind ui that
/// name it, drawn from what it sends on the Unix socket at `spec.endpoint`.
/// See `A2UIHub`. dennet keeps its status, which dense doesn't read: it sees for itself
/// whether the socket answers.
struct DennetExtension: DennetObject {
    struct Spec: Decodable, Equatable {
        var endpoint: String
    }

    var metadata: ObjectMeta
    var spec: Spec
}

extension Space {
    /// A sidebar row: a space, how deep it sits in the tree, and the id of the row it sits
    /// under ("" at the top level). Rows with the same parent are siblings. A gathered row
    /// is a second copy of a Space shown under the Space that gathers it (`spec.gather`);
    /// its id is the gathering row's id, ">", and the Space's id, so it differs from the
    /// row of the Space at home. A gathered row is titled after the gathered Space's own
    /// parent (its project), since the gathering Space already names the topic.
    struct Row: Identifiable, Equatable {
        let space: Space
        let depth: Int
        let parent: String
        var gathered = false
        /// Shown in place of the Space's title, or nil.
        var title: String? = nil
        var id: String { gathered ? "\(parent)>\(space.id)" : space.id }
    }

    /// Lays out spaces as sidebar rows: each space is followed by its children, then the
    /// Spaces it gathers, in its list's order, without their children. Siblings are sorted
    /// by order, then name. Children of a collapsed space are left out, unless `unfold`. A space whose
    /// parent does not exist is shown at the top level. Spaces whose parents form a loop
    /// are not shown.
    static func rows(_ spaces: [Space], unfold: Bool = false) -> [Row] {
        let byID = Dictionary(spaces.map { ($0.id, $0) }) { a, _ in a }
        let ids = Set(byID.keys)
        let children = Dictionary(grouping: spaces) { space in
            let parent = objectID(space.metadata.namespace, space.spec.parent ?? "")
            return ids.contains(parent) ? parent : ""
        }
        var rows: [Row] = []
        func add(_ parent: String, _ depth: Int) {
            let sorted = (children[parent] ?? []).sorted {
                ($0.spec.order ?? 0, $0.metadata.name) < ($1.spec.order ?? 0, $1.metadata.name)
            }
            for space in sorted {
                rows.append(Row(space: space, depth: depth, parent: parent))
                guard unfold || space.spec.collapsed != true else { continue }
                add(space.id, depth + 1)
                for name in space.spec.gather ?? [] {
                    guard let other = byID[objectID(space.metadata.namespace, name)] else { continue }
                    let home = other.spec.parent.flatMap { byID[objectID(other.metadata.namespace, $0)] }
                    let title = home.map { $0.spec.title.flatMap { $0.isEmpty ? nil : $0 } ?? $0.metadata.name }
                    rows.append(Row(space: other, depth: depth + 1, parent: space.id, gathered: true, title: title))
                }
            }
        }
        add("", 0)
        return rows
    }

    /// Where tree lines go for each row, by row id. A line runs down through level k
    /// (1 ..< depth) while the row's ancestor at depth k has siblings still to come, and the
    /// row's own connector is "└" when it is its parent's last row, else "├".
    struct Guide: Equatable {
        var through: [Bool]
        var last: Bool
    }

    static func guides(_ rows: [Row]) -> [String: Guide] {
        var lastAt: [Int: Bool] = [:]
        var guides: [String: Guide] = [:]
        for (i, row) in rows.enumerated() {
            // Last unless a sibling comes before the rows leave this row's parent.
            let last = !rows[(i + 1)...].prefix { $0.depth >= row.depth }.contains { $0.depth == row.depth }
            lastAt[row.depth] = last
            guides[row.id] = Guide(through: (0..<row.depth).map { $0 > 0 && lastAt[$0] == false }, last: last)
        }
        return guides
    }

    /// The working directory for a new tab in `space`: its own, else the nearest one set
    /// on a Space above it in `spaces`. dennet leaves the inheriting to whoever makes dens.
    static func workingDir(of space: Space, in spaces: [String: Space]) -> String? {
        var seen: Set<String> = []
        var current: Space? = space
        while let s = current, seen.insert(s.id).inserted {
            if let dir = s.spec.workingDir, !dir.isEmpty { return dir }
            current = s.spec.parent.flatMap { spaces[objectID(s.metadata.namespace, $0)] }
        }
        return nil
    }

    /// The rows a sidebar filter keeps. Words of the query that start with "#" are tags: a
    /// row is kept if it, or a Space above it, has one of those tags exactly, so a tagged
    /// Space brings its subspaces along. Words with "://" are links: a row is kept if one
    /// of them finds one of its links (see `matchesLink`). Words that name a day ("@today",
    /// "@yesterday", "@2026-12-11") keep the Spaces visited on one of those days, which
    /// `visited` gives (see `Visits`), without their subspaces. The other words, together,
    /// must be in the title. The Spaces above a kept row stay too, to show where it is.
    static func filter(_ rows: [Row], _ query: String, now: Date = Date(),
                       visited: (String) -> Set<String> = Visits.shared.visited(on:)) -> [Row] {
        let words = query.split(whereSeparator: \.isWhitespace)
        let tags = Set(words.filter { $0.hasPrefix("#") && $0.count > 1 }.map { String($0.dropFirst()) })
        let links = words.filter { $0.contains("://") }
        let days = words.compactMap { Visits.day(named: $0, now: now) }
        let visits = days.isEmpty ? nil : Set(days.flatMap(visited))
        let text = words.filter { !$0.hasPrefix("#") && !$0.contains("://") && Visits.day(named: $0, now: now) == nil }
            .joined(separator: " ")
        guard !tags.isEmpty || !links.isEmpty || visits != nil || !text.isEmpty else { return rows }

        // Rows come after the row above them, so a parent's answer is known first.
        var tagged: [String: Bool] = [:]
        return keeping(rows) { row in
            tagged[row.id] = !Set(row.space.spec.tags ?? []).isDisjoint(with: tags) || tagged[row.parent] == true
            return (tags.isEmpty || tagged[row.id] == true)
                && (links.isEmpty || links.contains(where: { link in row.space.links.contains { matchesLink(link, $0) } }))
                && (visits?.contains(row.space.id) ?? true)
                && (text.isEmpty || (row.title ?? row.space.spec.title ?? row.space.metadata.name).localizedCaseInsensitiveContains(text))
        }
    }

    /// The rows `keep` says yes to, and the rows above them, to show where they are.
    /// `keep` is asked about every row, in order.
    static func keeping(_ rows: [Row], _ keep: (Row) -> Bool) -> [Row] {
        let parents = Dictionary(rows.map { ($0.id, $0.parent) }) { a, _ in a }
        var kept = Set<String>()
        for row in rows where keep(row) {
            var id: String? = row.id
            while let current = id, !current.isEmpty, kept.insert(current).inserted { id = parents[current] }
        }
        return rows.filter { kept.contains($0.id) }
    }

    /// A Space's tabs (`tabs`) as stops, in tab order: a tab alone, or a combo of a tab
    /// and the tab glued beside it, on its right (t8y:/tabs/combo). A tab is glued when its
    /// `beside` names another of these tabs that is not glued itself, and no tab before it is
    /// glued there. Any other `beside`, such as one naming a tab that has gone, glues nothing.
    /// Two tabs per combo, for now; t8y:/tabs/combo-many would chain them.
    static func combos(_ tabs: [Surface]) -> [[Surface]] {
        let byName = Dictionary(tabs.map { ($0.metadata.name, $0) }) { a, _ in a }
        func target(_ tab: Surface) -> Surface? {
            tab.spec.beside.flatMap { $0 == tab.metadata.name ? nil : byName[$0] }
        }
        var glued: [String: Surface] = [:]
        for tab in tabs {
            guard let main = target(tab), target(main) == nil, glued[main.metadata.name] == nil else { continue }
            glued[main.metadata.name] = tab
        }
        let gluedNames = Set(glued.values.map(\.metadata.name))
        return tabs.filter { !gluedNames.contains($0.metadata.name) }.map { tab in
            [tab] + (glued[tab.metadata.name].map { [$0] } ?? [])
        }
    }

    /// This space's tabs, in order: its `shown` Surfaces not in the sidebar.
    func tabs(_ surfaces: [Surface]) -> [Surface] {
        shown(surfaces).filter { $0.box == nil }
    }

    /// This space's Surfaces in the sidebar's box `box`, in order.
    func surfaces(_ surfaces: [Surface], in box: String) -> [Surface] { shown(surfaces).filter { $0.box == box } }

    /// This space's Surfaces of a kind dense shows (terminal, web and ui), wherever they go,
    /// sorted by order, then name.
    func shown(_ surfaces: [Surface]) -> [Surface] {
        surfaces
            .filter {
                $0.metadata.namespace == metadata.namespace && $0.spec.space == metadata.name && $0.drawable
            }
            .sorted { ($0.spec.order ?? 0, $0.metadata.name) < ($1.spec.order ?? 0, $1.metadata.name) }
    }
}

/// Watches the Spaces, Surfaces, Dens, Hosts and Extensions in dennet and keeps `spaces`,
/// `surfaces`, `dens`, `hosts` and `extensions` up to date.
///
/// dennet's lists across all namespaces have only this machine's objects. So for each
/// Host it also watches the Host's namespace, which dennet forwards to that machine, and
/// stops when the Host goes away.
///
/// It speaks HTTP/1.0 over dennet's Unix socket. With HTTP/1.0 the server sends a watch
/// as plain JSON lines, one event per line, and closes the connection when the watch ends.
/// Each watch starts by sending every existing object, then a BOOKMARK event; only then is
/// the old list replaced, so a reconnect never shows an empty or half-filled sidebar.
/// When a connection drops, it reconnects after two seconds.
final class SpaceStore: ObservableObject {
    /// The dennet socket: dennet-socket in the config, or dennet's own.
    static let shared = SpaceStore(socketPath:
        (NSApplication.shared.delegate as? AppDelegate)?.ghostty.config.dennetSocket
        ?? NSString(string: "~/.local/state/dennet/dennet.sock").expandingTildeInPath)

    /// Spaces by `id`.
    @Published private(set) var spaces: [String: Space] = [:]

    /// Surfaces by `id`.
    @Published private(set) var surfaces: [String: Surface] = [:]

    /// Dens by `id`.
    @Published private(set) var dens: [String: Den] = [:]

    /// `Den.Status.notes` by Den `id`, kept current without redrawing anything: read it when
    /// something else redraws, such as a hover.
    private(set) var notes: [String: [String]] = [:]

    /// Extensions by `id`, this machine's only: a Host's extensions run there, out of reach
    /// (see `A2UIHub`).
    @Published private(set) var extensions: [String: DennetExtension] = [:]

    /// Hosts by `id`.
    @Published private(set) var hosts: [String: DennetHost] = [:] {
        didSet {
            let names = Set(hosts.values.map(\.metadata.name))
            queue.async { self.watchHosts(names) }
        }
    }

    /// Requests to show a Space or tab, as they come in. Only changes are sent: a request
    /// already there when a watch starts, or starts again, is old.
    let showRequests = PassthroughSubject<ShowRequest, Never>()

    /// Spaces and Surfaces just deleted, by any client, while dennet still keeps them for
    /// Undo. Each delete is sent once.
    let deleted = PassthroughSubject<any DennetObject, Never>()

    /// Why dennet can't be reached right now, or nil while the watches are running.
    @Published private(set) var problem: String?

    /// Why a Host can't be reached right now, by Host name.
    @Published private(set) var hostProblems: [String: String] = [:]

    /// The names of the Hosts, sorted.
    var hostNames: [String] { hosts.values.map(\.metadata.name).sorted() }

    /// The Spaces on a Host, or on this machine for nil: the archived ones, or the others.
    func spaces(on host: String?, archived: Bool = false) -> [Space] {
        let names = Set(hosts.values.map(\.metadata.name))
        return spaces.values.filter { space in
            guard (space.spec.archived == true) == archived else { return false }
            guard let host else { return !names.contains(space.metadata.namespace ?? "default") }
            return space.metadata.namespace == host
        }
    }

    /// The ids each watch put in its list, by watch key ("namespace/resource", "*" for
    /// all namespaces), so a watch replaces only its own objects. Main thread only.
    private var owned: [String: Set<String>] = [:]

    /// The watches that have failed and not yet come back, by watch key: since when, and
    /// why. A failure shows as `problem` (or a Host's) only once it has lasted
    /// `problemAfter`, so dennet restarting does not flash it. Main thread only.
    private var failing: [String: (since: Date, message: String)] = [:]
    private static let problemAfter: TimeInterval = 5

    /// The open watch connections by key, and the Hosts being watched. Queue only.
    private var connections: [String: NWConnection] = [:]
    private var watchedHosts: Set<String> = []

    /// True once all the lists have arrived from dennet for the first time.
    @Published private(set) var loaded = false
    private var loadedLists: Set<String> = []

    /// The Hosts whose lists have all arrived, and each Host's lists so far.
    @Published private(set) var loadedHosts: Set<String> = []
    private var hostLoadedLists: [String: Set<String>] = [:]

    /// Whether the lists for a Space's machine have arrived, so it shows all its tabs.
    func loaded(_ space: Space) -> Bool {
        let namespace = space.metadata.namespace ?? "default"
        return hosts.values.contains { $0.metadata.name == namespace } ? loadedHosts.contains(namespace) : loaded
    }

    let socketPath: String
    private let queue = DispatchQueue(label: "pub.mkm.dense.dennet")

    init(socketPath: String) {
        self.socketPath = socketPath
        queue.async {
            self.watch("spaces", \.spaces)
            self.watch("surfaces", \.surfaces)
            self.watch("dens", \.dens)
            self.watch("hosts", \.hosts)
            self.watch("extensions", \.extensions)
        }
    }

    /// Starts watching new Hosts' namespaces and stops watching gone ones. On the queue.
    private func watchHosts(_ names: Set<String>) {
        for gone in watchedHosts.subtracting(names) {
            for resource in ["spaces", "surfaces", "dens"] { connections["\(gone)/\(resource)"]?.cancel() }
            DispatchQueue.main.async {
                for resource in ["spaces", "surfaces", "dens"] {
                    self.failing["\(gone)/\(resource)"] = nil
                    let ids = self.owned.removeValue(forKey: "\(gone)/\(resource)") ?? []
                    for id in ids {
                        self.spaces[id] = nil
                        self.surfaces[id] = nil
                        self.dens[id] = nil
                    }
                }
                self.hostProblems[gone] = nil
                self.hostLoadedLists[gone] = nil
                self.loadedHosts.remove(gone)
            }
        }
        for new in names.subtracting(watchedHosts) {
            watch("spaces", in: new, \.spaces)
            watch("surfaces", in: new, \.surfaces)
            watch("dens", in: new, \.dens)
        }
        watchedHosts = names
    }

    /// Drops a Surface dense has just deleted, before dennet's watch says it's gone.
    func forget(surface id: String) { surfaces[id] = nil }

    /// The Den a terminal Surface attaches to, if dennet has it.
    /// The Host whose objects are in namespace `name`, if it is a Host's.
    func host(named name: String) -> DennetHost? {
        hosts.values.first { $0.metadata.name == name }
    }

    func den(of surface: Surface) -> Den? {
        surface.spec.terminal.flatMap { dens[objectID(surface.metadata.namespace, $0.den)] }
    }

    /// A Space's dot: its own state, or what a program in one of its tabs says (OSC 7501),
    /// whichever needs the user most.
    func dot(of space: Space) -> String? { Den.urgent(Array(dots(of: space))) }

    /// Every dot of a Space: its own state and its tabs' programs' records.
    private func dots(of space: Space) -> Set<String> {
        space.shown(Array(surfaces.values)).reduce(into: Set(space.spec.state.map { [$0] } ?? [])) {
            $0.formUnion(den(of: $1)?.status?.programs ?? [])
        }
    }

    /// The tab whose program set a Space's dot (see `dot(of:)`), the first in tab order when
    /// several did. nil when the dot is the Space's own state, or nothing says anything.
    func dotSurface(of space: Space) -> Surface? {
        guard let dot = dot(of: space) else { return nil }
        return space.shown(Array(surfaces.values)).first { den(of: $0)?.status?.programs.contains(dot) == true }
    }

    /// What the programs in a Space's tabs say they are doing (see `Den.Status.notes`).
    func notes(of space: Space) -> [String] {
        space.shown(Array(surfaces.values)).flatMap { surface in
            den(of: surface).flatMap { notes[$0.id] ?? $0.status?.notes } ?? []
        }
    }

    /// Whether a Space has something going on: a dot that is not idle.
    func active(_ space: Space) -> Bool { dot(of: space).map { $0 != "idle" } ?? false }

    /// Whether something in a Space is at work: busy, or waiting on the user.
    func working(_ space: Space) -> Bool { !dots(of: space).isDisjoint(with: ["busy", "waiting"]) }

    /// Whether a program in one of a Space's tabs has background work going on (see
    /// `Den.Status.background`).
    func background(_ space: Space) -> Bool {
        space.shown(Array(surfaces.values)).contains { den(of: $0)?.status?.background == true }
    }

    /// Whether a Space says what it is doing, its own state other than idle or a program's
    /// record in one of its tabs: such a record stays after the program is done, until
    /// den drops it (see den's README).
    func reporting(_ space: Space) -> Bool {
        space.spec.state.map { $0 != "idle" } ?? false
            || space.shown(Array(surfaces.values)).contains {
                den(of: $0)?.status.map { !$0.programs.isEmpty || $0.background } ?? false
            }
    }

    private struct WatchEvent<Object: Decodable>: Decodable {
        var type: String
        /// nil for events that carry no object of the watched kind, such as BOOKMARK and ERROR.
        var object: Object?

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            type = try container.decode(String.self, forKey: .type)
            object = try? container.decode(Object.self, forKey: .object)
        }

        enum CodingKeys: CodingKey { case type, object }
    }

    struct RequestError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Sends one request to dennet and returns the response body. A status other than 2xx
    /// throws, with dennet's message when it sent one.
    func request(
        _ method: String,
        _ path: String,
        json body: [String: Any]? = nil,
        contentType: String = "application/json"
    ) async throws -> Data {
        let payload = try body.map { try JSONSerialization.data(withJSONObject: $0) }
        return try await withCheckedThrowingContinuation { continuation in
            let conn = NWConnection(to: .unix(path: socketPath), using: .tcp)
            var response = Data()
            var ready = false
            var finished = false

            func finish(_ result: Result<Data, Error>) {
                guard !finished else { return }
                finished = true
                conn.cancel()
                continuation.resume(with: result)
            }

            func receive() {
                conn.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { data, _, done, error in
                    if let data { response.append(data) }
                    if let error { return finish(.failure(error)) }
                    guard done else { return receive() }

                    // HTTP/1.0: the server closes the connection after the body.
                    guard let end = response.range(of: Data("\r\n\r\n".utf8)) else {
                        return finish(.failure(RequestError(message: "dennet sent no response")))
                    }
                    let status = String(decoding: response[..<end.lowerBound], as: UTF8.self).prefix { $0 != "\r" }
                    let body = Data(response[end.upperBound...])
                    guard status.split(separator: " ").dropFirst().first?.hasPrefix("2") == true else {
                        let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
                        return finish(.failure(RequestError(message: json?["message"] as? String ?? "dennet: \(status)")))
                    }
                    finish(.success(body))
                }
            }

            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    ready = true
                    var head = "\(method) \(path) HTTP/1.0\r\nHost: dennet\r\n"
                    if let payload { head += "Content-Type: \(contentType)\r\nContent-Length: \(payload.count)\r\n" }
                    conn.send(content: Data((head + "\r\n").utf8) + (payload ?? Data()), completion: .idempotent)
                    receive()
                case .waiting(let error), .failed(let error):
                    // Once connected, receive() reports how it ended. dennet closing the
                    // connection after the response can show up here first, as a failure
                    // ("Network is down"), while the whole response is still to be read.
                    if !ready { finish(.failure(error)) }
                default:
                    break
                }
            }
            conn.start(queue: queue)
        }
    }

    /// Creates an object and returns it as dennet stored it.
    func create<T: Decodable>(
        _ resource: String,
        kind: String,
        namespace: String,
        metadata: [String: Any],
        spec: [String: Any]
    ) async throws -> T {
        let body: [String: Any] = ["apiVersion": "den.mkm.pub/v1alpha1", "kind": kind, "metadata": metadata, "spec": spec]
        let data = try await request("POST", "/apis/den.mkm.pub/v1alpha1/namespaces/\(namespace)/\(resource)", json: body)
        return try JSONDecoder().decode(T.self, from: data)
    }

    /// Watches one resource, in all namespaces or in a Host's namespace. On the queue.
    private func watch<Object: DennetObject>(
        _ resource: String,
        in host: String? = nil,
        _ list: ReferenceWritableKeyPath<SpaceStore, [String: Object]>
    ) {
        let key = "\(host ?? "*")/\(resource)"
        let conn = NWConnection(to: .unix(path: socketPath), using: .tcp)
        connections[key] = conn
        var buffer = Data()
        var streaming = false
        // The full list being rebuilt from the watch's initial events; nil once it is live.
        var initial: [String: Object]? = [:]
        // The ids of the objects being deleted, so that each delete is sent once: dennet may
        // change one while it keeps it, and a watch started again lists it with the rest.
        var marked = Set<String>()

        func fail(_ message: String) {
            DispatchQueue.main.async {
                let since = self.failing[key]?.since ?? Date()
                self.failing[key] = (since, message)
                // Failing again every 2 s while down, each failure checks once more.
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.problemAfter) {
                    guard let failure = self.failing[key],
                          Date().timeIntervalSince(failure.since) >= Self.problemAfter - 0.1 else { return }
                    if let host { self.hostProblems[host] = failure.message } else { self.problem = failure.message }
                }
            }
            conn.cancel()
        }

        func receive() {
            conn.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { data, _, done, error in
                if let data { buffer.append(data) }

                if !streaming, let end = buffer.range(of: Data("\r\n\r\n".utf8)) {
                    let status = String(decoding: buffer[..<end.lowerBound], as: UTF8.self).prefix { $0 != "\r" }
                    guard status.contains(" 200 ") else { return fail("dennet \(resource): \(status)") }
                    buffer.removeSubrange(..<end.upperBound)
                    streaming = true
                }

                while streaming, let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                    let event = try? JSONDecoder().decode(WatchEvent<Object>.self, from: Data(buffer[..<newline]))
                    buffer.removeSubrange(...newline)
                    guard let event else { continue }
                    if let objects = initial {
                        // The first BOOKMARK marks the end of the initial events.
                        if event.type == "BOOKMARK" {
                            initial = nil
                            DispatchQueue.main.async {
                                self.failing[key] = nil
                                var all = self[keyPath: list]
                                for id in self.owned[key] ?? [] { all[id] = nil }
                                all.merge(objects) { $1 }
                                for case let den as Den in objects.values { self.notes[den.id] = den.status?.notes }
                                self.owned[key] = Set(objects.keys)
                                self[keyPath: list] = all
                                if let host {
                                    self.hostProblems[host] = nil
                                    self.hostLoadedLists[host, default: []].insert(resource)
                                    if self.hostLoadedLists[host]?.count == 3 { self.loadedHosts.insert(host) }
                                } else {
                                    self.problem = nil
                                    self.loadedLists.insert(resource)
                                    if !self.loaded && self.loadedLists.isSuperset(of: ["spaces", "surfaces", "dens", "hosts"]) { self.loaded = true }
                                }
                            }
                        } else if let object = event.object {
                            if object.metadata.deletionTimestamp == nil {
                                initial?[object.id] = object
                            } else {
                                marked.insert(object.id)
                            }
                        }
                    } else if let object = event.object {
                        let deleted = event.type == "DELETED" || object.metadata.deletionTimestamp != nil
                        var justMarked = false
                        if deleted && event.type != "DELETED" {
                            justMarked = marked.insert(object.id).inserted
                        } else {
                            marked.remove(object.id)
                        }
                        DispatchQueue.main.async {
                            if justMarked, object is Space || object is Surface { self.deleted.send(object) }
                            // A Den's status changes often in fields dense doesn't read.
                            let new = deleted ? nil : object
                            if let surface = new as? Surface,
                               let ask = surface.metadata.annotations?[ShowRequest.annotation],
                               ask != self.surfaces[surface.id]?.metadata.annotations?[ShowRequest.annotation],
                               let request = ShowRequest(surface) {
                                self.showRequests.send(request)
                            }
                            if deleted { self.owned[key]?.remove(object.id) } else { self.owned[key, default: []].insert(object.id) }
                            if object is Den { self.notes[object.id] = (new as? Den)?.status?.notes }
                            if self[keyPath: list][object.id] != new { self[keyPath: list][object.id] = new }
                        }
                    }
                }

                if let error { return fail("dennet: \(error)") }
                if done { return conn.cancel() }
                receive()
            }
        }

        conn.stateUpdateHandler = { state in
            switch state {
            case .ready:
                let scope = host.map { "namespaces/\($0)/" } ?? ""
                let path = "/apis/den.mkm.pub/v1alpha1/\(scope)\(resource)?watch=1&sendInitialEvents=true&allowWatchBookmarks=true&resourceVersionMatch=NotOlderThan"
                conn.send(content: Data("GET \(path) HTTP/1.0\r\nHost: dennet\r\n\r\n".utf8), completion: .idempotent)
                receive()
            case .waiting(let error), .failed(let error):
                fail("dennet: \(error) (\(self.socketPath))")
            case .cancelled:
                // Reconnect, unless the Host is gone or another watch has taken over.
                if self.connections[key] === conn { self.connections[key] = nil }
                self.queue.asyncAfter(deadline: .now() + 2) {
                    guard self.connections[key] == nil, host.map(self.watchedHosts.contains) ?? true else { return }
                    self.watch(resource, in: host, list)
                }
            default:
                break
            }
        }
        conn.start(queue: queue)
    }
}
