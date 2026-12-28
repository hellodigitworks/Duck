import Foundation

/// macOS said the Protection Override icon is about to appear (the Mac woke, the screen was unlocked, or
/// the user just hid a Live Activity), so Duck removes it as soon as it's there instead of waiting for
/// it to stay on screen.
struct IconExpectation: Sendable {
    private static let duration: TimeInterval = 15

    /// Scenes registered from then on belong to the expected icon.
    private(set) var since: Date = .distantPast
    private var notedAt: Date = .distantPast

    mutating func note(since: Date, at now: Date) {
        self.since = since
        notedAt = now
    }

    mutating func cancel() { self = IconExpectation() }

    func isActive(at now: Date) -> Bool { now < notedAt.addingTimeInterval(Self.duration) }

    /// How long the icon must stay on screen before it's removed.
    func settle(at now: Date, normally: TimeInterval) -> TimeInterval {
        isActive(at: now) ? 0.3 : normally
    }

    /// When a check that began at `start` stops looking. The icon can take seconds to appear once it's
    /// expected, so a check that was already running then looks for longer.
    func deadline(start: Date, at now: Date, normalSettle: TimeInterval) -> Date {
        guard isActive(at: now) else { return start.addingTimeInterval(1 + normalSettle) }
        return max(start, notedAt).addingTimeInterval(4 + settle(at: now, normally: normalSettle))
    }
}
