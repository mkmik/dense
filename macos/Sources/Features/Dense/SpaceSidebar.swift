import SwiftUI

/// The sidebar on the left of the window: the Space tree from dennet, in one section per
/// machine, and under it the boxes (see `SidebarBoxes`). This machine's Spaces come first,
/// then each Host's, each under the machine's name and a line. Clicking a Space shows its tabs. A Space can be dragged up or down
/// among its siblings, taking its subspaces along; a drag never changes its parent.
///
/// Top-level Spaces are sections (such as Focus, Work and Personal): a header with a
/// chevron that folds it, and a line above each but the first. Their subspaces are not
/// indented, so sections cost no level of nesting. View > Show Sections turns this off,
/// drawing the plain tree.
///
/// It is set in the terminals' font, one text line per row as in a terminal. View > Show
/// Tree Lines draws lines from each Space to its subspaces.
struct SpaceSidebar: View {
    @ObservedObject var store: SpaceStore = .shared
    @ObservedObject var tabs: SpaceTabs
    /// For the filter's "@today": its rows change as Spaces get visited.
    @ObservedObject var visits: Visits = .shared

    /// The fill of the selected row: the terminal's background, so it stands out from the
    /// tinted sidebar.
    let selection: Color

    /// How the terminals draw text, which the Space titles copy.
    let look: TerminalLook
    private var font: NSFont { look.font }

    /// The boxes under the Space tree, and where Move to Box can send a Surface.
    let boxes: [SidebarBox]
    let boxChoices: [String]

    /// The rows of the Space tree a short window keeps, making the boxes shorter.
    private static let minRows: CGFloat = 6

    @AppStorage(SidebarMenu.treeLinesKey) private var treeLines = false
    @AppStorage(SidebarMenu.noSectionsKey) private var noSections = false

