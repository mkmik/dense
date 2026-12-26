import Foundation

/// Gives a den's terminal this window's size when someone moves the mouse over it.
///
/// A den has one size, that of the client used last: the one that was attached, typed in,
/// focused or resized. So after using it on a phone, it stays as narrow as the phone, also
/// for someone who is back at the Mac and only looks. Focus alone does not tell that anyone
/// is there: the terminal can have kept it all the time. Moving the mouse does.
struct Presence {
    /// How far the mouse has to move, in points, so that a bump of the desk is not enough.
    static let distance: CGFloat = 20
    /// How long it may rest on the way, in seconds.
    static let pause: TimeInterval = 1
    /// How often to tell den, in seconds, while the mouse keeps moving.
    static let interval: TimeInterval = 1

    private var moved: CGFloat = 0
    private var last: TimeInterval = -.infinity
    private var told: TimeInterval = -.infinity

    /// The mouse moved over the terminal by `points`, at `time` in seconds. Says whether to
    /// tell den now, with `nudge`.
    mutating func moved(by points: CGFloat, at time: TimeInterval) -> Bool {
        if time - last > Self.pause { moved = 0 }
        last = time
        moved += points
        guard moved >= Self.distance, time - told >= Self.interval else { return false }
        moved = 0
        told = time
        return true
    }

    /// Makes the program in a terminal look at its size again. It is den attach, which then
    /// sends its size to den, and den takes the size it was sent last. It works through ssh
    /// too, with a den attach on another machine.
    ///
    /// The kernel signals a program (SIGWINCH) only when something about the size changes, and
    /// so does sshd. So this changes the width in pixels by one, which den does not use, and
    /// keeps the columns and rows.
    static func nudge(tty: String) {
        let fd = open(tty, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard fd >= 0 else { return }
        defer { close(fd) }
        var size = winsize()
        guard ioctl(fd, TIOCGWINSZ, &size) == 0 else { return }
        size.ws_xpixel ^= 1
        _ = ioctl(fd, TIOCSWINSZ, &size)
    }
}
