import AppKit
import Combine
import Sparkle

/// Updates through Sparkle: it reads the appcast of the latest GitHub release, shows what is new and
/// installs the update once its signature checks out.
///
/// Only a release build carries the public signing key, so a development build never checks. The daily
/// check is on by default (`SUEnableAutomaticChecks` in Info.plist, D-39) and is the checkbox in About; a
/// choice saved earlier wins over that default. A menu bar
/// app has no window you come back to, so an update found later in the background is offered in the menu
/// instead of an alert over whatever you are doing. Right after launch Sparkle shows it itself.
@MainActor
final class Updater: NSObject, ObservableObject {
    /// A newer version found in the background, offered in the menu until you look at it.
    @Published private(set) var availableVersion: String?
    @Published private(set) var canCheck = false
    /// What the last check since the start said; nil before one, since nothing else is certain then.
    enum Outcome { case upToDate, failed }
    @Published private(set) var outcome: Outcome?
    /// A newer version a check found, until a later check finds none. Also after "Remind me later": it is still there.
    @Published private(set) var foundVersion: String?
    /// What Settings → About offers to install.
    var newVersion: String? { foundVersion ?? availableVersion }
    /// Whether this build can update itself at all.
    let isAvailable: Bool
    /// The same for the settings search, which has no updater (#215).
    nonisolated(unsafe) private(set) static var showsSettings = isConfigured

    private var controller: SPUStandardUpdaterController?
    private var previewChecksAutomatically = true
    private let isPreview: Bool

    /// Release builds carry a feed and the public key their updates are signed with.
    nonisolated static var isConfigured: Bool {
        let info = Bundle.main.infoDictionary ?? [:]
        let feed = info["SUFeedURL"] as? String ?? ""
        let key = info["SUPublicEDKey"] as? String ?? ""
        return !feed.isEmpty && !key.isEmpty
    }

    /// `preview` shows the update settings without Sparkle, for screenshots and demos.
    init(preview: Bool = false) {
        isPreview = preview
        isAvailable = preview || Self.isConfigured
        canCheck = preview
        if preview { outcome = .upToDate }
        super.init()
        if isAvailable { Self.showsSettings = true }
        guard isAvailable, !preview else { return }
        #if MURMELI_TEST_HOOKS
        // The update check's build logs what Sparkle does (#97, D-43).
        let updaterDelegate: SPUUpdaterDelegate? = TestSession.isUpdateSession ? UpdateTestLog.shared : self
        #else
        let updaterDelegate: SPUUpdaterDelegate? = self
        #endif
        let controller = SPUStandardUpdaterController(
            startingUpdater: true, updaterDelegate: updaterDelegate, userDriverDelegate: self)
        controller.updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        self.controller = controller
    }

    /// Whether Sparkle checks once a day by itself. Set only when you change it, as Sparkle asks.
    var checksAutomatically: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? previewChecksAutomatically }
        set {
            objectWillChange.send()
            if let controller {
                controller.updater.automaticallyChecksForUpdates = newValue
            } else {
                previewChecksAutomatically = newValue
            }
        }
    }

    /// When Murmeli last asked, also before this start.
    var lastCheck: Date? {
        isPreview ? Calendar.current.date(bySettingHour: 8, minute: 12, second: 0, of: Date()) : controller?.updater.lastUpdateCheckDate
    }

    /// Looks for an update now, or shows the one already found.
    func checkForUpdates() {
        guard let controller else { return }
        // A menu bar app is not active, and Sparkle's window would open behind the app you are in.
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
    }
}

/// What a check said, for Settings → About (#215, D-111). Sparkle's own windows stay as they are.
extension Updater: SPUUpdaterDelegate {
    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        foundVersion = item.displayVersionString
        outcome = nil
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
        foundVersion = nil
        // A newer version that needs a newer macOS is "not found" too, so only Sparkle's "on the latest" counts.
        let reason = (error as NSError).userInfo[SPUNoUpdateFoundReasonKey] as? NSNumber
        outcome = reason?.int32Value == SPUNoUpdateFoundReason.onLatestVersion.rawValue ? .upToDate : nil
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        // No connection, or an answer that isn't the list of versions.
        if let error = error as NSError?, error.domain == SUSparkleErrorDomain,
           [Int(SUError.appcastParseError.rawValue), Int(SUError.appcastError.rawValue), Int(SUError.downloadError.rawValue),
            Int(SUError.resumeAppcastError.rawValue)].contains(error.code) {
            outcome = .failed
        }
        // The row shows the date of this check.
        objectWillChange.send()
    }
}

extension Updater: @preconcurrency SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        immediateFocus
    }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        guard !handleShowingUpdate else { return }
        availableVersion = update.displayVersionString
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        availableVersion = nil
    }

    func standardUserDriverWillFinishUpdateSession() {
        availableVersion = nil
    }
}