    /// The Space being dragged, and how far it has moved.
    @State private var drag: (id: String, dy: CGFloat)?
    /// The middle of each row, to work out where a dragged Space lands.
    @State private var middles: [String: CGFloat] = [:]
    /// Whether the filter field is open, and the text in it. The text and whether it is
    /// switched off are kept in the user defaults, as the window's frame is, so the same
    /// filter is on after a restart.
    @State private var filtering = !(UserDefaults.standard.string(forKey: SpaceSidebar.filterKey) ?? "").isEmpty
    @State private var filter = UserDefaults.standard.string(forKey: SpaceSidebar.filterKey) ?? ""
    /// The filter is switched off: its text is kept, grayed out, but filters nothing.
    @State private var filterOff = UserDefaults.standard.bool(forKey: SpaceSidebar.filterOffKey)
    private static let filterKey = "dense.sidebarFilter"
    private static let filterOffKey = "dense.sidebarFilterOff"
    @State private var filterHover = false
    /// Whether the calendar that picks the filter's day is open.
    @State private var calendar = false
    @FocusState private var filterFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            spaces.frame(minHeight: Self.minRows * cell.height)
            SidebarBoxes(space: tabs.selected.flatMap { store.spaces[$0] }, boxes: boxes, choices: boxChoices,
                         cell: cell, tabs: tabs)
            filterBar
        }
        .font(Font(font))
    }

    private var cell: CGSize { look.cell }

    /// The bottom of the sidebar, laid out like Rex's: a filter icon that never moves. On
    /// hover a light pill shows behind it with the word "Filter"; a click turns the word
    /// into a field that filters the Spaces by title, by tag with "#tag", or by the day they were
    /// visited with "@today", "@yesterday" or "@2026-12-11", on a darker pill while it has the
    /// focus. Esc, or leaving the field empty, closes it. With text in the field, a click
    /// on the icon switches the filter off, keeping the text grayed out; a click on the
    /// field (or the icon again) switches it back on. While the field has a day word, or a
    /// lone "@", a calendar button opens a calendar that changes the day; its arrow keys
    /// step from day to day, and the Spaces follow.
    private var filterBar: some View {
        HStack(spacing: 7) {
            Image(systemName: activeFilter.isEmpty
                  ? "line.3.horizontal.decrease.circle"
                  : "line.3.horizontal.decrease.circle.fill")
                .font(.system(size: 16))
                .foregroundStyle(filterFocused ? .primary : .secondary)
                .onTapGesture {
                    if filter.isEmpty || filterOff {
                        openFilter()
                    } else {
                        filterOff = true
                        filterFocused = false
                    }
                }
                .help(filter.isEmpty ? "" : filterOff ? "Switch the filter on" : "Switch the filter off")
            if filtering {
                TextField("Filter", text: $filter)
                    .textFieldStyle(.plain)
                    .focused($filterFocused)
                    .onExitCommand { closeFilter() }
                    .opacity(filterOff ? 0.4 : 1)
                    // While off, a click goes to the bar, which switches the filter back on.
                    .allowsHitTesting(!filterOff)
                if !filterOff && Visits.dayWord(in: filter) != nil {
                    Button { calendar.toggle() } label: {
                        Image(systemName: "calendar")
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Pick a day")
                    .popover(isPresented: $calendar, arrowEdge: .top) {
                        DatePicker("", selection: Binding(get: { Visits.date(in: filter) },
                                                          set: { filter = Visits.filter(filter, picking: $0) }),
                                   in: ...Visits.date(in: "@today"), displayedComponents: .date)
                            .datePickerStyle(.graphical)
                            .labelsHidden()
                            .padding(8)
                    }
                }
                if !filter.isEmpty {
                    Button(action: closeFilter) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Clear filter")
                }
            } else if filterHover {
                Text("Filter").foregroundStyle(.secondary)
            }
        }
        .padding(.leading, 7.5)
        .padding(.trailing, 8)
        .frame(maxWidth: .infinity, minHeight: 30, maxHeight: 30, alignment: .leading)
        .background(Capsule().fill(Color.primary.opacity(filterFocused ? 0.075 : filterHover || filtering ? 0.037 : 0)))
        .contentShape(Capsule())
        .onHover { filterHover = $0 }
        .onTapGesture(perform: openFilter)
        .onReceive(NotificationCenter.default.publisher(for: SpaceTabs.focusFilter)) { note in
            guard note.object as AnyObject? === tabs else { return }
            filtering = true
            filterOff = false
            // After the command palette has given the focus back to the terminal.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { filterFocused = true }
        }
        .onChange(of: filter) { UserDefaults.standard.set($0, forKey: Self.filterKey) }
        .onChange(of: filterOff) { UserDefaults.standard.set($0, forKey: Self.filterOffKey) }
        .onChange(of: filterFocused) { focused in
            if !focused && filter.isEmpty { closeFilter() }
        }
        .padding(.horizontal, 7)
        .padding(.top, 4)
        .padding(.bottom, 6.5)
    }

    /// Opens the field, switching the filter back on, and focuses it.
    private func openFilter() {
        filtering = true
        filterOff = false
        // Once the field is there.
        DispatchQueue.main.async { filterFocused = true }
    }

    private func closeFilter() {
        filter = ""
        filterOff = false
        filtering = false
        filterFocused = false
        calendar = false
    }

    /// The rows of one machine's Spaces, through the filter. With `keep`, only the Spaces it
    /// says yes to, and the Spaces above them. While either narrows the rows, the sections
    /// unfold, so none hides behind a fold.
    private func rows(on host: String?, keep: ((Space) -> Bool)?) -> [Space.Row] {
        let rows = Space.filter(Space.rows(store.spaces(on: host), unfold: keep != nil || activeFilter.contains { !$0.isWhitespace }), activeFilter)
        guard let keep else { return rows }
        return Space.keeping(rows) { keep($0.space) }
    }

    /// Whether some Spaces may be hidden, by the filter or by showing only active Spaces.
    private var narrowed: Bool { !activeFilter.isEmpty || tabs.activeOnly }

    /// What the Spaces are filtered by: nothing while the filter is switched off.
    private var activeFilter: String { filterOff ? "" : filter }

    private var spaces: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let problem = store.problem {
                        Text(problem).font(.caption).foregroundStyle(.secondary)
                    }
                    if tabs.activeOnly {
                        // As Rex lists its sessions: those at work, then those whose programs
                        // still say what they did, which go when den drops their records.
                        activity("Working") { store.working($0) }
                        activity("Done") { store.reporting($0) && !store.working($0) }
                        if !shows(store.reporting) {
                            Text("No processes are reporting activity")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 40)
                        }
                    } else {
                        hosts(keep: nil)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .coordinateSpace(name: "spaces")
                .onPreferenceChange(RowMiddles.self) { middles = $0 }
                .background(NoBounce())
            }
            // When the selection changes (⌘K, a shortcut), bring its row into view. With no
            // anchor, this scrolls only as far as needed, and not at all when it is already shown.
            .onChange(of: tabs.selected) { id in if let id { proxy.scrollTo(id) } }
        }
    }

    /// One part of the activity view: its name, then the Spaces `keep` says yes to, by
    /// machine. Left out when there are none.
    @ViewBuilder private func activity(_ name: String, keep: @escaping (Space) -> Bool) -> some View {
        if shows(keep) {
            Text(name)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.top, 12)
            self.hosts(keep: keep)
        }
    }

    /// Whether some machine has a Space `keep` says yes to, through the filter.
    private func shows(_ keep: @escaping (Space) -> Bool) -> Bool {
        ([nil] + store.hostNames.map(Optional.some)).contains { !rows(on: $0, keep: keep).isEmpty }
    }

    /// Each machine's header and its Spaces' rows. See `rows(on:keep:)`.
    private func hosts(keep: ((Space) -> Bool)?) -> some View {
        // nil is this machine.
        ForEach([nil] + store.hostNames.map(Optional.some), id: \.self) { host in
            let rows = self.rows(on: host, keep: keep)
            // While filtering, a machine with no match is left out.
            if !narrowed || !rows.isEmpty {
                HostHeader(name: host ?? "localhost", look: look)
                if let host, let problem = store.hostProblems[host] {
                    Text(problem).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 8)
                }
                // Lines as if sections' subspaces were at the top level, as they are drawn.
                let guides = treeLines ? Space.guides(rows.map {
                    Space.Row(space: $0.space, depth: indent($0), parent: $0.parent, gathered: $0.gathered, title: $0.title)
                }) : [:]
                ForEach(rows) { row in
                    if !noSections && row.depth == 0 && row.id != rows.first?.id {
                        Rectangle().frame(height: 1).opacity(0.15)
                            .padding(.horizontal, 6)
                            .padding(.vertical, cell.height / 4)
                    }
                    self.row(row, among: rows, guide: guides[row.id])
                }
            }
        }
    }

    /// How many levels a row is drawn indented: a section's subspaces are not.
    private func indent(_ row: Space.Row) -> Int { noSections ? row.depth : max(row.depth - 1, 0) }

    /// One Space's row. `rows` are the rows of its machine; `guide` is set when tree
    /// lines are shown.
    private func row(_ row: Space.Row, among rows: [Space.Row], guide: Space.Guide?) -> some View {
        let dy = drag.flatMap { Self.subtree($0.id, rows).contains(row.id) ? $0.dy : nil }
        let cell = self.cell
        let indent = self.indent(row)
        let tabs = self.tabs
        // Without sections, a folded top-level Space keeps its chevron so it can be unfolded.
        let section = row.depth == 0 && (!noSections || row.space.spec.collapsed == true)
        // With tree lines, a subspace's dot sits 5 columns right of its parent's, after
        // "├─ " under the parent's title; without, 2 columns.
        return SpaceRow(space: row.space, look: look, cell: cell, title: row.title,
                        fold: section ? { tabs.toggleCollapsed(row.space) } : nil,
                        tapDot: { tabs.selectDot(row.space) })
            .padding(.leading, CGFloat(indent * (guide == nil ? 2 : 5)) * cell.width)
            .background(alignment: .leading) {
                if let guide, indent > 0 { TreeLines(guide: guide, cell: cell, mid: look.middle) }
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if row.space.id == tabs.selected {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(selection)
                        .shadow(color: .black.opacity(0.1), radius: 1, y: 0.5)
                }
            }
            .contentShape(Rectangle())
            .id(row.id)
            .background(GeometryReader { g in
                Color.clear.preference(key: RowMiddles.self, value: [row.id: g.frame(in: .named("spaces")).midY])
            })
            .offset(y: dy ?? 0)
            .zIndex(dy == nil ? 0 : 1)
            .onTapGesture { tabs.select(row.space) }
            // No reordering while filtering: hidden siblings would lose their place.
            .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("spaces"))
                .onChanged { drag = (row.id, $0.translation.height) }
                .onEnded { value in
                    // The Space goes after its siblings whose middle is above the mouse.
                    let siblings = rows.filter { $0.parent == row.parent && !$0.gathered }
                    tabs.moveSpace(row.space.id, among: siblings.map(\.space), to: siblings.filter {
                        $0.id != row.id && middles[$0.id, default: 0] < value.location.y
                    }.count)
                    drag = nil
                }, including: !narrowed && !row.gathered ? .all : .subviews)
            .contextMenu {
                Button("New Subspace…") { tabs.newSpace(parent: row.space) }
                Button("Rename…") { tabs.renameSpace(row.space) }
                Button("Edit Tags…") { tabs.editTags(row.space) }
                Button("Set Working Directory…") { tabs.setWorkingDir(row.space) }
                Button("Get Info") { InfoWindow.show(row.space) }
                Divider()
                Button("Archive Space…") { tabs.archiveSpace(row.space) }
                Button("Delete Space…", role: .destructive) { tabs.deleteSpace(row.space) }
            }
    }

    /// The ids of a row and the rows under it, which follow it until one is no deeper.
    private static func subtree(_ id: String, _ rows: [Space.Row]) -> Set<String> {
        guard let start = rows.firstIndex(where: { $0.id == id }) else { return [] }
        let depth = rows[start].depth
        let end = rows[(start + 1)...].firstIndex { $0.depth <= depth } ?? rows.endIndex
        return Set(rows[start..<end].map(\.id))
    }
}

