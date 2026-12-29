import AppKit
import Combine
import QuartzCore
import DuckBadge
import DuckCore

/// Owns Duck's items in the menu bar and the hiding.
///
/// Two things show. The mark, which is clicked, and the line just to its left. Every icon
/// left of the line hides. Every icon between the line and the mark, and right of the
/// mark, stays. So the bar says what will happen: drag an icon left past the line to hide
/// it, drag it right past the line to keep it. Duck never moves anything to make that true.
///
/// How hiding works: macOS lays out menu bar icons from the right, and an icon that does
/// not fit drops off the left end. The line is an item too. To hide, it drops its picture
/// and widens until nothing to its left fits. A few blank items beside it carry the rest of
/// the width, because macOS 27 will not let one item take more than about half the
/// screen. Narrow them again and every icon comes straight back.
///
/// Why this shape, rebuilt for 1.1.3. Up to 1.1.2 the push came from blank items that had
/// to sit right against the mark, and the hiding zone was marked by a line far out to the
/// left. macOS moves other apps' icons between Duck's items whenever it likes, and a person
/// dragging icons around does too, so the blank items were forever being found out of place
/// and Duck kept tearing its items down and making them again. That moved the mark, made
/// icons jump sides, and undid what the person had just arranged. Now the boundary is the
/// line the person can see, whatever sits between it and the mark is there on purpose, and
/// Duck only ever puts its items back on its own when the mark has gone missing at launch.
final class StatusBarController: NSObject, NSMenuDelegate {
    private let preferences: Preferences
    private let checkForUpdates: () -> Void

    /// Every item Duck owns: mark, line, then the blank pushers.
    private var items: [NSStatusItem]
    /// The names this seating goes by, mark first. Kept so the older ones can be dropped.
    private var seatedNames: [String]
    /// The width constraint macOS puts on each item, kept so it can be set to zero.
    private var widthHolders: [ObjectIdentifier: NSLayoutConstraint] = [:]

    /// The item the person sees and clicks.
    private var mark: NSStatusItem { items[0] }
    /// The visible boundary. Everything on its left hides.
    private var line: NSStatusItem { items[1] }
    /// Blank items left of the line that carry the width the line cannot.
    private var pushers: [NSStatusItem] { Array(items.dropFirst(2)) }
    /// The line and the pushers, in the order they fill.
    private var pushing: [NSStatusItem] {
        items.dropFirst().filter { !strays.contains(ObjectIdentifier($0)) }
    }
    /// Pushers that landed right of the line. Widening one would push the mark, or an icon
    /// the person is keeping, so they sit a hide out.
    private var strays: Set<ObjectIdentifier> = []

    /// Small enough that macOS gives the room away rather than shuffling icons sideways.
    private static let rampStep: CGFloat = 100
    private static let rampDelay = 0.05

    private(set) var isCollapsed = false
    /// True while the items are being made again, so nothing reads half a menu bar.
    private var reseating = false
    private var reseatWork: DispatchWorkItem?
    /// True from a screen change or a wake until the bar has been quiet for a moment.
    private var barSettling = false
    private var settleWork: DispatchWorkItem?
    private static let settleDelay = 1.5
    private var autoHideTimer: Timer?
    private var rampToken = 0
    /// Where the mark is between a plus (0) and an ✕ (1).
    private var markFraction: CGFloat = 1
    private var markAnimation: Timer?
    private var cancellables = Set<AnyCancellable>()
    private lazy var contextMenu = makeContextMenu()

    var openPreferences: (() -> Void)?

    /// The newer version there is to have. While there is one the mark is orange.
    var updateAvailable: String? {
        didSet {
            guard updateAvailable != oldValue else { return }
            mark.button?.image = markImage()
            describeItems()
        }
    }

    /// An app Duck has not seen before that is controlling the Mac, so its badge is showing.
    var newBadgeApp: BadgeApp?
    var hideBadge: ((String) -> Void)?

    private enum MenuTag: Int {
        case showHide = 1, autoHide, update, misplaced, misplacedRule, badge
    }

