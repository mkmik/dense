import AppKit
import Combine

/// How long each Space was in front, by day, for the sidebar filter's "@today",
/// "@yesterday" and "@2026-12-11": the Spaces you worked in that day.
///
/// Every `tick` seconds, the Space shown in the key window gets `tick` seconds, if dense is
/// the active app and the Mac was used in the last `idle` seconds. A Space counts as visited
/// on a day once it has `minimum` seconds, so passing through it on the way to another
/// (Go Back, ⌘K) doesn't count. Kept in the user defaults, one key per day
/// ("dense.visits.2026-12-15"), each a dictionary of seconds by Space id, so that a heatmap
/// can be drawn from them later.
final class Visits: ObservableObject {
    static let shared = Visits()

    static let tick = 5
    static let minimum = 10
    static let idle: TimeInterval = 5 * 60
    /// A day starts at 04:00, so work late at night counts toward the day it began.
    static let dayStart: TimeInterval = 4 * 3600

    private var today = Visits.day(of: Date())

    private init() {
        // On the main run loop, whichever thread asks first, as count() looks at the windows.
        // The run loop keeps it.
        let timer = Timer(timeInterval: TimeInterval(Self.tick), repeats: true) { [weak self] _ in self?.count() }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
    }

    private static func key(_ day: String) -> String { "dense.visits.\(day)" }

    /// The seconds each Space, by id, was in front on `day` ("2026-12-15").
    func seconds(on day: String) -> [String: Int] {
        UserDefaults.standard.dictionary(forKey: Self.key(day)) as? [String: Int] ?? [:]
    }

    /// The ids of the Spaces visited on `day` ("2026-12-15").
    func visited(on day: String) -> Set<String> {
        Set(seconds(on: day).filter { $0.value >= Self.minimum }.keys)
    }

    /// Gives the Space in front its tick. Tells the sidebar when the Spaces visited today
    /// change: a Space reaches `minimum`, or a new day starts.
    private func count() {
        let day = Self.day(of: Date())
        if day != today {
            today = day
            objectWillChange.send()
        }
        let window = NSApp.keyWindow.map { $0.sheetParent ?? $0 }
        guard NSApp.isActive,
              CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) < Self.idle,
              let id = (window?.windowController as? TerminalController)?.spaceTabs.selected else { return }
        var spent = seconds(on: day)
        let before = spent[id] ?? 0
        spent[id] = before + Self.tick
        if before < Self.minimum, before + Self.tick >= Self.minimum { objectWillChange.send() }
        UserDefaults.standard.set(spent, forKey: Self.key(day))
    }

    /// The day `date` is in ("2026-12-15"), or `offset` days from it, with days starting at
    /// `dayStart`, in the Mac's time zone.
    static func day(of date: Date, offset: Int = 0) -> String {
        let calendar = Calendar(identifier: .gregorian)
        let date = calendar.date(byAdding: .day, value: offset, to: date.addingTimeInterval(-dayStart)) ?? date
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// The day a filter word names ("@today", "@yesterday", "@2026-12-11"), or nil if it
    /// names none.
    static func day(named word: some StringProtocol, now: Date = Date()) -> String? {
        switch word.lowercased() {
        case "@today": return day(of: now)
        case "@yesterday": return day(of: now, offset: -1)
        default:
            return word.range(of: #"^@\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil ? String(word.dropFirst()) : nil
        }
    }
}