/// A machine's name and a line, above its Spaces: smaller than a Space's title, in grey.
private struct HostHeader: View {
    let name: String
    let look: TerminalLook

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            TerminalText(text: name, look: look, opacity: 0.55)
            Rectangle().frame(height: 1).opacity(0.4)
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6)
        .padding(.top, 8)
        .padding(.bottom, 2)
    }
}

/// The lines from a Space up to its parent, as a terminal tree draws them with box
/// characters: a line down through each level whose Space has siblings still to come,
/// then "├─" (or "└─" for the last child) into this row's dot. In columns of the font, a
/// row at depth d has its dot at column 5d, and the line into it starts at 5d - 3.
private struct TreeLines: View {
    let guide: Space.Guide
    let cell: CGSize
    /// How far down the row the line into the dot runs: the dot's middle.
    let mid: CGFloat

    var body: some View {
        GeometryReader { g in
            Path { path in
                for (level, through) in guide.through.enumerated() where through {
                    let x = x(level)
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: g.size.height))
                }
                let depth = guide.through.count
                let x = x(depth)
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: guide.last ? mid : g.size.height))
                path.move(to: CGPoint(x: x, y: mid))
                path.addLine(to: CGPoint(x: CGFloat(5 * depth - 1) * cell.width, y: mid))
            }
            .stroke(Color.secondary.opacity(0.6), lineWidth: 1)
        }
    }

    /// The middle of the column the line down for `level` (1 ...) runs in.
    private func x(_ level: Int) -> CGFloat {
        (CGFloat(5 * level - 3) + 0.5) * cell.width
    }
}

