import AppKit
import Combine
import Foundation
import MurmeliKit

/// Syncs the settings worth syncing between Macs through the dictionary's chosen folder (#121, D-80). Each Mac writes
/// only its own file (`Murmeli Settings <random ID>.json`) and reads the others', so a sync tool never has to pick
/// between two versions of one file. A setting changed on two Macs keeps the newer change; rules merge entry by entry,
/// and a removed rule stays removed. Values this version can't use stay in the files for the Macs that can.
/// Nothing but setting values and the random ID is written; the log says counts and states only.
@MainActor
final class SettingsSyncer: ObservableObject {
    /// The folder can't be reached or a file not downloaded yet: changes wait on this Mac (AC11).
    @Published private(set) var isWaiting = false

    private let settings: AppSettings
    private let dictionaryStore: DictionaryStore
    private let defaults: UserDefaults
    private var mine: SyncFile
    private var lastWritten: Data?
    private var syncedFolder: URL?
    private var cancellables: Set<AnyCancellable> = []
    private var timer: Timer?
    private var reading = false
    private var readAgain = false
    /// This Mac's settings as last seen, so only what changed here is stamped: a value from another Mac that this
    /// version can't use is never overwritten by this Mac's older one (AC10).
    private var lastLocal: [String: String] = [:]
    private var lastLocalEntries: [String: [String: String]] = [:]
    private var lastSwitch = false
    private static let stateKey = "settingsSync.state"
    private static let writes = DispatchQueue(label: "Murmeli settings sync writes")
    private static let folderKey = "settingsSync.folder"

    init(settings: AppSettings, dictionaryStore: DictionaryStore, defaults: UserDefaults = .standard) {
        self.settings = settings
        self.dictionaryStore = dictionaryStore
        self.defaults = defaults
        let saved = defaults.data(forKey: Self.stateKey).flatMap(SettingsSync.decode)
        // An ID made new for a copied installation (#280) goes on with the saved state, so nothing counts as changed and a
        // removed rule stays removed; the other Mac's file is left alone.
        mine = saved ?? SyncFile(device: settings.syncDevice)
        mine.device = settings.syncDevice
        syncedFolder = defaults.string(forKey: Self.folderKey).map { URL(fileURLWithPath: $0, isDirectory: true) }
        snapshot()
    }

    private func snapshot() {
        lastLocal = settings.syncedValues()
        lastLocalEntries = Dictionary(uniqueKeysWithValues: AppSettings.SyncedList.allCases.map {
            ($0.rawValue, settings.syncedEntries($0))
        })
    }

    /// The folder in use: the Murmeli folder's `Settings` (#200, D-107); before one is chosen, the dictionary's chosen
    /// folder, none for Murmeli's own folder.
    var folder: URL? {
        if let root = settings.murmeliFolder {
            return MurmeliFolder.Layout(root: URL(fileURLWithPath: root, isDirectory: true)).settings
        }
        return dictionaryStore.usesCustomFolder ? dictionaryStore.fileURL.deletingLastPathComponent() : nil
    }

    /// The Murmeli folder and its move, for Settings → General.
    lazy var folders: MurmeliFolderModel = {
        let model = MurmeliFolderModel(settings: settings, dictionaryStore: dictionaryStore)
        model.syncer = self
        return model
    }()

    private var settingsWatcher: DispatchSourceFileSystemObject?
    private var watchedFolder: URL?

