import AppKit
import SwiftUI
import DuckBadge
import DuckCore

/// One preferences window for the life of the app. Closing it just hides it.
/// Cream, always: the window forces the light appearance so the system controls agree with it.
final class PreferencesWindowController: NSWindowController {
    static let shared = PreferencesWindowController()

    /// Where the window's size and position are remembered. Written once: the name was
    /// typed twice before, and the copy in show() went on restoring the frame from before
    /// the updates row, so the window kept coming back too short for its own contents.
    /// Bumped whenever a row is added, so nobody is handed a frame that now clips.
    private static let frameName = "DuckPreferences4"

    /// Taller where the badge row and its chips are there.
    private static let height: CGFloat = Badge.isSupported ? 592 : 504

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: Self.height),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false)
        window.title = "Duck"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: .aqua)
        window.backgroundColor = NSColor(red: 0.957, green: 0.937, blue: 0.902, alpha: 1)
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        // Small: the rows and the foot, nothing else.
        window.contentMinSize = NSSize(width: 360, height: Self.height - 32)
        window.contentViewController = NSHostingController(
            rootView: PreferencesView(preferences: .shared, login: LoginItemModel(),
                                      updates: .shared, notes: .shared, badge: .shared))
        window.setContentSize(NSSize(width: 380, height: Self.height))
        window.setFrameAutosaveName(Self.frameName)
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Not used")
    }

    func show() {
        guard let window else { return }
        if !window.isVisible, !window.setFrameUsingName(Self.frameName) {
            window.center()
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