/// Stops the scroll view it sits in from scrolling past its top or bottom edge (the
/// rubber-band bounce), for this scroll view only. Turning the scroll view's elasticity
/// off is not enough: SwiftUI's scroll view still overshoots with a real trackpad. So
/// each time the scroll position changes, this moves it back inside the content.
private struct NoBounce: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { View() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class View: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard let clip = enclosingScrollView?.contentView else { return }
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(
                self, selector: #selector(clamp), name: NSView.boundsDidChangeNotification, object: clip)
        }

        @objc private func clamp(_ note: Notification) {
            guard let clip = note.object as? NSClipView else { return }
            // The furthest the clip view may scroll, without the overshoot.
            let origin = clip.constrainBoundsRect(clip.bounds).origin
            if origin != clip.bounds.origin { clip.setBoundsOrigin(origin) }
        }
    }
}

private struct RowMiddles: PreferenceKey {
    static let defaultValue: [String: CGFloat] = [:]

    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue()) { $1 }
    }
}

/// One row: state dot in one column, a space, then the title; then an optional subtitle
/// line under the title, and badges on the title's line. Open Space (⌘K) shows them too.
struct SpaceRow: View {
    let space: Space
    let look: TerminalLook
    let cell: CGSize
    /// Shown in place of the Space's title; Open Space puts the whole path here.
    var title: String? = nil
    /// Set for a section: a chevron in place of the dot, which calls this to fold or
    /// unfold it, and the title in grey.
    var fold: (() -> Void)?
    /// Called on a click on the dot (not the chevron); the sidebar shows the tab it is about.
    var tapDot: (() -> Void)? = nil
    @ObservedObject private var store = SpaceStore.shared
    /// Whether the pointer is on the dot: redraws the row so its tooltip reads fresh notes.
    @State private var onDot = false