    init(preferences: Preferences, checkForUpdates: @escaping () -> Void) {
        self.preferences = preferences
        self.checkForUpdates = checkForUpdates

        // The names from last time while macOS still has a place on record for every one of
        // them, so the mark and the line come back exactly where they were. A fresh seating
        // only on the first launch, or when the count of items has changed.
        let count = StatusBarController.pusherCount(for: NSScreen.screens)
        var names = Seating.names(spacers: count, seating: preferences.seating, pushers: preferences.pusherSeating)
        let kept = preferences.seating > 0 && names.allSatisfy(Seating.isKnown)
        if !kept {
            names = StatusBarController.nextNames(spacers: count, preferences: preferences)
            Seating.claim(names, from: preferences.seat)
        }
        seatedNames = names
        // Drops every older name, the far-left line from 1.1.2 included.
        Seating.forget(keeping: seatedNames)
        items = StatusBarController.makeItems(named: names)
        super.init()

        readWidthHolders()
        Log.note("Launched \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") on macOS \(ProcessInfo.processInfo.operatingSystemVersionString), screens \(NSScreen.screens.map { Int($0.frame.width) }), \(pushers.count) pushers, seat \(Int(preferences.seat)) at seating \(preferences.seating), \(kept ? "kept from last time" : "new")")
        configureItems()
        observePreferences()

        NotificationCenter.default.addObserver(
            self, selector: #selector(screenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(macWoke),
            name: NSWorkspace.didWakeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(macWoke),
            name: NSWorkspace.screensDidWakeNotification, object: nil)

        // Stress testing only, never on in normal use: lets a script send the screen and
        // wake changes a monitor or a sleep would.
        if ProcessInfo.processInfo.environment["DUCK_STRESS"] == "1" {
            DistributedNotificationCenter.default().addObserver(
                self, selector: #selector(screenParametersChanged),
                name: Notification.Name("com.hdw.duck.stress.screens"), object: nil)
            DistributedNotificationCenter.default().addObserver(
                self, selector: #selector(macWoke),
                name: Notification.Name("com.hdw.duck.stress.wake"), object: nil)
        }

        // The buttons need a layout pass before their positions can be trusted. Once the
        // bar is ready, honour the chosen auto-hide delay instead of hiding immediately.
        prepareAfterLaunch(attempt: 0)
    }

    // MARK: - Items

    /// Makes one item per name: the mark, then the line, then the pushers. The mark and the
    /// line size themselves to their pictures; the pushers start at nothing.
    private static func makeItems(named names: [String]) -> [NSStatusItem] {
        names.enumerated().map { index, name in
            let item = NSStatusBar.system.statusItem(
                withLength: index < 2 ? NSStatusItem.variableLength : 0)
            item.autosaveName = name
            return item
        }
    }

    private static func makePushers(named names: [String]) -> [NSStatusItem] {
        names.map { name in
            let item = NSStatusBar.system.statusItem(withLength: 0)
            item.autosaveName = name
            return item
        }
    }

    private func readWidthHolders() {
        widthHolders.removeAll()
        for item in items {
            widthHolders[ObjectIdentifier(item)] = StatusBarController.widthHolder(of: item)
        }
        let missing = items.filter { widthHolders[ObjectIdentifier($0)] == nil }.count
        if missing > 0 { Log.note("\(missing) item(s) have no width holder and rest at 16pt") }
    }

    /// The constraint that keeps a status item from reaching zero width.
    private static func widthHolder(of item: NSStatusItem) -> NSLayoutConstraint? {
        guard
            let button = item.button,
            let constraints = button.window?.contentView?.constraintsAffectingLayout(for: .horizontal)
        else {
            return nil
        }
        return constraints.first { $0.secondItem === button.superview }
    }

    /// Takes an item down to nothing, so it leaves no gap, while macOS keeps laying it out.
    /// An empty item is 16pt wide because of the constraint on its content; setting that
    /// constraint to zero, rather than dropping it and sizing the window by hand, keeps the
    /// window following the bar.
    private func shrink(_ item: NSStatusItem) {
        // Length first: setting it puts the constraint back to 16pt.
        if item.length != 0 { item.length = 0 }
        guard let holder = widthHolders[ObjectIdentifier(item)] else { return }
        holder.isActive = true
        if holder.constant != 0 { holder.constant = 0 }
    }

    private func widen(_ item: NSStatusItem, to width: CGFloat) {
        widthHolders[ObjectIdentifier(item)]?.isActive = true
        item.length = width
    }

    /// Where the mark sits now, or nil while the bar has not laid it out yet.
    private var markFrame: CGRect? {
        guard let frame = mark.button?.window?.frame, frame.origin.x > 0 else { return nil }
        return frame
    }

    /// True when hiding is safe: the mark is on the bar and the line is on its left. With
    /// the line on the right, widening it would push the mark itself off the bar.
    private var lineIsLeftOfMark: Bool {
        guard let markFrame, let lineFrame = line.button?.window?.frame, lineFrame.origin.x > 0
        else { return false }
        return lineFrame.maxX <= markFrame.minX + 1
    }

    /// True when the mark was put on the bar and the line is somewhere else entirely:
    /// someone dragged one of them past the other.
    private var lineIsMisplaced: Bool {
        markFrame != nil && line.button?.window?.frame.origin.x ?? 0 > 0 && !lineIsLeftOfMark
    }

    // MARK: - Seating

    /// When the items were last made. New items take a moment to find their place, and
    /// widening one before it has can push the mark off the bar.
    private var seatedAt = Date.distantPast