    /// The Murmeli folder's `Settings` is not the dictionary's folder, so it is watched on its own: another Mac's file
    /// arriving is read at once. A folder that can't be opened is tried again on the next look.
    private func watchSettingsFolder() {
        let wanted = settings.murmeliFolder != nil && isOn ? folder : nil
        guard wanted != watchedFolder else { return }
        settingsWatcher?.cancel()
        settingsWatcher = nil
        watchedFolder = nil
        guard let wanted else { return }
        let descriptor = open(wanted.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .rename, .delete],
                                                               queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.readFolder() } }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        settingsWatcher = source
        watchedFolder = wanted
    }

    var isOn: Bool { settings.syncSettings && folder != nil }

    /// The store whose folder is used, for the settings view to follow.
    var dictionaryStoreForView: DictionaryStore { dictionaryStore }

    func start() {
        lastSwitch = settings.syncSettings
        // A setting changed here: read after the change is stored.
        settings.objectWillChange
            .sink { [weak self] _ in DispatchQueue.main.async { self?.settingsChanged() } }
            .store(in: &cancellables)
        // The folder changes (another Mac's file arrives) or another folder is chosen.
        dictionaryStore.folderEvents
            .sink { [weak self] _ in self?.readFolder() }
            .store(in: &cancellables)
        dictionaryStore.$fileURL
            .dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.readFolder() } }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.readFolder() }
            .store(in: &cancellables)
        // A sync tool's change doesn't always show as a folder event; a folder that was gone may be back.
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.readFolder() }
        }
        readFolder()
    }

    func stop() {
        cancellables.removeAll()
        timer?.invalidate()
        timer = nil
    }

    // MARK: This Mac's changes

    private func settingsChanged() {
        if settings.syncSettings != lastSwitch {
            lastSwitch = settings.syncSettings
            // Turned on: start over, so the folder's settings count first (AC3); turned off: nothing changes (AC13).
            if lastSwitch { restart() }
            return
        }
        stampLocalChanges()
    }

    /// Turned on, or another folder: this Mac takes the folder's settings; with an empty folder its own are saved.
    private func restart() {
        // Rules removed here stay removed, so another Mac's older copy of one doesn't bring it back (AC8).
        var fresh = SyncFile(device: settings.syncDevice)
        for (list, items) in mine.entries {
            for (id, stamped) in items where stamped.value == nil { fresh.entries[list, default: [:]][id] = stamped }
        }
        mine = fresh
        lastWritten = nil
        syncedFolder = nil
        defaults.removeObject(forKey: Self.folderKey)
        readFolder()
    }

    /// Stamps what changed on this Mac since the last look with the time of the change.
    private func stampLocalChanges(at now: Date = Date()) {
        defer { snapshot() }
        guard isOn, syncedFolder == folder else { return }
        let date = stampDate(now)
        var changed = 0
        for (key, value) in settings.syncedValues() where mine.values[key]?.value != value {
            guard lastLocal[key] != value else { continue }
            mine.set(key, value, at: date)
            changed += 1
        }
        for list in AppSettings.SyncedList.allCases {
            let local = settings.syncedEntries(list)
            let before = lastLocalEntries[list.rawValue] ?? [:]
            for (id, value) in local where mine.entries[list.rawValue]?[id]?.value != value {
                guard before[id] != value else { continue }
                mine.setEntry(list.rawValue, id: id, value, at: date)
                changed += 1
            }
            // Removed here (AC8). A rule this version can't use was never here, so it is never removed (AC10).
            for id in before.keys where local[id] == nil && mine.entries[list.rawValue]?[id]?.value != nil {
                mine.removeEntry(list.rawValue, id: id, at: date)
                changed += 1
            }
        }
        guard changed > 0 else { return }
        Log.app.info("Settings sync: \(changed) change(s) on this Mac")
        save()
    }

    /// Now, but never before a change already seen: a Mac whose clock is behind still makes its change the newest.
    private func stampDate(_ now: Date) -> Date {
        let newest = (mine.values.values.map(\.changed) + mine.entries.values.flatMap { $0.values.map(\.changed) }).max()
        guard let newest, newest >= now else { return now }
        return newest.addingTimeInterval(0.001)
    }

    // MARK: The other Macs' changes

    /// Reads the other Macs' files off the main thread and takes what changed there later.
    func readFolder() {
        watchSettingsFolder()
        guard isOn, let folder else {
            if isWaiting { isWaiting = false }
            return
        }
        if folder != syncedFolder, syncedFolder != nil || !mine.values.isEmpty { restart(); return }
        guard !reading else { readAgain = true; return }
        reading = true
        let device = mine.device
        Task.detached {
            let result = Self.readOthers(in: folder, except: device)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.reading = false
                self.took(result, from: folder)
                if self.readAgain { self.readAgain = false; self.readFolder() }
            }
        }
    }

    private struct Read: Sendable {
        var others: [SyncFile] = []
        var reachable = true
        /// A file iCloud hasn't downloaded yet: started, read later.
        var pending = 0
        var unreadable = 0
    }

    nonisolated private static func readOthers(in folder: URL, except device: String) -> Read {
        var read = Read()
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else {
            read.reachable = false
            return read
        }
        for name in names {
            // iCloud's placeholder for a file not downloaded yet: `.Murmeli Settings <ID>.json.icloud`.
            if name.hasPrefix("."), name.hasSuffix(".icloud"),
               SettingsSync.device(fromFileName: String(name.dropFirst().dropLast(7))) != nil {
                try? FileManager.default.startDownloadingUbiquitousItem(at: folder.appendingPathComponent(name))
                read.pending += 1
                continue
            }
            guard let id = SettingsSync.device(fromFileName: name), id != device else { continue }
            let url = folder.appendingPathComponent(name)
            // Before asking for a download, which would follow a link (D-154).
            guard PlainFile.isRegular(url) else { read.unreadable += 1; continue }
            if DictionaryLocation.startDownloadIfNeeded(url) { read.pending += 1; continue }
            var data: Data?
            var coordinationError: NSError?
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { data = try? PlainFile.contents(of: $0) }
            // Damaged or half written: ignored, never read as empty settings (AC12).
            guard let data, let file = SettingsSync.decode(data), file.device == id else { read.unreadable += 1; continue }
            read.others.append(file)
        }
        return read
    }

    private func took(_ read: Read, from folder: URL) {
        guard isOn, folder == self.folder else { return }
        let firstRead = syncedFolder != folder
        isWaiting = !read.reachable || read.pending > 0
        guard read.reachable else { return }
        if firstRead {
            // Joining waits until every other Mac's file is downloaded, so this Mac never mistakes a folder still
            // arriving for an empty one (AC3).
            guard read.pending == 0 else { return }
            // What this Mac has and the folder doesn't is this Mac's, kept before the folder's values apply.
            let known = SettingsSync.merge(read.others + [mine])
            let date = stampDate(Date())
            for (key, value) in settings.syncedValues() where known.values[key] == nil { mine.set(key, value, at: date) }
            for list in AppSettings.SyncedList.allCases {
                for (id, value) in settings.syncedEntries(list) where known.entries[list.rawValue]?[id] == nil {
                    mine.setEntry(list.rawValue, id: id, value, at: date)
                }
            }
        } else {
            // A change made here since the last look counts before the folder's (it may be newer).
            stampLocalChanges()
        }
        let changes = SettingsSync.incoming(mine: mine, others: read.others)
        var applied = 0
        for (key, stamped) in changes.values {
            mine.values[key] = stamped
            if let value = stamped.value, settings.applySynced(key, value) { applied += 1 }
        }
        for (list, items) in changes.entries {
            for (id, stamped) in items { mine.entries[list, default: [:]][id] = stamped }
            if let synced = AppSettings.SyncedList(rawValue: list) {
                settings.applySyncedEntries(synced, mine.liveEntries(list))
                applied += items.count
            }
        }
        if applied > 0 || read.unreadable > 0 {
            Log.app.info("Settings sync: \(applied) change(s) from \(read.others.count) other Mac(s), \(read.unreadable) file(s) not readable")
        }
        syncedFolder = folder
        defaults.set(folder.path, forKey: Self.folderKey)
        // What was just taken is no change of this Mac's.
        snapshot()
        save()
    }

    // MARK: Writing

    /// Keeps the state on this Mac and writes this Mac's file when it changed; a failed write is tried again with the
    /// next read (AC11).
    private func save() {
        guard let data = try? SettingsSync.encode(mine) else { return }
        defaults.set(data, forKey: Self.stateKey)
        guard isOn, let folder, syncedFolder == folder, data != lastWritten else { return }
        let url = folder.appendingPathComponent(SettingsSync.fileName(device: mine.device))
        lastWritten = data
        // One write after another, so the file always ends with the newest state.
        Self.writes.async { [weak self] in
            var failed = false
            var coordinationError: NSError?
            NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { target in
                do { try data.write(to: target, options: .atomic) } catch { failed = true }
            }
            guard failed || coordinationError != nil else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if self.lastWritten == data { self.lastWritten = nil }
                    self.isWaiting = true
                    Log.app.info("Settings sync: this Mac's file could not be written; trying again later")
                }
            }
        }
    }

    // MARK: Checks

    /// For `demo check`: read now and wait for it, and for a write.
    func readNow() async {
        readFolder()
        for _ in 0..<200 where reading { try? await Task.sleep(for: .milliseconds(20)) }
        try? await Task.sleep(for: .milliseconds(100))
    }
}