    var body: some View {
        let dot = store.dot(of: space)
        HStack(alignment: .top, spacing: 0) {
            // Idle (or unset) is a hollow ring; every other state is a filled dot.
            Group {
                if let fold {
                    Image(systemName: space.spec.collapsed == true ? "chevron.right" : "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: cell.width, height: cell.height)
                        .contentShape(Rectangle())
                        .onTapGesture(perform: fold)
                } else if dot == nil || dot == "idle" {
                    Circle().strokeBorder(Self.color(dot), lineWidth: 1)
                } else {
                    Circle().fill(Self.color(dot))
                }
            }
                .frame(width: fold == nil ? 7 : nil, height: fold == nil ? 7 : nil)
                // Background work is a small blue dot on the state dot's upper right edge.
                .overlay {
                    if fold == nil && store.background(space) {
                        Circle().fill(Self.color("busy"))
                            .frame(width: 7 * 0.47, height: 7 * 0.47)
                            .offset(x: 3.5 * 0.92, y: 3.5 * -0.93)
                    }
                }
                // Centered on the title's letters (see `TerminalLook.middle`), not on its line.
                .offset(y: fold == nil ? look.middle - cell.height / 2 : 0)
                .frame(width: cell.width, height: cell.height)
                .overlay {
                    if fold == nil, let tapDot {
                        Color.clear.contentShape(Rectangle()).onTapGesture(perform: tapDot)
                    }
                }
                // What its programs say they are doing, on the dot only, not the title.
                .contentShape(Rectangle())
                .onHover { onDot = $0 }
                .help(onDot && fold == nil ? store.notes(of: space).joined(separator: "\n") : "")
            VStack(alignment: .leading, spacing: 0) {
                // The title on the left, the badges in a line on the right, truncating the title first.
                HStack(spacing: 4) {
                    TerminalText(text: title ?? space.spec.title.flatMap { $0.isEmpty ? nil : $0 } ?? space.metadata.name,
                                 look: look, opacity: fold == nil ? 1 : 0.55)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let badges = space.spec.badges, !badges.isEmpty {
                        ForEach(badges.indices, id: \.self) { i in
                            let color = Self.color(badges[i].tone)
                            Self.badge(badges[i].text)
                                .foregroundStyle(color)
                                .fixedSize()
                        }
                    }
                }
                .frame(height: cell.height)
                if let subtitle = space.spec.subtitle, !subtitle.isEmpty {
                    TerminalText(text: subtitle, look: look, opacity: 0.55)
                        .frame(height: cell.height)
                }
            }
            .padding(.leading, cell.width)
        }
    }

    /// A badge's text; 🔥, which text can only draw in full color, as the flame symbol, in
    /// the badge's color like the others.
    private static func badge(_ text: String) -> Text {
        text == "🔥" ? Text(Image(systemName: "flame")) : Text(text)
    }

    /// Colors for both the state dot (idle, busy, waiting, done, error) and badge tones
    /// (info, muted, ...): muted, not the system's bright ones.
    static func color(_ name: String?) -> Color {
        switch name {
        case "busy", "info": return Color(red: 0.29, green: 0.44, blue: 0.70)
        case "waiting", "warning": return Color(red: 0.83, green: 0.56, blue: 0.27)
        case "error": return Color(red: 0.78, green: 0.32, blue: 0.30)
        case "done", "success": return Color(red: 0.36, green: 0.61, blue: 0.40)
        default: return .secondary
        }
    }
}