    /// Makes every item again from the seat on record. Only ever done when the mark has
    /// not appeared at all after waiting at launch. A misplaced line is the person's to
    /// drag back, so it is reported, never fixed by force.
    private func reseat(at seat: Double) {
        guard !reseating else { return }
        reseating = true
        reseatWork?.cancel()
        preferences.seat = min(max(seat, Seating.range.lowerBound), Seating.range.upperBound)
        for item in items { NSStatusBar.system.removeStatusItem(item) }
        let names = StatusBarController.nextNames(spacers: items.count - 1, preferences: preferences)
        strays = []
        Seating.claim(names, from: preferences.seat)
        seatedNames = names
        items = StatusBarController.makeItems(named: names)
        readWidthHolders()
        configureItems()

        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.reseating = false
            self.seatedAt = Date()
            Seating.forget(keeping: self.seatedNames)
            Log.note("Seated \(self.preferences.seating) at \(Int(self.preferences.seat)): \(self.layoutDescription())")
        }
        reseatWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: work)
    }

    /// Names no item has had before, for a whole new seating.
    private static func nextNames(spacers: Int, preferences: Preferences) -> [String] {
        let next = max(preferences.seating, preferences.pusherSeating) + 1
        preferences.seating = next
        preferences.pusherSeating = next
        return Seating.names(spacers: spacers, seating: next, pushers: next)
    }

    // MARK: - Pushers beside the line

    /// True when no icon stands between the line and the pushers.
    ///
    /// A pusher only moves what is on its left, so an icon caught in between is moved by the
    /// line alone, half a screen at most. On a MacBook that still lands it behind the notch.
    /// A monitor has no notch, and the icon comes to rest in the middle of the bar. It gets
    /// in there simply by being dragged to just left of the line.
    private var pushersBesideLine: Bool {
        guard let lineFrame = line.button?.window?.frame, lineFrame.origin.x > 0 else { return true }
        return pushers.allSatisfy { pusher in
            guard let frame = pusher.button?.window?.frame else { return true }
            return abs(lineFrame.minX - frame.maxX) <= 2
        }
    }

    private func findStrays() {
        guard let lineFrame = line.button?.window?.frame else { return }
        strays = Set(pushers.filter { ($0.button?.window?.frame.minX ?? 0) > lineFrame.minX + 2 }
            .map(ObjectIdentifier.init))
    }

    /// When the search last came up empty, so it is not run again on every show.
    private var searchFailedAt = Date.distantPast
    private static let searchRest: TimeInterval = 600

    private var pushersNeedSeating: Bool {
        lineIsLeftOfMark && !pushersBesideLine && Date().timeIntervalSince(searchFailedAt) > Self.searchRest
    }

    /// Makes only the pushers again, right against the line. They are zero wide, so nothing
    /// anyone can see moves, and the mark and the line are never touched.
    private func seatPushersBesideLine() {
        guard !reseating, !isCollapsed, !barSettling, pushersNeedSeating else { return }
        Log.note("An icon is between the line and the pushers: \(layoutDescription())")
        reseating = true
        // Right whenever the line has not been dragged since it was made.
        let slot = Seating.position(of: seatedNames[1]) ?? preferences.seat + Seating.gap
        tryPushers(SlotSearch(firstGuess: slot + 0.01))
    }

    private func tryPushers(_ search: SlotSearch) {
        makePushersAgain(at: search.slot)
        afterPushersLand { [weak self] in
            guard let self else { return }
            if self.pushersBesideLine {
                Log.note("Pushers back beside the line at \(search.slot), try \(search.tries): \(self.layoutDescription())")
                self.finishSeatingPushers()
                return
            }
            let lineX = self.line.button?.window?.frame.minX ?? 0
            let pusherX = self.pushers.first?.button?.window?.frame.maxX ?? 0
            var search = search
            if search.next(after: pusherX > lineX ? .rightOfLine : .beyondIcons) {
                self.tryPushers(search)
                return
            }
            // No slot in between. Left of every icon the pushers at least do no harm.
            Log.note("No slot beside the line after \(search.tries) tries: \(self.layoutDescription())")
            self.searchFailedAt = Date()
            self.makePushersAgain(at: search.high)
            self.afterPushersLand { [weak self] in self?.finishSeatingPushers() }
        }
    }

    private func afterPushersLand(_ then: @escaping () -> Void) {
        let work = DispatchWorkItem(block: then)
        reseatWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    private func finishSeatingPushers() {
        reseating = false
        findStrays()
        Seating.forget(keeping: seatedNames)
    }

    private func makePushersAgain(at slot: Double) {
        for pusher in pushers { NSStatusBar.system.removeStatusItem(pusher) }
        preferences.pusherSeating = max(preferences.seating, preferences.pusherSeating) + 1
        let names = Seating.pusherNames(spacers: items.count - 1, seating: preferences.pusherSeating)
        for (index, name) in names.enumerated() {
            Seating.claimOne(name, at: slot + 0.0001 * Double(index))
        }
        seatedNames = Array(seatedNames.prefix(2)) + names
        strays = []
        items = [mark, line] + StatusBarController.makePushers(named: names)
        readWidthHolders()
        for pusher in pushers { shrink(pusher) }
    }

    // MARK: - Geometry

    /// The most one item may ask for. Past about half the screen macOS stops making room
    /// for it. Measured against the narrowest screen attached, because the bar moves to
    /// whichever screen is active.
    private var widthCeiling: CGFloat {
        let bar = NSScreen.screens.map(\.frame.width).min() ?? 1440
        return max(200, floor(bar / 2) - 32)
    }

    /// The width every bar this Mac can show is fully hidden at: the widest screen, plus
    /// room to clear the ‹‹ arrows macOS draws when items no longer fit. Worked out, never
    /// read back from the bar: a widened item's window keeps reporting its old place.
    private var hideTarget: CGFloat {
        let widest = NSScreen.screens.map(\.frame.width).max() ?? 1440
        return min(widest + 200, widthCeiling * CGFloat(max(1, pushing.count)))
    }

    /// The screens as one key, so a width learned on one setup is not used on another.
    private var barKey: Double {
        Double(NSScreen.screens.map(\.frame.width).max() ?? 0)
            + Double(NSScreen.screens.map(\.frame.width).min() ?? 0) / 10_000
    }

    /// macOS 27 caps one item at about half the screen, so the width is shared across a
    /// few items there. Before 27 one item can take any width, which is how Ice does it.
    private static var sharesWidth: Bool {
        if #available(macOS 27, *) { return true }
        return false
    }

    /// What the line asks for before macOS 27. Ice's number.
    private static let pushLength: CGFloat = 10_000

    /// Enough pushers, the line included, to fill the widest bar this Mac can show at the
    /// narrowest screen's ceiling, plus one to spare.
    private static func pusherCount(for screens: [NSScreen]) -> Int {
        guard sharesWidth else { return 1 }
        let widest = screens.map(\.frame.width).max() ?? 1440
        let narrowest = screens.map(\.frame.width).min() ?? 1440
        let ceiling = max(200, floor(narrowest / 2) - 32)
        return max(4, Int(((widest + 200) / ceiling).rounded(.up)) + 1)
    }

    // MARK: - Look

    /// Gives every item its look and behaviour.
    private func configureItems() {
        if let button = mark.button {
            button.target = self
            button.action = #selector(markClicked)
            _ = button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        if let button = line.button {
            button.target = self
            button.action = #selector(markClicked)
            _ = button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        for pusher in pushers {
            pusher.menu = nil
            pusher.button?.image = nil
            pusher.button?.target = nil
            pusher.button?.action = nil
        }
        makeHints()
        describeItems()
        applyLayout()
    }

    private var markHint: String {
        if let updateAvailable { return "Duck \(updateAvailable) is here. Right-click to install it." }
        return lineIsMisplaced
            ? "Drag the line back to the left of Duck to hide icons again. Right-click for options."
            : "Click to hide or show the icons left of the line. Right-click for options."
    }
    private static let lineHint = "Icons left of this line hide. Hold ⌘ and drag icons across it."

    /// The hints on the mark and the line. Made again whenever the items are.
    private var hints: [Hint] = []

    private func makeHints() {
        hints.forEach { $0.close() }
        hints = []
        if let button = mark.button {
            hints.append(Hint(on: button) { [weak self] in self?.markHint })
        }
        if let button = line.button {
            // While the icons are hidden the line is a wide blank, with nothing to explain. As
            // it narrows again macOS can say the pointer is on it when it is on the mark.
            hints.append(Hint(on: button) { [weak self] in
                guard let self, !self.isCollapsed, !self.pointerIsOnMark else { return nil }
                return Self.lineHint
            })
        }
    }

    private var pointerIsOnMark: Bool {
        guard let markFrame else { return false }
        // This check counts the very top row of the screen, where a pushed-up pointer rests.
        return NSMouseInRect(NSEvent.mouseLocation, markFrame, false)
    }

    /// Says what each item is to VoiceOver. The hint on hover is Duck's own, see `Hint`.
    private func describeItems() {
        mark.button?.setAccessibilityLabel("Duck")
        mark.button?.setAccessibilityHelp(markHint)
        line.button?.setAccessibilityLabel("Duck's line")
        line.button?.setAccessibilityHelp(Self.lineHint)
    }

    /// Sets every item's width and picture from the current state.
    private func applyLayout() {
        setMark(to: isCollapsed ? 0 : 1)
        rampToken += 1
        if isCollapsed {
            line.button?.image = nil
            if Self.sharesWidth {
                // Already pushing, as after a screen change: carry on from there.
                grow(token: rampToken, from: max(startingWidth, pushedTotal))
            } else {
                widen(line, to: Self.pushLength)
            }
        } else {
            for pusher in pushers { shrink(pusher) }
            widen(line, to: NSStatusItem.variableLength)
            line.button?.image = Mark.rule
        }
        snapshotSoon()
    }

    /// Writes down where everything in the bar is a moment after a change, when the bar
    /// has had time to lay itself out. The frames read straight after a change are stale.
    private func snapshotSoon() {
        let token = rampToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, self.rampToken == token else { return }
            Log.note("Bar 1.5s later, \(self.isCollapsed ? "hidden" : "showing"): \(self.layoutDescription())")
            self.seatPushersBesideLine()
        }
    }

    // MARK: - Hiding

    /// Widens the line and the pushers a step at a time up to `hideTarget`.
    ///
    /// Steps, because one big jump makes macOS shuffle the icons sideways instead of
    /// dropping them.
    private func grow(token: Int, from total: CGFloat) {
        guard rampToken == token, isCollapsed else { return }
        let target = hideTarget
        let now = min(max(total, Self.rampStep), target)
        share(now)
        guard now < target else {
            remember(target)
            Log.note("Hidden with \(Int(now))pt (ceiling \(Int(widthCeiling)) × \(pushing.count)): \(layoutDescription())")
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.rampDelay) { [weak self] in
            self?.grow(token: token, from: now + Self.rampStep)
        }
    }

    /// The total width the line and the pushers hold while hiding.
    private var pushedTotal: CGFloat {
        guard isCollapsed else { return 0 }
        return pushing.map { max(0, $0.length) }.reduce(0, +)
    }

    /// Shares one total width across the line and the pushers, the line first, each up to
    /// its ceiling. Anything that sits between the line and a pusher is pushed by the line.
    private func share(_ total: CGFloat) {
        var left = total
        for item in pushing {
            let take = min(left, widthCeiling)
            if take > 1 {
                if abs(item.length - take) > 0.5 { widen(item, to: take) }
            } else if item !== line, item.length > 1 {
                shrink(item)
            }
            left -= max(0, take)
        }
    }

    /// Where the ramp begins. The first hide on a setup walks up from nothing, which is
    /// the icons visibly sliding away. After that it opens two steps short of the width
    /// that worked last time, so the icons go at once and the last steps stay small.
    private var startingWidth: CGFloat {
        guard preferences.hidingBarWidth == barKey, preferences.hidingWidth > 200 else {
            return Self.rampStep
        }
        return max(Self.rampStep, CGFloat(preferences.hidingWidth) - 2 * Self.rampStep)
    }

    private func remember(_ width: CGFloat) {
        guard preferences.hidingBarWidth != barKey || preferences.hidingWidth != Double(width) else { return }
        preferences.hidingWidth = Double(width)
        preferences.hidingBarWidth = barKey
    }

    // MARK: - The mark

    private func markImage(style: MarkStyle? = nil) -> NSImage {
        Mark.image(style: style ?? preferences.markStyle, fraction: markFraction, orange: updateAvailable != nil)
    }

    /// Turns the plus into an ✕, or back: 45 degrees in a fifth of a second. Called on
    /// every layout pass, so a mark already in the right place is only redrawn.
    private func setMark(to target: CGFloat) {
        markAnimation?.invalidate()
        markAnimation = nil
        mark.button?.image = markImage()
        guard abs(target - markFraction) > 0.001 else { return }

        let start = markFraction
        let began = CACurrentMediaTime()
        let duration = 0.2
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            let progress = min(1, (CACurrentMediaTime() - began) / duration)
            // Ease in and out, so it starts and lands softly.
            let eased = progress < 0.5
                ? 2 * progress * progress
                : 1 - pow(-2 * progress + 2, 2) / 2
            self.markFraction = start + (target - start) * CGFloat(eased)
            self.mark.button?.image = self.markImage()
            if progress >= 1 {
                timer.invalidate()
                self.markAnimation = nil
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        markAnimation = timer
    }

    private func observePreferences() {
        preferences.$autoHide
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.scheduleAutoHideIfNeeded() }
            .store(in: &cancellables)

        preferences.$autoHideSeconds
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.scheduleAutoHideIfNeeded() }
            .store(in: &cancellables)

        // A new look for the mark shows up in the bar the moment it is picked.
        preferences.$markStyle
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] style in
                guard let self else { return }
                self.mark.button?.image = self.markImage(style: style)
            }
            .store(in: &cancellables)
    }

    // MARK: - Clicks

    @objc private func markClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            mark.menu = contextMenu
            mark.button?.performClick(nil)
        } else {
            toggle()
        }
    }

    /// Hide if showing, show if hidden.
    func toggle() {
        inUseWait?.cancel()
        inUseWait = nil
        if isCollapsed { expand() } else { collapse() }
    }

    private var shownAt = Date.distantPast

    /// A click that lands while the bar is settling is kept, not dropped.
    private var collapseRetry: DispatchWorkItem?

    func collapse(attempt: Int = 0) {
        collapseRetry?.cancel()
        guard !isCollapsed else { return }
        guard !reseating, !barSettling, Date().timeIntervalSince(seatedAt) > 1.0, lineIsLeftOfMark else {
            describeItems()
            if lineIsMisplaced {
                Log.note("Not hiding: the line is not on the mark's left. \(layoutDescription())")
                return
            }
            guard reseating || attempt < 8 else {
                Log.note("Not hiding: the menu bar did not settle. \(layoutDescription())")
                return
            }
            let work = DispatchWorkItem { [weak self] in guard let self else { return }
                // The search for a slot ends by itself, so waiting on it uses up no tries.
                self.collapse(attempt: self.reseating ? max(1, attempt) : attempt + 1)
            }
            collapseRetry = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
            return
        }
        // An icon dragged in since the bar was last looked at. Put right first, once: if it
        // cannot be, the hide goes ahead all the same. Frames read straight after a show are
        // stale, so a quick second click skips this.
        if attempt == 0, Date().timeIntervalSince(shownAt) > 0.6, pushersNeedSeating {
            seatPushersBesideLine()
            let work = DispatchWorkItem { [weak self] in self?.collapse(attempt: 1) }
            collapseRetry = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
            return
        }
        Log.note("Hiding: \(layoutDescription())")
        isCollapsed = true
        autoHideTimer?.invalidate()
        applyLayout()
        if !preferences.hasHiddenBefore { preferences.hasHiddenBefore = true }
    }

    func expand() {
        collapseRetry?.cancel()
        guard isCollapsed else { return }
        isCollapsed = false
        shownAt = Date()
        applyLayout()
        scheduleAutoHideIfNeeded()
        Log.note("Showing: \(layoutDescription())")
    }

    /// Half a second apart, so about eight seconds for the bar to show up after login.
    private static let launchAttempts = 16

    private func prepareAfterLaunch(attempt: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, !self.isCollapsed else { return }
            if self.reseating || self.barSettling {
                self.prepareAfterLaunch(attempt: attempt)
            } else if self.markFrame != nil {
                self.describeItems()
                if AutoHideSchedule.shouldScheduleAfterLaunch(
                    hasHiddenBefore: self.preferences.hasHiddenBefore,
                    autoHideEnabled: self.preferences.autoHide) {
                    Log.note("Menu bar ready after launch. Auto-hide will run in \(Int(self.preferences.autoHideSeconds)) seconds. \(self.layoutDescription())")
                    self.scheduleAutoHideIfNeeded()
                } else {
                    Log.note("Launch: staying open until a manual hide or enabled auto-hide. \(self.layoutDescription())")
                }
            } else if attempt < Self.launchAttempts {
                // At login the bar can take a few seconds to draw anything. Wait for it.
                self.prepareAfterLaunch(attempt: attempt + 1)
            } else {
                // Nothing on the bar after all that: put the items back from a seat known
                // to draw. The one time Duck makes its items again by itself.
                Log.note("Nothing on the bar after waiting. Seating again from \(Int(Seating.fallback)).")
                self.reseat(at: Seating.fallback)
                self.prepareAfterLaunch(attempt: 0)
            }
        }
    }

    // MARK: - Auto hide

    private func scheduleAutoHideIfNeeded() {
        autoHideTimer?.invalidate()
        autoHideTimer = nil
        guard preferences.autoHide, !isCollapsed else { return }
        let timer = Timer(timeInterval: preferences.autoHideSeconds, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.autoHideTimer = nil
            self.hideAfterMenuBarSettles(attempt: 0)
        }
        RunLoop.main.add(timer, forMode: .common)
        autoHideTimer = timer
    }

    /// Auto-hide waits while someone is using the bar, and while the bar is settling.
    private func hideAfterMenuBarSettles(attempt: Int) {
        guard preferences.autoHide, !isCollapsed else { return }
        if barIsInUse() {
            waitUntilBarIsFree(freeSince: nil)
            return
        }
        guard !reseating, !barSettling, lineIsLeftOfMark else {
            guard !lineIsMisplaced, AutoHideSchedule.shouldRetry(after: attempt) else {
                Log.note("Auto-hide skipped. \(layoutDescription())")
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + AutoHideSchedule.retryDelay) { [weak self] in
                self?.hideAfterMenuBarSettles(attempt: attempt + 1)
            }
            return
        }
        collapse()
    }

    /// The poll that holds auto-hide while a menu or panel is open. Any click on the mark
    /// cancels it, so the person's own choice always wins.
    private var inUseWait: DispatchWorkItem?

    /// Holds auto-hide while someone has a menu or a panel open from the bar, and hides
    /// `BarInUse.graceAfterClose` seconds after the last one closes.
    private func waitUntilBarIsFree(freeSince: Date?) {
        inUseWait?.cancel()
        guard preferences.autoHide, !isCollapsed else { return }
        var since = freeSince
        if barIsInUse() {
            if since != nil || inUseWait == nil { Log.note("Auto-hide held: a menu or panel is open from the bar.") }
            since = nil
        } else if since == nil {
            since = Date()
        }
        if let since, Date().timeIntervalSince(since) >= BarInUse.graceAfterClose {
            inUseWait = nil
            Log.note("Menu or panel closed. Hiding.")
            hideAfterMenuBarSettles(attempt: 0)
            return
        }
        let work = DispatchWorkItem { [weak self] in self?.waitUntilBarIsFree(freeSince: since) }
        inUseWait = work
        DispatchQueue.main.asyncAfter(deadline: .now() + BarInUse.pollInterval, execute: work)
    }

    /// Reads the window list for an open menu, or a panel hanging from the bar, that
    /// belongs to any app but Duck.
    private func barIsInUse() -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return false }
        let windows: [BarInUse.Window] = list.compactMap { info in
            guard let layer = info[kCGWindowLayer as String] as? Int,
                  let pid = info[kCGWindowOwnerPID as String] as? Int32,
                  let raw = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: raw)
            else { return nil }
            let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? ""
            return BarInUse.Window(
                layer: layer, ownerPID: pid,
                owner: info[kCGWindowOwnerName as String] as? String ?? "",
                bounds: bounds, alpha: info[kCGWindowAlpha as String] as? Double ?? 1,
                fromSystemBar: BarInUse.systemBarApps.contains(bundle))
        }
        // Window-list y runs down from the top of the first screen.
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let bottoms = NSScreen.screens.map { screen -> CGFloat in
            let bar = max(screen.frame.maxY - screen.visibleFrame.maxY, NSStatusBar.system.thickness)
            return top - screen.frame.maxY + bar
        }
        return BarInUse.isInUse(windows, ownPID: ProcessInfo.processInfo.processIdentifier, barBottoms: bottoms)
    }

    // MARK: - Screens and sleep

    @objc private func screenParametersChanged() {
        Log.note("Screens changed to \(NSScreen.screens.map { Int($0.frame.width) }): one item may now take \(Int(widthCeiling))pt")
        waitForBarToSettle()
    }

    /// A hide that is in place survives a wake on the same screens, so only a showing bar
    /// needs looking after. A wake that changes the screens also sends a screen change.
    @objc private func macWoke() {
        guard !isCollapsed else { return }
        Log.note("Mac woke. Waiting for the bar to settle.")
        waitForBarToSettle()
    }

    /// A monitor plugged in or out, or a wake from sleep, sends a burst of changes over a
    /// second or two. Hidden icons stay hidden the whole way through: the hide is kept
    /// inside the new ceiling at once, so macOS never ignores an item, and topped up for
    /// the new screens once the bar is quiet.
    private func waitForBarToSettle() {
        barSettling = true
        collapseRetry?.cancel()
        if isCollapsed {
            rampToken += 1
            share(pushedTotal)
        } else {
            autoHideTimer?.invalidate()
        }

        settleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.barSettling = false
            Log.note("Bar settled on \(NSScreen.screens.map { Int($0.frame.width) }), \(self.isCollapsed ? "hidden" : "showing"): \(self.layoutDescription())")
            if self.isCollapsed {
                self.rampToken += 1
                self.grow(token: self.rampToken, from: self.pushedTotal)
            } else {
                for pusher in self.pushers { self.shrink(pusher) }
                self.describeItems()
                self.seatPushersBesideLine()
                self.scheduleAutoHideIfNeeded()
            }
        }
        settleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleDelay, execute: work)
    }

    // MARK: - Diagnostics

    /// Every item in one line: role, length, where its window is. What a bug report needs.
    private func layoutDescription() -> String {
        items.enumerated().map { index, item in
            let role = index == 0 ? "mark" : index == 1 ? "line" : "pusher"
            let frame = item.button?.window?.frame ?? .zero
            let holder = widthHolders[ObjectIdentifier(item)]
            let held = holder.map { $0.isActive ? "held\(Int($0.constant))" : "free" } ?? "noholder"
            return "\(role) len=\(Int(item.length)) x=\(Int(frame.origin.x)) w=\(Int(frame.width)) \(held)"
        }
        .joined(separator: " | ")
    }

    /// Every window sitting at menu bar height, by owner, left to right. Bounds only, so no
    /// permission is needed.
    private func barSnapshot() -> String {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return "(no window list)"
        }
        let entries: [(x: CGFloat, text: String)] = list.compactMap { info in
            guard let layer = info[kCGWindowLayer as String] as? Int,
                  let bounds = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = bounds["X"], let width = bounds["Width"],
                  let y = bounds["Y"], let height = bounds["Height"], y < 40, height < 60,
                  let owner = info[kCGWindowOwnerName as String] as? String
            else { return nil }
            return (x, "\(owner)(\(layer)):\(Int(x))+\(Int(width))")
        }
        return entries.sorted { $0.x < $1.x }.map(\.text).joined(separator: " ")
    }

    /// A report a person can paste into a message: the Mac, the screens, every item, the log.
    func diagnosticsReport() -> String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let screens = NSScreen.screens.map { "\(Int($0.frame.origin.x)),\(Int($0.frame.origin.y)) \(Int($0.frame.width))×\(Int($0.frame.height))\($0 == NSScreen.main ? " main" : "")" }
        return """
        Duck \(version) on macOS \(ProcessInfo.processInfo.operatingSystemVersionString)
        Screens: \(screens.joined(separator: "; "))
        State: \(isCollapsed ? "hidden" : "showing"), ceiling \(Int(widthCeiling))pt, remembered \(Int(preferences.hidingWidth))pt
        Line: \(lineIsMisplaced ? "not on the mark's left" : "fine")
        Items: \(layoutDescription())
        Bar: \(barSnapshot())

        Log:
        \(Log.tail())
        """
    }

    @objc private func menuCopyDiagnostics() {
        let report = diagnosticsReport()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
        Log.note("Diagnostics copied")
    }

    // MARK: - Context menu

    private func makeContextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self

        // Only there when the line has been dragged to the mark's right. Nothing to click:
        // it says what happened and what to do about it.
        let misplaced = NSMenuItem(title: "Drag the line left of Duck to hide icons", action: nil, keyEquivalent: "")
        misplaced.tag = MenuTag.misplaced.rawValue
        misplaced.isEnabled = false
        misplaced.isHidden = true
        menu.addItem(misplaced)

        let misplacedRule = NSMenuItem.separator()
        misplacedRule.tag = MenuTag.misplacedRule.rawValue
        misplacedRule.isHidden = true
        menu.addItem(misplacedRule)

        let showHide = NSMenuItem(title: "Hide icons", action: #selector(menuToggle), keyEquivalent: "")
        showHide.target = self
        showHide.tag = MenuTag.showHide.rawValue
        menu.addItem(showHide)

        let autoHide = NSMenuItem(title: "Hide again automatically", action: #selector(menuToggleAutoHide), keyEquivalent: "")
        autoHide.target = self
        autoHide.tag = MenuTag.autoHide.rawValue
        menu.addItem(autoHide)

        // Only there while a new app's badge is showing.
        let badge = NSMenuItem(title: "", action: #selector(menuHideBadge), keyEquivalent: "")
        badge.target = self
        badge.tag = MenuTag.badge.rawValue
        badge.isHidden = true
        menu.addItem(badge)

        menu.addItem(.separator())

        let prefs = NSMenuItem(title: "Preferences…", action: #selector(menuOpenPreferences), keyEquivalent: ",")
        prefs.target = self
        menu.addItem(prefs)

        // Behind the Option key: hold ⌥ while the menu is open and Preferences becomes
        // Copy Diagnostics. Still one paste away for a bug report, never in the way.
        let report = NSMenuItem(title: "Copy Diagnostics", action: #selector(menuCopyDiagnostics), keyEquivalent: ",")
        report.keyEquivalentModifierMask = [.command, .option]
        report.isAlternate = true
        report.target = self
        menu.addItem(report)

        let update = NSMenuItem(title: "Check for Updates…", action: #selector(menuCheckForUpdates), keyEquivalent: "")
        update.target = self
        update.tag = MenuTag.update.rawValue
        menu.addItem(update)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Duck", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let misplaced = !isCollapsed && lineIsMisplaced
        menu.item(withTag: MenuTag.misplaced.rawValue)?.isHidden = !misplaced
        menu.item(withTag: MenuTag.misplacedRule.rawValue)?.isHidden = !misplaced
        menu.item(withTag: MenuTag.showHide.rawValue)?.title = isCollapsed ? "Show hidden icons" : "Hide icons"
        menu.item(withTag: MenuTag.autoHide.rawValue)?.state = preferences.autoHide ? .on : .off
        let badge = menu.item(withTag: MenuTag.badge.rawValue)
        badge?.isHidden = newBadgeApp == nil
        badge?.title = "Hide the badge for \(newBadgeApp?.name ?? "")"
        menu.item(withTag: MenuTag.update.rawValue)?.title = updateAvailable.map { "Install Duck \($0)" } ?? "Check for Updates…"
    }

    func menuDidClose(_ menu: NSMenu) {
        // The mark only borrows the menu for a right-click. Left-clicks must reach the action.
        DispatchQueue.main.async { [weak self] in
            self?.mark.menu = nil
        }
    }

    @objc private func menuToggle() { toggle() }
    @objc private func menuToggleAutoHide() { preferences.autoHide.toggle() }
    @objc private func menuHideBadge() {
        if let newBadgeApp { hideBadge?(newBadgeApp.id) }
    }
    @objc private func menuOpenPreferences() { openPreferences?() }
    @objc private func menuCheckForUpdates() { checkForUpdates() }
}
