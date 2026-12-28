import AppKit

/// The hint under one of Duck's menu bar items, shown when the pointer rests on it.
///
/// Drawn by Duck, not by macOS, because on macOS 27.2 a menu bar tooltip can stay on screen
/// after the pointer has left: https://developer.apple.com/forums/thread/856187
/// This one closes when the pointer leaves, and does not rely on being told: while it is up
/// it checks where the pointer is itself. It also closes on any click, and by itself after
/// a few seconds.
final class Hint: NSObject {
    /// What to say, asked for as the hint opens. Nil shows nothing.
    private let text: () -> String?
    private weak var button: NSStatusBarButton?
    private var area: NSTrackingArea?
    private var panel: NSPanel?
    private var opening: Timer?
    private var watch: Timer?
    private var clicks: Any?
    /// Where the pointer came onto the item, and how far it may stray and still be on the item.
    /// Measured from the pointer, because an item's window can report an old place.
    private var anchor = NSPoint.zero

    private static let delay: TimeInterval = 0.8
    private static let longest: TimeInterval = 8
    private static let checkEvery: TimeInterval = 0.1

    init(on button: NSStatusBarButton, text: @escaping () -> String?) {
        self.button = button
        self.text = text
        super.init()
        track()
    }

    private func track() {
        if let area { button?.removeTrackingArea(area) }
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        button?.addTrackingArea(area)
        self.area = area
    }

    deinit {
        if let area { button?.removeTrackingArea(area) }
        close()
    }

    @objc(mouseEntered:) func mouseEntered(_ event: NSEvent) {
        close()
        anchor = NSEvent.mouseLocation
        let timer = Timer(timeInterval: Self.delay, repeats: false) { [weak self] _ in self?.open() }
        RunLoop.main.add(timer, forMode: .common)
        opening = timer
        // A click means the person already knows what the item does.
        clicks = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            self?.close()
            return event
        }
    }

    @objc(mouseExited:) func mouseExited(_ event: NSEvent) { close() }

    func close() {
        opening?.invalidate()
        opening = nil
        watch?.invalidate()
        watch = nil
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = nil
        panel?.orderOut(nil)
        panel = nil
    }

    /// True while the pointer is in the menu bar and still over the item.
    private func pointerIsOnItem(within reach: CGFloat) -> Bool {
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) })
        else { return false }
        return pointer.y >= Self.barBottom(of: screen) && abs(pointer.x - anchor.x) <= reach
    }

    private static func barBottom(of screen: NSScreen) -> CGFloat {
        min(screen.visibleFrame.maxY, screen.frame.maxY - NSStatusBar.system.thickness)
    }

    private func open() {
        opening = nil
        let reach = max(button?.bounds.width ?? 0, 18)
        // The pointer may have left without a word. Then nothing opens.
        guard pointerIsOnItem(within: reach), NSEvent.pressedMouseButtons == 0,
              let text = text(),
              let screen = NSScreen.screens.first(where: { NSMouseInRect(anchor, $0.frame, false) })
        else {
            close()
            // macOS may still count the pointer as on the item, and would then keep quiet the
            // next time it really arrives. Starting over clears that.
            track()
            return
        }

        let panel = Self.makePanel(saying: text)
        let size = panel.frame.size
        let x = min(max(anchor.x, screen.frame.minX + 4), screen.frame.maxX - size.width - 4)
        panel.setFrameOrigin(NSPoint(x: x, y: Self.barBottom(of: screen) - size.height - 4))
        panel.orderFrontRegardless()
        self.panel = panel

        let opened = Date()
        let timer = Timer(timeInterval: Self.checkEvery, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            if !self.pointerIsOnItem(within: reach) || NSEvent.pressedMouseButtons != 0
                || Date().timeIntervalSince(opened) > Self.longest {
                self.close()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        watch = timer
    }

    /// Looks like the system's own tooltip, and never takes a click or the keyboard.
    private static func makePanel(saying text: String) -> NSPanel {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .toolTipsFont(ofSize: 0)
        label.isSelectable = false
        label.preferredMaxLayoutWidth = 260
        let words = label.fittingSize
        let inset = NSSize(width: 7, height: 4)
        label.frame = NSRect(origin: NSPoint(x: inset.width, y: inset.height), size: words)

        let size = NSSize(width: words.width + inset.width * 2, height: words.height + inset.height * 2)
        let back = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        back.material = .toolTip
        back.state = .active
        back.wantsLayer = true
        back.layer?.cornerRadius = 5
        back.layer?.masksToBounds = true
        back.addSubview(label)

        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.contentView = back
        return panel
    }
}
