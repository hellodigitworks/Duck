import AppKit
import Combine
import Foundation
import os

/// Whose badge is hidden.
public enum BadgeAudience: String, CaseIterable, Sendable {
    case known, every

    public var name: String {
        switch self {
        case .known: return "For apps I know"
        case .every: return "For every app"
        }
    }
}

/// An app that is controlling the Mac.
public struct BadgeApp: Equatable, Sendable {
    public let id: String
    public let name: String
}

/// The switch that hides the badge macOS 27.3 shows while an app controls the Mac, and the
/// small icon macOS shows in its place.
///
/// Off until the person asks for it, and nothing here runs while it is off. By default it covers
/// only the apps already in use when it was switched on. The badge is a warning, so an app
/// Duck has never seen still shows it, until the person hides that one from Duck's menu.
@MainActor
public final class Badge: ObservableObject {
    public static let shared = Badge()

    /// Older versions of macOS have no badge.
    public static var isSupported: Bool {
        guard #available(macOS 27.3, *) else { return false }
        return ProtectionOverrideManager.isPrivateAPIAvailable
    }

    private enum Key {
        static let isOn = "hideBadge"
        static let audience = "hideBadgeFor"
        static let known = "hideBadgeKnownApps"
    }

    @Published public private(set) var isOn: Bool
    @Published public private(set) var audience: BadgeAudience
    /// What went wrong, in words for the window.
    @Published public private(set) var message: String?
    /// Apps whose badge still shows because Duck does not know them.
    @Published public private(set) var newApps: [BadgeApp] = []

    private static let log = Logger(subsystem: "com.hdw.duck", category: "badge")
    private let defaults = UserDefaults.standard
    private var hider: ControlCenterMenuBarHider { .shared }

    private var known: Set<String> {
        get { Set(defaults.stringArray(forKey: Key.known) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: Key.known) }
    }

    private init() {
        isOn = UserDefaults.standard.bool(forKey: Key.isOn)
        audience = BadgeAudience(rawValue: UserDefaults.standard.string(forKey: Key.audience) ?? "") ?? .known
    }

    /// Picks up where the last run left off.
    public func launch() {
        guard isOn, Self.isSupported else { return }
        FileAccess.restoreBookmarks()
        guard missingAccess.isEmpty else {
            message = Self.lostAccess
            return
        }
        apply()
    }

    /// Quitting leaves the badge hidden, and only makes sure no change is half written.
    public func stop() {
        guard isOn else { return }
        hider.stopForTermination()
    }

    public func setOn(_ wanted: Bool) {
        guard wanted != isOn, Self.isSupported else { return }
        message = nil
        wanted ? switchOn() : switchOff()
    }

    public func setAudience(_ wanted: BadgeAudience) {
        guard wanted != audience else { return }
        audience = wanted
        defaults.set(wanted.rawValue, forKey: Key.audience)
        if isOn { apply() }
    }

    /// Hides the badge for one more app.
    public func trust(_ id: String) {
        known.insert(id)
        if isOn { apply() }
    }

    // MARK: - Switching

    private static let needsAccess = "Duck needs both settings files to hide it."
    private static let lostAccess = "Duck lost access to macOS’s settings. Switch this off and on again."
    private static let notYet = "Duck can’t hide it on this version of macOS yet."
    private static let notRestored = "Duck couldn’t put macOS’s own settings back. Switch this on and off again."

    private var missingAccess: [FileAccess.Location] {
        FileAccess.forgetCachedAnswer()
        var missing: [FileAccess.Location] = []
        // Reading alone is not enough: the menu bar list is only Duck's to change once it was picked.
        if !FileAccess.wasPicked(.controlCenter) || !FileAccess.controlCenterReadable() { missing.append(.controlCenter) }
        if !FileAccess.preferencesWritable() { missing.append(.universalAccess) }
        if !missing.isEmpty {
            Self.log.notice("No access yet: \(missing.map(\.rawValue).joined(separator: ", "), privacy: .public)")
        }
        return missing
    }

    private func switchOn() {
        FileAccess.restoreBookmarks()
        let missing = missingAccess
        if !missing.isEmpty {
            guard FileAccess.request(missing), missingAccess.isEmpty else {
                message = Self.needsAccess
                return
            }
        }
        isOn = true
        defaults.set(true, forKey: Key.isOn)
        ProtectionOverrideManager.loadDetectedClients { [weak self] clients in
            guard let self, self.isOn else { return }
            self.known.formUnion(clients.map(\.id))
            self.apply()
        }
    }

    private func switchOff() {
        isOn = false
        defaults.set(false, forKey: Key.isOn)
        newApps = []
        ProtectionOverrideManager.setModeInBackground(.shown) { _ in }
        hider.disableAndRestore { [weak self] ok in
            if !ok, self?.isOn == false { self?.message = Self.notRestored }
        }
    }

    private func apply() {
        switch audience {
        case .every:
            ProtectionOverrideManager.setModeInBackground(.allApps) { [weak self] in self?.show($0) }
        case .known:
            ProtectionOverrideManager.setModeInBackground(.selectedApps) { _ in }
            ProtectionOverrideManager.applyTrustInBackground(known) { [weak self] in self?.show($0) }
        }
        hider.hidesIcon = true
        // Also called on a timer, with false. Only real activity can bring a new app.
        hider.onClientActivity = { [weak self] isReal in
            if isReal { self?.refresh() }
        }
        hider.start()
        hider.expectIcon()
        hider.ensureHidden()
    }

    private func refresh() {
        guard isOn else { return }
        ProtectionOverrideManager.loadDetectedClients { [weak self] in self?.show($0) }
    }

    private func show(_ clients: [DetectedClient]) {
        guard isOn else { return }
        // A known app's own helper is not a new app, even when macOS lists it later.
        let helpers = clients.map(\.id).filter { !known.contains($0) && Self.isHelper($0, of: known) }
        if audience == .known, !helpers.isEmpty {
            known.formUnion(helpers)
            apply()
            return
        }
        newApps = audience == .every ? [] : Self.newApps(in: clients, known: known, own: Bundle.main.bundleIdentifier)
        if let error = hider.statusError { Self.log.error("\(String(localized: error), privacy: .public)") }
        if hider.isUnsupported {
            message = Self.notYet
        } else {
            message = hider.statusError == nil ? nil : Self.lostAccess
        }
    }

    /// True for "com.maker.app.helper" when "com.maker.app" is known.
    nonisolated static func isHelper(_ id: String, of known: Set<String>) -> Bool {
        known.contains { $0.split(separator: ".").count >= 3 && id.hasPrefix($0 + ".") }
    }

    nonisolated static func newApps(in clients: [DetectedClient], known: Set<String>, own: String?) -> [BadgeApp] {
        clients
            .filter { !$0.isLiveActivityHidden && !known.contains($0.id) && $0.id != own }
            .map { BadgeApp(id: $0.id, name: $0.displayName) }
    }
}
