// Checks for the settings and update logic. Run: zsh scripts/test.sh
import Foundation
import CoreGraphics
@testable import DuckBadge
import DuckCore

var passed = 0
var failed = 0

func check(_ condition: Bool, _ message: String, line: Int = #line) {
    if condition {
        passed += 1
    } else {
        failed += 1
        print("✗ \(message) (line \(line))")
    }
}

func freshDefaults() -> (UserDefaults, String) {
    let name = "com.hdw.duck.checks.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return (defaults, name)
}

// MARK: Slot search

do {
    // The line really stands at 180, the nearest icon at 181, whatever Duck asked for.
    var search = SlotSearch(firstGuess: 50.11)
    var found = false
    while true {
        if search.slot > 180, search.slot < 181 { found = true; break }
        guard search.next(after: search.slot <= 180 ? .rightOfLine : .beyondIcons) else { break }
    }
    check(found, "finds the slot between the line and the nearest icon")

    var none = SlotSearch(firstGuess: 50.11)
    while none.next(after: none.slot <= 180 ? .rightOfLine : .beyondIcons) {}
    check(none.tries <= SlotSearch.maxTries && none.high > 180, "gives up when there is no slot, left of the line")
}

// MARK: Settings

do {
    let (defaults, name) = freshDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let prefs = Preferences(defaults: defaults)
    check(prefs.autoHide == true, "auto hide on by default")
    check(prefs.autoHideSeconds == 10, "auto hide after 10 seconds by default")
    check(prefs.hasHiddenBefore == false, "fresh install has not hidden yet")
    check(prefs.hidingWidth == 0, "no learned width yet")
}

do {
    let (defaults, name) = freshDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let prefs = Preferences(defaults: defaults)
    prefs.autoHide = false
    prefs.autoHideSeconds = 30
    prefs.hasHiddenBefore = true
    prefs.hidingWidth = 2100
    prefs.hidingBarWidth = 2560

    let again = Preferences(defaults: UserDefaults(suiteName: name)!)
    check(again.autoHide == false, "auto hide change comes back")
    check(again.autoHideSeconds == 30, "delay change comes back")
    check(again.hasHiddenBefore == true, "hidden-before flag comes back")
    check(again.hidingWidth == 2100, "learned hiding width comes back")
    check(again.hidingBarWidth == 2560, "the screen it was learned on comes back")
}

do {
    let (defaults, name) = freshDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    defaults.set(7.0, forKey: Preferences.Key.autoHideSeconds)
    check(Preferences(defaults: defaults).autoHideSeconds == 10, "unknown delay falls back to 10 seconds")
}

// MARK: Auto-hide timing

check(AutoHideSchedule.shouldScheduleAfterLaunch(hasHiddenBefore: true, autoHideEnabled: true),
      "a used copy honours enabled auto-hide after launch")
check(!AutoHideSchedule.shouldScheduleAfterLaunch(hasHiddenBefore: true, autoHideEnabled: false),
      "auto-hide off keeps controls visible after launch")
check(!AutoHideSchedule.shouldScheduleAfterLaunch(hasHiddenBefore: false, autoHideEnabled: true),
      "a fresh copy stays open after launch")
check(AutoHideSchedule.shouldRetry(after: AutoHideSchedule.maximumRetries - 1),
      "auto-hide retries while inside its 30 second settling window")
check(!AutoHideSchedule.shouldRetry(after: AutoHideSchedule.maximumRetries),
      "auto-hide stops retrying after its settling window")

// MARK: The mark

do {
    let (defaults, name) = freshDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let prefs = Preferences(defaults: defaults)
    check(prefs.markStyle == .plus, "the mark is a plus by default")
    check(MarkStyle.allCases.count == 5, "five looks to pick from")
    prefs.markStyle = .chevron
    check(Preferences(defaults: UserDefaults(suiteName: name)!).markStyle == .chevron, "a chosen look comes back")
    defaults.set("banana", forKey: Preferences.Key.markStyle)
    check(Preferences(defaults: defaults).markStyle == .plus, "an unknown look falls back to the plus")
}

// MARK: Release notes
//
// The What's new panel reads the CHANGELOG.md that make-app.sh copies into the
// bundle. This feeds it the real file from the repo, so a heading that stops
// parsing is caught here rather than by an empty panel.

do {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let text = (try? String(contentsOf: root.appendingPathComponent("CHANGELOG.md"), encoding: .utf8)) ?? ""
    check(!text.isEmpty, "CHANGELOG.md is where the checks expect it")

    // However many releases the file holds, up to three. One at launch, more later.
    let headings = text.components(separatedBy: .newlines)
        .filter { $0.hasPrefix("## [") && !$0.lowercased().contains("unreleased") }
        .count
    let expected = min(3, headings)
    let releases = ReleaseNotes.parse(markdown: text, limit: 3)
    check(releases.count == expected, "\(expected) releases are read, got \(releases.count)")

    let version = (try? String(contentsOf: root.appendingPathComponent("VERSION"), encoding: .utf8))?
        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    check(releases.first?.version == version,
          "the newest release matches VERSION (\(releases.first?.version ?? "none") vs \(version))")
    check(releases.first?.date.isEmpty == false, "the newest release carries a date")
    check(releases.first?.sections.isEmpty == false, "the newest release carries at least one section")
    check(releases.allSatisfy { $0.sections.allSatisfy { !$0.items.isEmpty } },
          "no section is listed with nothing under it")
    // "## [Unreleased]" is a heading with no version and must never show as a release.
    check(!releases.contains { $0.version.lowercased().contains("unreleased") },
          "an Unreleased heading is not read as a release")
}

// MARK: When the notes show themselves
//
// Once per version, on an install that has been used. A fresh install is left alone.

