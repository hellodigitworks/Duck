import AppKit
import DuckCore
import Sparkle

/// Sparkle behind one small door, so nothing else in Duck has to know it is there. It owns
/// the signed download, the install and the relaunch, and has to stay alive for as long as
/// Duck runs: an updater that goes out of scope stops mid-download.
///
/// Updates arrive on their own. Duck looks every few hours, downloads quietly, then swaps
/// itself for the new version once the Mac has been left alone for a couple of minutes.
/// Duck is never quit in normal use, so waiting for that, as Sparkle does by default,
/// would leave people on an old version for days.
final class Updates: NSObject, ObservableObject, SPUUpdaterDelegate {
    static let shared = Updates()

    /// How long the keyboard and mouse must be still before Duck restarts itself.
    private static let stillness: TimeInterval = 120

    private var controller: SPUStandardUpdaterController!

    /// Installs a finished download and starts Duck again. Set while one is waiting.
    private var install: (() -> Void)?
    private var waiting: Timer?

    /// The version that is downloaded and waiting to go in, or nil.
    @Published private(set) var ready: String?

    /// The switch in the window. Sparkle keeps the real answer, so this mirrors it rather
    /// than saving a second copy that could drift out of step.
    @Published private(set) var automatic = true

    private override init() {
        super.init()
        controller = SPUStandardUpdaterController(startingUpdater: true,
                                                  updaterDelegate: self,
                                                  userDriverDelegate: nil)
        // One switch covers looking and installing, so the two can never disagree.
        if !controller.updater.automaticallyDownloadsUpdates {
            controller.updater.automaticallyDownloadsUpdates = true
        }
        automatic = controller.updater.automaticallyChecksForUpdates
    }

    /// Reads the answer back out of Sparkle rather than trusting the request, so the switch
    /// shows what is true even if Sparkle declines.
    func setAutomatic(_ wanted: Bool) {
        controller.updater.automaticallyChecksForUpdates = wanted
        automatic = controller.updater.automaticallyChecksForUpdates
    }

    /// Looks now and says so either way, unlike the quiet look, which never speaks. Duck has
    /// no Dock icon, so Sparkle's window would open behind whatever is in front: coming
    /// forward first puts it where the click was. If an update is already here and waiting,
    /// asking is reason enough to install it now.
    func checkNow() {
        if let install {
            install()
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
    }

    // MARK: - Installing quietly

    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        Log.note("Update \(item.displayVersionString) is ready, waiting for a quiet moment")
        install = immediateInstallHandler
        ready = item.displayVersionString
        waiting?.invalidate()
        waiting = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.installIfQuiet()
        }
        return true
    }

    private func installIfQuiet() {
        guard automatic, let install else { return }
        let windowOpen = NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) }
        let anyInput = CGEventType(rawValue: ~0)!
        let still = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        guard !windowOpen, still >= Updates.stillness else { return }
        Preferences.shared.updatedQuietly = true
        install()
    }
}
