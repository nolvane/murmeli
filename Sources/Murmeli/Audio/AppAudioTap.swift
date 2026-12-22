import AVFoundation
import AudioToolbox
import CoreAudio
import Foundation
import MurmeliKit

/// Why the meeting app's sound can't be recorded (#112, D-82).
enum AppAudioTapError: LocalizedError {
    case unsupportedSystem
    case appNotPlaying
    case tapFailed(OSStatus)

    var errorDescription: String? {
        switch self {
        case .unsupportedSystem:
            String(localized: "Recording another app's sound needs macOS 14.2 or later. Only your microphone is recorded.")
        case .appNotPlaying:
            String(localized: "This app has no sound Murmeli can record yet. Start the call first, then try again.")
        case .tapFailed:
            String(localized: "Murmeli can't record this app's sound. Only your microphone is recorded.")
        }
    }
}

/// The sound one app plays, captured with a Core Audio process tap (macOS 14.2 and later) and kept as 16 kHz mono,
/// like the microphone (#112, D-82). The app still plays as before; nothing is written to disk. Samples are drained
/// by the meeting while it runs, so at most a few seconds are held here.
final class AppAudioTap: @unchecked Sendable {
    /// The processes of the app: its own and its helpers' (a browser plays a call from a helper process).
    private(set) var processes: [AudioObjectID]
    /// The app's bundle ID, to pick up helper processes it starts later; nil for a single process.
    private let bundleID: String?
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var converter: AVAudioConverter?
    private var sourceFormat: AVAudioFormat?
    private let targetFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1,
                                             interleaved: false)!
    private let lock = NSLock()
    private var samples: [Float] = []
    private var heardSound = false
    /// The level of the last buffer, for the meeting bar's wave (#274); read from the main thread under `lock`.
    private var lastLevel: Float = 0
    private let queue = DispatchQueue(label: "Murmeli.AppAudioTap", qos: .userInitiated)

    /// The app's processes as Core Audio knows them; empty when it has played nothing since it started.
    static func processes(bundleID: String) -> [AudioObjectID] {
        guard #available(macOS 14.2, *) else { return [] }
        return processObjects().filter { object in
            guard let id = string(object, kAudioProcessPropertyBundleID) else { return false }
            return MeetingApps.belongs(processBundleID: id, to: bundleID)
        }
    }

    /// The process of one command-line player by its process ID, for the tap's check (`Murmeli meeting-tap`).
    static func processes(pid: pid_t) -> [AudioObjectID] {
        guard #available(macOS 14.2, *) else { return [] }
        return processObjects().filter { object in
            var address = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyPID, mScope: kAudioObjectPropertyScopeGlobal,
                                                     mElement: kAudioObjectPropertyElementMain)
            var value: pid_t = 0
            var size = UInt32(MemoryLayout<pid_t>.size)
            return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr && value == pid
        }
    }

    /// Whether the tapped app still plays to the speakers; a check mutes it so it doesn't play aloud.
    private let mutesApp: Bool

    init(bundleID: String) throws {
        guard #available(macOS 14.2, *) else { throw AppAudioTapError.unsupportedSystem }
        processes = Self.processes(bundleID: bundleID)
        self.bundleID = bundleID
        mutesApp = false
        guard !processes.isEmpty else { throw AppAudioTapError.appNotPlaying }
    }

    init(pid: pid_t, muted: Bool) throws {
        guard #available(macOS 14.2, *) else { throw AppAudioTapError.unsupportedSystem }
        processes = Self.processes(pid: pid)
        bundleID = nil
        mutesApp = muted
        guard !processes.isEmpty else { throw AppAudioTapError.appNotPlaying }
    }

    /// The level of the sound the app played last (#274), 0 to 1; 0 again after a stop.
    var latestLevel: Float {
        lock.lock(); defer { lock.unlock() }
        return lastLevel
    }

    /// Whether the tap delivered anything but exact silence: macOS sends only zeros while the system audio
    /// recording permission is off, so long silence while the app plays hints at that.
    var hasHeardSound: Bool {
        lock.lock(); defer { lock.unlock() }
        return heardSound
    }

    /// Started and not stopped since: a tap that failed is tried again.
    private var wanted = false

    func start() throws {
        guard #available(macOS 14.2, *) else { throw AppAudioTapError.unsupportedSystem }
        wanted = true
        let description = CATapDescription(stereoMixdownOfProcesses: processes)
        description.uuid = UUID()
        description.muteBehavior = mutesApp ? .muted : .unmuted
        description.isPrivate = true
        var status = AudioHardwareCreateProcessTap(description, &tapID)
        guard status == noErr else { throw AppAudioTapError.tapFailed(status) }

        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        status = AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &format)
        guard status == noErr, let source = AVAudioFormat(streamDescription: &format),
              let converter = AVAudioConverter(from: source, to: targetFormat) else {
            tearDown()
            throw AppAudioTapError.tapFailed(status)
        }
        converter.downmix = true
        sourceFormat = source
        self.converter = converter

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Murmeli meeting",
            kAudioAggregateDeviceUIDKey: "Murmeli.meeting.\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString,
                                               kAudioSubTapDriftCompensationKey: true]],
        ]
        status = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID)
        guard status == noErr else {
            tearDown()
            throw AppAudioTapError.tapFailed(status)
        }
        // The IO proc delivers the aggregate device's stream: when its rate differs from the tap's, convert from
        // the device's rate, or the others would sound faster or slower to the speech model.
        var rate: Float64 = 0
        var rateSize = UInt32(MemoryLayout<Float64>.size)
        var rateAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyNominalSampleRate,
                                                     mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        if AudioObjectGetPropertyData(aggregateID, &rateAddress, 0, nil, &rateSize, &rate) == noErr, rate > 0,
           rate != source.sampleRate,
           let adjusted = AVAudioFormat(commonFormat: source.commonFormat, sampleRate: rate,
                                        channels: source.channelCount, interleaved: source.isInterleaved),
           let adjustedConverter = AVAudioConverter(from: adjusted, to: targetFormat) {
            adjustedConverter.downmix = true
            sourceFormat = adjusted
            self.converter = adjustedConverter
        }
        status = AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, queue) { [weak self] _, input, _, _, _ in
            self?.process(input)
        }
        guard status == noErr else {
            tearDown()
            throw AppAudioTapError.tapFailed(status)
        }
        status = AudioDeviceStart(aggregateID, procID)
        guard status == noErr else {
            tearDown()
            throw AppAudioTapError.tapFailed(status)
        }
        Log.audio.info("App sound tap started: \(self.processes.count, privacy: .public) processes, \(source.sampleRate, privacy: .public) Hz")
    }

    func stop() {
        wanted = false
        tearDown()
    }

    /// Should record but doesn't: a renewed tap failed (#281, D-143).
    var isDown: Bool { wanted && aggregateID == kAudioObjectUnknown }

    private func tearDown() {
        lock.lock(); lastLevel = 0; lock.unlock()
        if aggregateID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(aggregateID, procID)
                AudioDeviceDestroyIOProcID(aggregateID, procID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        procID = nil
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        if tapID != kAudioObjectUnknown, #available(macOS 14.2, *) {
            AudioHardwareDestroyProcessTap(tapID)
        }
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    /// Taps the app's processes again when it started new ones (a browser's audio helper restarting, a call moved
    /// to another helper) and when the last tap failed, so "Others" doesn't fall silent. Captured samples stay.
    func refresh() {
        guard let bundleID, wanted else { return }
        let now = Self.processes(bundleID: bundleID)
        guard !now.isEmpty, isDown || Set(now) != Set(processes) else { return }
        tearDown()
        processes = now
        do {
            try start()
            Log.audio.info("App sound tap renewed: \(now.count, privacy: .public) processes")
        } catch {
            Log.audio.error("App sound tap could not be renewed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// The samples captured since the last call, removed from here.
    func drain() -> [Float] {
        lock.lock(); defer { lock.unlock() }
        let out = samples
        samples.removeAll(keepingCapacity: true)
        return out
    }

    deinit { stop() }

    // MARK: - Audio thread

    private func process(_ input: UnsafePointer<AudioBufferList>) {
        guard let converter, let sourceFormat,
              let buffer = AVAudioPCMBuffer(pcmFormat: sourceFormat, bufferListNoCopy: input, deallocator: nil),
              buffer.frameLength > 0 else { return }
        let ratio = targetFormat.sampleRate / sourceFormat.sampleRate
        guard let output = AVAudioPCMBuffer(pcmFormat: targetFormat,
                                            frameCapacity: AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64)
        else { return }
        var delivered = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, inputStatus in
            if delivered { inputStatus.pointee = .noDataNow; return nil }
            delivered = true
            inputStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, error == nil, let channel = output.floatChannelData?[0], output.frameLength > 0 else { return }
        let chunk = UnsafeBufferPointer(start: channel, count: Int(output.frameLength))
        let loud = chunk.contains { $0 != 0 }
        let level = AudioLevel.level(of: chunk)
        lock.lock()
        samples.append(contentsOf: chunk)
        if loud { heardSound = true }
        lastLevel = level
        lock.unlock()
    }

    // MARK: - Core Audio helpers

    /// Which processes run input and which run output now, by their bundle IDs (#226, D-119): only these two flags and the ID,
    /// no sound. Blocks while Core Audio answers, so it runs off the main thread.
    static func activity() -> [(bundleID: String, input: Bool, output: Bool)] {
        guard #available(macOS 14.2, *) else { return [] }
        return processObjects().compactMap { object in
            guard let id = string(object, kAudioProcessPropertyBundleID) else { return nil }
            return (id, flag(object, kAudioProcessPropertyIsRunningInput), flag(object, kAudioProcessPropertyIsRunningOutput))
        }
    }

    private static func flag(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr && value != 0
    }

    private static func processObjects() -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr
        else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &objects) == noErr
        else { return [] }
        return objects
    }

    private static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }
}
