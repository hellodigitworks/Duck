import Foundation
import os

/// Hides the Protection Override icon before it's drawn.
///
/// MenuBarAgent ignores the allowlist when AXVisualSupportAgent adds its icon and only obeys a change
/// from allowed to disallowed after that. It takes about a quarter of a second to draw a new icon, so
/// Duck leaves the entry allowed while there is no icon and disallows it as soon as the log shows that
/// MenuBarAgent created one. A change just milliseconds earlier is ignored. One change can't be missed,
/// unlike two in a row, and needs no Protection Override.
///
/// Every method can be called from any thread. Writes run in order on one queue.
final class IconInterceptor: Sendable {
    private struct State {
        var isRunning = false
        /// The entry is allowed and there's no icon.
        var isArmed = false
        /// Bumped to call off an arming that hasn't been written yet.
        var arming = 0
        /// Writes "disallowed" from a list prepared earlier. False if that's out of date.
        var quickDisallow: (@Sendable () -> Bool)?
        var caughtAt: Date = .distantPast
        /// Keeps App Nap from slowing down an app that has no window.
        var activity: (any NSObjectProtocol)?
    }

    /// AXVisualSupportAgent logs that it removed its icon just before MenuBarAgent drops it. Allowing
    /// the entry in between would bring the old icon back.
    private let armDelay: TimeInterval
    private static let log = Logger(subsystem: "com.hdw.duck", category: "menubar")
    /// MenuBarAgent usually creates the item within 10 ms of registering the icon, and within half a
    /// second on a very busy Mac.
    private let createDelay: TimeInterval
    /// MenuBarAgent can take a couple of seconds to register an icon while the Mac is busy waking.
    private let registerDelay: TimeInterval
    private let write: @Sendable (_ allowed: Bool) -> Bool
    private let prepareDisallow: @Sendable () -> (@Sendable () -> Bool)?
    private let state = OSAllocatedUnfairLock(uncheckedState: State())
    private let queue = DispatchQueue(label: "com.hdw.duck.IconInterceptor", qos: .userInteractive)

    init(armDelay: TimeInterval = 0.4, createDelay: TimeInterval = 0.5, registerDelay: TimeInterval = 5,
         prepareDisallow: @escaping @Sendable () -> (@Sendable () -> Bool)? = { nil },
         write: @escaping @Sendable (_ allowed: Bool) -> Bool) {
        self.prepareDisallow = prepareDisallow
        self.armDelay = armDelay
        self.createDelay = createDelay
        self.registerDelay = registerDelay
        self.write = write
    }

    /// True while the entry is allowed on purpose, so nothing should "repair" it.
    var isArmed: Bool { state.withLock { $0.isArmed } }

    /// When an icon was last disallowed as it registered.
    var caughtAt: Date { state.withLock { $0.caughtAt } }

    /// The icon can still look present for a moment after it was caught. Flipping then would show it.
    func isSettling(at now: Date) -> Bool { now.timeIntervalSince(caughtAt) < 1.5 }

