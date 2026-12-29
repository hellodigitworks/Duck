import Foundation

/// What a line of the unified log means to Duck.
enum LogEvent: Equatable, Sendable {
    /// MenuBarAgent reports a Live Activity as active.
    case liveActivityActive
    /// AXVisualSupportAgent is showing its fallback menu bar icon.
    case menuExtraShown
    /// AXVisualSupportAgent took its fallback menu bar icon away, as when the screen locks.
    case menuExtraRemoved
    /// MenuBarAgent registered a scene for the fallback icon. Snapshot variants also come back
    /// when Duck's own live flip allows the icon for a moment.
    case statusItemRegistered(isSnapshot: Bool)
    /// MenuBarAgent dropped a scene of the fallback icon.
    case statusItemUnregistered
    /// Control Center's allowlist changed.
    case trackedPreferencesChanged
}
