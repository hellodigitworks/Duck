import AppKit
import SwiftUI
import Combine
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

    private let host: NSHostingController<PreferencesView>
    private var cancellables = Set<AnyCancellable>()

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
        let host = NSHostingController(
            rootView: PreferencesView(preferences: .shared, login: LoginItemModel(),
                                      updates: .shared, notes: .shared, badge: .shared))
        // fit() sizes the window. Left to itself the view would fight it.
        host.sizingOptions = []
        window.contentViewController = host
        self.host = host
        window.setContentSize(NSSize(width: 380, height: Self.height))
        window.setFrameAutosaveName(Self.frameName)
        super.init(window: window)

        // The badge row opens its chips, or says what went wrong. Read once the view has it too.
        Publishers.CombineLatest(Badge.shared.$isOn, Badge.shared.$message)
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.fit(animated: true) }
            .store(in: &cancellables)
    }

    /// Makes the window taller when its rows no longer fit, so the foot is never cut off. The top
    /// edge stays where it is.
    private func fit(animated: Bool) {
        guard let window, let content = window.contentView else { return }
        let rows = host.sizeThatFits(in: NSSize(width: content.frame.width, height: 0)).height
        let needed = ceil(rows + content.safeAreaInsets.top)
        window.contentMinSize.height = needed
        let missing = needed - content.frame.height
        guard missing > 0 else { return }
        var frame = window.frame
        frame.origin.y -= missing
        frame.size.height += missing
        if let screen = window.screen?.visibleFrame { frame.origin.y = max(frame.origin.y, screen.minY) }
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        window.setFrame(frame, display: true, animate: animated && !still && window.isVisible)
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
        fit(animated: false)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
