import Foundation
import CoreGraphics

/// Whether someone is using the menu bar right now: a menu open from any icon or app, or a
/// panel hanging under the bar. Auto-hide waits while this is true, so the icons do not
/// vanish from under an open menu.
///
/// Read from the window list, which gives every window's layer and bounds without any
/// permission. Measured on macOS 27: a menu sits at layer 101, and a popover or panel
/// opened from a menu bar icon sits at layer 25, its top a little under the bar. Layer 25 is
/// also used by windows that stay up all day, so those only count when they hang from the
/// bar, never when they sit elsewhere on the screen.
public enum BarInUse {
    public struct Window: Equatable {
        public var layer: Int
        public var ownerPID: Int32
        public var owner: String
        public var bounds: CGRect
        public var alpha: Double
        /// Owned by Control Center or Notification Center, which draw the battery, Wi-Fi,
        /// sound and clock menus, and the panels of most system icons.
        public var fromSystemBar: Bool

        public init(layer: Int, ownerPID: Int32, owner: String, bounds: CGRect, alpha: Double, fromSystemBar: Bool = false) {
            self.layer = layer
            self.ownerPID = ownerPID
            self.owner = owner
            self.bounds = bounds
            self.alpha = alpha
            self.fromSystemBar = fromSystemBar
        }
    }

    static let menuLayer = 101
    static let panelLayers = 20...100
    static let menuBarLayer = 24
    /// How far below the bar a panel's top edge may sit and still hang from it. A popover
    /// leaves room for its arrow and a gap, measured at 44pt on macOS 27.
    static let hangReach: CGFloat = 60

    /// True when one of these windows is a menu, or a panel hanging from the bar.
    /// `barBottoms` holds the y of each screen's menu bar bottom, in window-list
    /// coordinates (top left of the main screen is 0,0, y grows down).
    public static func isInUse(_ windows: [Window], ownPID: Int32, barBottoms: [CGFloat]) -> Bool {
        windows.contains { window in
            guard window.ownerPID != ownPID, window.owner != "Window Server", window.alpha > 0.05,
                  window.bounds.width >= 40, window.bounds.height >= 20
            else { return false }
            if window.layer == menuLayer { return true }
            // Measured on macOS 27: opening the battery or Wi-Fi menu puts up a full-screen
            // window at layer 23 owned by Notification Center. It is only there while a
            // system menu is open.
            if window.fromSystemBar, panelLayers.contains(window.layer), window.layer != menuBarLayer { return true }
            guard panelLayers.contains(window.layer), window.layer != menuBarLayer else { return false }
            // Hangs from the bar: starts at its bottom edge or a little below, never over it.
            return barBottoms.contains { window.bounds.minY >= $0 - 2 && window.bounds.minY <= $0 + hangReach }
        }
    }

    /// Two seconds after the last menu or panel closes, so the icons do not leave while
    /// the pointer is still on its way out.
    public static let graceAfterClose: TimeInterval = 2
    public static let pollInterval: TimeInterval = 0.5
}

extension BarInUse {
    /// The apps that draw the system's own menu bar menus.
    public static let systemBarApps: Set<String> = ["com.apple.controlcenter", "com.apple.notificationcenterui"]
}