    func start() {
        state.withLockUnchecked { state in
            state.isRunning = true
            guard state.activity == nil else { return }
            state.activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep, reason: "Hiding the menu bar icon as it appears")
        }
    }

    private func endActivity() {
        let activity = state.withLockUnchecked { state in
            defer { state.activity = nil }
            return state.activity
        }
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
    }

    /// Stops and puts the entry back to disallowed. Returns once that's written, or gives up on a stuck
    /// write after a second so it can't hold up quitting.
    func stop() {
        state.withLock { $0.isRunning = false }
        disarm()
        drain()
        endActivity()
    }

    private func drain() {
        let drained = DispatchSemaphore(value: 0)
        queue.async { drained.signal() }
        _ = drained.wait(timeout: .now() + 1)
    }

    /// Stops without writing, for when the original settings are about to be restored. Call
    /// `finishWrites()` before restoring them.
    func abandon() {
        state.withLock {
            $0.isRunning = false
            $0.isArmed = false
            $0.arming += 1
        }
        endActivity()
    }

    /// Returns once a write that already began is done, however long it takes. Not for the main thread.
    func finishWrites() { queue.sync {} }

    /// The icon is gone: get ready for the next one.
    func iconRemoved() {
        // Already waiting: call off hiding the icon that just went away.
        state.withLock { if $0.isArmed { $0.arming += 1 } }
        arm(after: armDelay)
    }

    /// Gets ready for the next icon if `isAbsent` says there's none now. An icon that registers during
    /// the check calls it off: allowing the entry then would leave that icon showing.
    func arm(ifAbsent isAbsent: () -> Bool) {
        let before = state.withLock { $0.arming }
        guard isAbsent() else { return }
        arm(after: 0, ifUnchangedSince: before)
    }

    private func arm(after delay: TimeInterval, ifUnchangedSince before: Int? = nil) {
        let arming = state.withLock { state -> Int? in
            guard state.isRunning, !state.isArmed, before == nil || before == state.arming else { return nil }
            state.arming += 1
            return state.arming
        }
        guard let arming else { return }
        queue.asyncAfter(deadline: .now() + delay) { [self] in
            // Armed before the write, so a check running right now doesn't undo it.
            let isCurrent = state.withLock { state in
                guard state.isRunning, state.arming == arming else { return false }
                state.isArmed = true
                return true
            }
            guard isCurrent else { return }
            if write(true) {
                prepare()
                Self.log.notice("Ready to catch the next menu bar icon")
            } else {
                state.withLock { $0.isArmed = false }
            }
        }
    }

    /// The allowlist changed, so what's prepared may be out of date.
    func allowlistChanged() {
        queue.async { [self] in if isArmed { prepare() } }
    }

    /// Only on `queue`.
    private func prepare() {
        let quickDisallow = prepareDisallow()
        state.withLockUnchecked { $0.quickDisallow = quickDisallow }
    }

    /// A flip or a repair left the entry disallowed. If the icon went away during it, get ready for the
    /// next one again. If Duck was already waiting when a flip began (Try Again), the icon was showing
    /// after all, and allowing the entry would bring it back.
    func entryDisallowed(wasArmed: Bool) {
        queue.async { [self] in
            guard isArmed else { return }
            if !wasArmed, write(true) {
                prepare()
            } else {
                state.withLockUnchecked {
                    $0.isArmed = false
                    $0.quickDisallow = nil
                }
            }
        }
    }

    /// AXVisualSupportAgent says it's showing its icon, and MenuBarAgent should register it soon. If the
    /// log never says so, this hides the icon anyway.
    func iconShown() {
        let arming = state.withLock { $0.arming }
        queue.asyncAfter(deadline: .now() + registerDelay) { [self] in
            if state.withLock({ $0.arming == arming }) { disarmNow(caughtAt: Date()) }
        }
    }

    /// MenuBarAgent registered the icon and is about to create its item, which `iconCreated()` reports.
    /// If a macOS update changes that log line, this hides the icon a moment later.
    func iconRegistered() {
        let arming = state.withLock { state in
            state.arming += 1
            return state.arming
        }
        queue.asyncAfter(deadline: .now() + createDelay) { [self] in
            if state.withLock({ $0.arming == arming }) { disarmNow(caughtAt: Date()) }
        }
    }

    /// MenuBarAgent created the icon's item, or it's already on screen.
    func iconCreated() {
        Self.log.debug("MenuBarAgent created the icon")
        disarm(caughtAt: Date())
    }

    /// The entry goes back to disallowed because Duck can no longer tell when an icon registers.
    func disarm() {
        disarm(caughtAt: nil)
    }

    private func disarm(caughtAt: Date?) {
        state.withLock { $0.arming += 1 }
        queue.async { [self] in disarmNow(caughtAt: caughtAt) }
    }

    /// Only on `queue`.
    private func disarmNow(caughtAt: Date?) {
        let (wasArmed, quickDisallow) = state.withLockUnchecked { state in
            defer { state.quickDisallow = nil }
            guard state.isArmed else { return (false, state.quickDisallow) }
            state.isArmed = false
            if let caughtAt { state.caughtAt = caughtAt }
            return (true, state.quickDisallow)
        }
        guard wasArmed else { return }
        // Only a new icon is urgent. Otherwise start from the list as it is now.
        let written = (caughtAt != nil && quickDisallow?() == true) || write(false)
        Self.log.notice("\(caughtAt == nil ? "Stopped waiting for" : "Caught", privacy: .public) a menu bar icon, written: \(written)")
    }
}
