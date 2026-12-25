import Foundation
import Testing
@testable import Ghostty

struct PresenceTests {
    @Test func movingTheMouseTellsOnceASecond() {
        var presence = Presence()
        // A bump of the desk, and another one much later: they don't add up.
        let bumps = [presence.moved(by: 5, at: 10), presence.moved(by: 16, at: 60)]
        #expect(bumps == [false, false])
        let far = presence.moved(by: 5, at: 60.1)
        #expect(far)
        let soon = (1...9).map { presence.moved(by: 50, at: 60.1 + Double($0) / 10) }
        #expect(!soon.contains(true))
        let later = presence.moved(by: 50, at: 61.2)
        #expect(later)
    }

    @Test func aNudgeKeepsTheColumnsAndRows() throws {
        var master: Int32 = -1, slave: Int32 = -1
        var size = winsize(ws_row: 45, ws_col: 160, ws_xpixel: 1280, ws_ypixel: 720)
        var name = [CChar](repeating: 0, count: 128)
        #expect(openpty(&master, &slave, &name, nil, &size) == 0)
        defer { close(master); close(slave) }
        Presence.nudge(tty: String(cString: name))
        #expect(ioctl(slave, TIOCGWINSZ, &size) == 0)
        #expect(size.ws_col == 160 && size.ws_row == 45 && size.ws_ypixel == 720)
        // Without a change, no program would be told.
        #expect(size.ws_xpixel == 1281)
    }
}