do {
    func show(_ current: String, _ lastSeen: String, _ used: Bool) -> Bool {
        Preferences.shouldShowNotes(current: current, lastSeen: lastSeen, hasUsedDuckBefore: used)
    }

    check(show("1.5.0", "", false) == false, "a fresh install is not shown what changed")
    check(show("1.5.0", "", true), "an install that has been used is shown the first new version")
    check(show("1.5.0", "1.5.0", true) == false, "the same version is shown once, not every launch")
    check(show("1.5.1", "1.5.0", true), "the next version is shown again")
    check(show("1.4.2", "1.5.0", true), "a version that moved at all counts, even backwards")
    check(show("", "1.5.0", true) == false, "a build with no version number shows nothing")
}

// MARK: The app control badge

do {
    typealias Manager = ProtectionOverrideManager
    check(Manager.updatedHiddenClients(["a", "b"], ids: ["b", "c"], hidden: true) == ["a", "b", "c"], "hiding adds an app once and keeps the rest")
    check(Manager.updatedHiddenClients(["a", "b"], ids: ["b"], hidden: false) == ["a"], "showing takes out only that app")
    check(Manager.hiddenClients(in: nil) == nil, "a list that cannot be read is never taken for an empty one")

    let apps = [
        DetectedClient(id: "known", displayName: "Known", isLiveActivityHidden: true),
        DetectedClient(id: "duck", displayName: "Duck", isLiveActivityHidden: false),
        DetectedClient(id: "new", displayName: "New", isLiveActivityHidden: false),
    ]
    check(Badge.newApps(in: apps, known: ["known"], own: "duck") == [BadgeApp(id: "new", name: "New")], "only an app Duck does not know counts as new")
    let scene = "MenuBarAgent[657:1] Registered new scene: com.apple.accessibility.AXVisualSupportAgent com.apple.appkit.status-items:FD6BA73D-0000-0000-0000-000000000000"
    let signals = WakeSignals()
    check(!signals.isStillUndrawn(caughtAt: .distantPast), "with no icon caught there is nothing to leave alone")
    signals.markStreamReady()
    let caught = Date()
    _ = signals.observe(" " + scene + "-Variant[Presentation]")
    check(signals.isStillUndrawn(caughtAt: caught), "an icon caught in time is left alone, so it never slides in")
    _ = signals.observe(" " + scene + "-ActiveSnapshot-116-1")
    check(!signals.isStillUndrawn(caughtAt: caught), "an icon macOS did draw is still removed")
    signals.markStreamStopped()
    signals.markStreamReady()
    check(!signals.isStillUndrawn(caughtAt: caught), "a break in the log means Duck checks again")
    check(Badge.isHelper("com.maker.app.helper", of: ["com.maker.app"]), "a known app's helper is known too")
    check(!Badge.isHelper("com.maker.apple", of: ["com.maker.app"]), "another app with a longer name is not a helper")
    check(!Badge.isHelper("com.maker.other", of: ["com.maker"]), "a maker's name alone covers no apps")
    check(LiveActivityLogWatcher.classify(line: "x MenuBarAgent[1:2] nothing to see") == nil, "other log lines mean nothing")
}

// MARK: Menu bar in use

do {
    let bar: [CGFloat] = [38]
    func win(_ layer: Int, _ y: CGFloat, pid: Int32 = 500, owner: String = "Some App", w: CGFloat = 220, h: CGFloat = 160) -> BarInUse.Window {
        BarInUse.Window(layer: layer, ownerPID: pid, owner: owner, bounds: CGRect(x: 900, y: y, width: w, height: h), alpha: 1)
    }
    check(!BarInUse.isInUse([], ownPID: 1, barBottoms: bar), "nothing open is not in use")
    check(BarInUse.isInUse([win(101, 38)], ownPID: 1, barBottoms: bar), "an open menu holds auto-hide")
    check(BarInUse.isInUse([win(25, 40)], ownPID: 1, barBottoms: bar), "a panel hanging from the bar holds auto-hide")
    check(BarInUse.isInUse([win(25, 82)], ownPID: 1, barBottoms: bar), "a popover with its arrow gap holds auto-hide")
    check(!BarInUse.isInUse([win(25, 600)], ownPID: 1, barBottoms: bar), "a floating window away from the bar does not")
    check(!BarInUse.isInUse([win(25, 0, h: 38)], ownPID: 1, barBottoms: bar), "an overlay sitting on the bar itself does not")
    check(!BarInUse.isInUse([win(101, 38, pid: 1)], ownPID: 1, barBottoms: bar), "Duck's own menu does not")
    check(!BarInUse.isInUse([win(24, 0, owner: "Window Server", w: 1710, h: 38)], ownPID: 1, barBottoms: bar), "the menu bar itself does not")
    check(!BarInUse.isInUse([win(1000, 0, w: 1, h: 1)], ownPID: 1, barBottoms: bar), "a one-point helper window does not")
    check(!BarInUse.isInUse([win(1000, 795, w: 120, h: 72)], ownPID: 1, barBottoms: bar), "an overlay at the bottom of the screen does not")
    var system = win(23, 0, owner: "Notification Centre", w: 1710, h: 1112)
    system.fromSystemBar = true
    check(BarInUse.isInUse([system], ownPID: 1, barBottoms: bar), "the battery or Wi-Fi menu holds auto-hide")
    check(!BarInUse.isInUse([win(23, 0, owner: "Some App", w: 1710, h: 1112)], ownPID: 1, barBottoms: bar), "another app's full-screen layer does not")
}

if failed == 0 {
    print("All \(passed) checks passed")
    exit(0)
} else {
    print("\(failed) of \(passed + failed) checks failed")
    exit(1)
}
