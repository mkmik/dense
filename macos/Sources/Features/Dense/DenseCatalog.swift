import A2UICore
import A2UIJSON
import A2UISwiftUI
import AppKit
import BasicCatalog
import BasicCatalogSwiftUI
import GhosttyKit
import JSONSchema
import OrderedJSON
import SwiftUI

// ponytail: no DiffStat, Code, KeyHint or denGet (the PRD's R11) yet; add them when a panel needs one.
/// dense's A2UI catalog: the basic 1.0 catalog's components and functions, and a few of
/// dense's own on top, so an Extension's panel can link to tabs, show states and run dense's
/// commands. A surface may use it as its catalog, or use the basic catalog and pick dense's
/// components one by one with "@catalogId".
///
/// Components: SurfaceLink, StatusBadge, KeyValue, Section, ToolbarButton, and the basic
/// Button, which Return clicks when it is primary, so Return in a sheet's field submits it.
/// Functions, each only from a click: focusSurface, invokeCommand, copyText. Nothing here
/// types into a terminal or acts without a click; an Extension that needs to does it through
/// dennet.
enum DenseCatalog {
    static let id = DenseCatalogSchema.id

    /// The catalogs of a session with an Extension in `namespace`, whose surface references
    /// name tabs in that namespace. What they accept is `DenseCatalogSchema`'s.
    @MainActor
    static func catalogs(namespace: String, urlOpener: A2UIURLOpener) -> [Catalog<ComponentImplementation>] {
        let basic = BasicCatalogImplementation.makeCatalog(version: .v10, openURLHandler: urlOpener)
        let components = [
            ComponentImplementation(api: DenseCatalogSchema.button) { node in
                A2UIButton(node: node)
                    .keyboardShortcut(node.string(for: "variant") == "primary" ? .defaultAction : nil)
            },
            ComponentImplementation(api: DenseCatalogSchema.surfaceLink) { SurfaceLinkView(node: $0, namespace: namespace) },
            ComponentImplementation(api: DenseCatalogSchema.statusBadge) { StatusBadgeView(node: $0) },
            ComponentImplementation(api: DenseCatalogSchema.keyValue) { KeyValueView(node: $0) },
            ComponentImplementation(api: DenseCatalogSchema.section) { SectionView(node: $0) },
            ComponentImplementation(api: DenseCatalogSchema.toolbarButton) { ToolbarButtonView(node: $0) },
        ]
        let functions: [any FunctionImplementation] = [
            DenseFunction(DenseCatalogSchema.focusSurface) { args in
                try focus(args["ref"]?.stringValue ?? "", namespace: namespace)
            },
            DenseFunction(DenseCatalogSchema.invokeCommand) { args in
                try invoke(args["id"]?.stringValue ?? "", args["args"])
            },
            DenseFunction(DenseCatalogSchema.copyText) { args in
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(args["text"]?.stringValue ?? "", forType: .string)
            },
        ]
        return [basic, DenseCatalogSchema.catalog(basic: basic, components: components, functions: functions)]
    }

    /// The tab a surface reference names, "surface/NAME" or just "NAME", in `namespace`.
    static func surfaceID(_ ref: String, namespace: String) -> String {
        objectID(namespace, ref.hasPrefix("surface/") ? String(ref.dropFirst("surface/".count)) : ref)
    }

    /// The window the user just clicked in: the one a panel's sheet is on, for a click in it.
    @MainActor
    static var keyController: TerminalController? {
        let window = NSApp.keyWindow
        return (window?.sheetParent ?? window)?.windowController as? TerminalController
    }

    /// Shows a tab, in the Space it is in, in the window clicked in.
    @MainActor
    static func focus(_ ref: String, namespace: String) throws {
        guard let tabs = keyController?.spaceTabs, tabs.show(surfaceID: surfaceID(ref, namespace: namespace)) else {
            throw DenseFunctionError(message: "No tab \(ref)")
        }
    }

    // ponytail: only Ghostty's actions; commands from Extensions come with the extension-resources design.
    /// Runs a Ghostty action, such as "new_tab" or "goto_tab:2", on the terminal of the
    /// window clicked in, as a key binding would. `args`, if any, goes after a colon.
    @MainActor
    private static func invoke(_ id: String, _ args: JSONValue?) throws {
        let arg = args?.stringValue ?? args?.intValue.map(String.init) ?? args?.boolValue.map(String.init)
        let action = arg.map { "\(id):\($0)" } ?? id
        guard let surface = keyController?.focusedSurface?.surface,
              ghostty_surface_binding_action(surface, action, UInt(action.utf8.count)) else {
            throw DenseFunctionError(message: "Could not run \(action)")
        }
    }
}

/// Opens links from the basic catalog's openUrl as terminal links open: see SpaceTabs.openWeb.
final class A2UIURLOpener: OpenURLHandler {
    func open(_ url: URL) {
        DispatchQueue.main.async { SpaceTabs.openWeb(url) }
    }
}

struct DenseFunctionError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// One of dense's functions: renderer only, and only from a click.
private final class DenseFunction: FunctionImplementation, @unchecked Sendable {
    let api: FunctionAPI
    private let run: @MainActor ([String: JSONValue]) throws -> Void

    init(_ api: FunctionAPI, run: @escaping @MainActor ([String: JSONValue]) throws -> Void) {
        self.api = api
        self.run = run
    }

    @MainActor
    func evaluate(arguments: [String: JSONValue], context: DataContext) throws -> JSONValue {
        try run(arguments)
        return .null
    }
}

/// A chip for a tab: its state, an icon and a label. A click shows the tab.
private struct SurfaceLinkView: View {
    let node: Node
    let namespace: String
    @ObservedObject private var store = SpaceStore.shared

    var body: some View {
        let ref = node.string(for: "surface") ?? ""
        let tab = store.surfaces[DenseCatalog.surfaceID(ref, namespace: namespace)]
        let den = tab.flatMap(store.den(of:))
        Button {
            try? DenseCatalog.focus(ref, namespace: namespace)
        } label: {
            HStack(spacing: 4) {
                if node.bool(for: "showState") == true {
                    Circle().fill(Self.color(den?.status?.phase)).frame(width: 6, height: 6)
                }
                Image(systemName: tab?.spec.web != nil ? "globe" : tab?.spec.ui != nil ? "square.grid.2x2"
                      : den?.agent == true ? "sparkle" : "terminal")
                    .imageScale(.small)
                Text(node.string(for: "label") ?? tab?.spec.title ?? ref).lineLimit(1)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.primary.opacity(0.08)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(tab == nil)
        .help(den?.status?.phase ?? (tab == nil ? "No such tab" : ""))
    }

    private static func color(_ phase: String?) -> Color {
        switch phase {
        case "Running": return .green
        case "Pending": return .orange
        case "Failed", "Lost": return .red
        default: return .secondary
        }
    }
}

/// A short state, such as a merge request's or CI's, in a color for its kind.
private struct StatusBadgeView: View {
    let node: Node

    var body: some View {
        let color = Self.color(node.string(for: "kind"))
        Text(node.string(for: "text") ?? "")
            .font(.caption)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .foregroundStyle(color)
            .background(Capsule().fill(color.opacity(0.15)))
    }

    /// The colors of the sidebar's state dots and badges (see `SpaceRow`).
    static func color(_ kind: String?) -> Color {
        switch kind {
        case "ok": return .green
        case "warn": return .orange
        case "error": return .red
        case "busy": return .blue
        default: return .secondary
        }
    }
}

/// A button as dense draws its own in the sidebar and the titlebar: an SF Symbol in a
/// 22-point square, secondary, or in the color `kind` gives a StatusBadge. Without an
/// action it is the symbol alone, for a Modal to use as its trigger: a click on it
/// opens the Modal, which a Button would swallow.
private struct ToolbarButtonView: View {
    let node: Node

    var body: some View {
        let symbol = Image(systemName: node.string(for: "icon") ?? "questionmark")
            .frame(width: 22, height: 22)
            .contentShape(Rectangle())
            .foregroundStyle(StatusBadgeView.color(node.string(for: "kind")))
        Group {
            if let action = node.action(for: "action", userActivation: true) {
                Button { action() } label: { symbol }.buttonStyle(.plain)
            } else {
                symbol
            }
        }
        .help(node.string(for: "help") ?? "")
    }
}

/// Facts in two columns. `rows` is a list of {"key", "value"} objects, or one object whose
/// keys and values are the rows.
private struct KeyValueView: View {
    let node: Node

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 2) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    Text(row.key).foregroundStyle(.secondary)
                    Text(row.value).lineLimit(1).truncationMode(.middle)
                }
            }
        }
        .font(.caption)
    }

    private var rows: [(key: String, value: String)] {
        switch node.jsonValue(for: "rows") {
        case .array(let items):
            return items.compactMap { item in
                guard let key = item.objectValue?["key"]?.stringValue else { return nil }
                return (key, item.objectValue?["value"].map(Self.text) ?? "")
            }
        case .object(let object):
            return object.map { ($0.key, Self.text($0.value)) }
        default:
            return []
        }
    }

    private static func text(_ value: JSONValue) -> String {
        value.stringValue ?? value.intValue.map(String.init) ?? value.doubleValue.map { String($0) }
            ?? value.boolValue.map(String.init) ?? ""
    }
}

/// A group with a title that folds away. `collapsed` bound to the data model folds it
/// there, so the Extension sees it; otherwise it folds here only.
private struct SectionView: View {
    let node: Node
    @State private var folded: Bool?

    var body: some View {
        let binding: DataBinding<Bool>? = node.dataBinding(for: "collapsed")
        let collapsed = binding?.value ?? folded ?? node.bool(for: "collapsed") ?? false
        VStack(alignment: .leading, spacing: 4) {
            Button {
                if let binding { binding.set(!collapsed) } else { folded = !collapsed }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: collapsed ? "chevron.right" : "chevron.down").imageScale(.small)
                    Text(node.string(for: "title") ?? "").font(.caption.weight(.semibold))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            if !collapsed, let child = node.child(for: "child") {
                ComponentNodeView(node: child)
            }
        }
    }
}
