import AudioToolbox
import AVFoundation
import Foundation
import MurmeliKit

enum RecorderError: LocalizedError {
    case noInputDevice
    case converterUnavailable

    var errorDescription: String? {
        switch self {
        case .noInputDevice: return String(localized: "No microphone found.")
        case .converterUnavailable: return String(localized: "The microphone format is not supported.")
        }
    }
}

/// What the dictation flow records from: the microphone, or a clip in a test build (#45).
protocol AudioCapturing: AnyObject {
    var onLevel: ((Float) -> Void)? { get set }
    var onInterrupted: (() -> Void)? { get set }
    var isRecording: Bool { get }
    var sampleCount: Int { get }
    func start(deviceUID: String?) throws
    @discardableResult func stop() -> [Float]
    func snapshot() -> [Float]
}

/// Captures the microphone and keeps it as 16 kHz mono Float32, the format the speech model expects.
///
/// The engine runs only while recording, so the microphone indicator is only on while you dictate.
final class AudioRecorder: AudioCapturing, @unchecked Sendable {
    static let sampleRate: Double = 16_000

    /// Normalised input level 0...1, delivered on the main queue about 45 times a second.
    var onLevel: ((Float) -> Void)?
    /// The input device disappeared or changed while recording.
    var onInterrupted: (() -> Void)?
    /// A meeting (#112, D-82) turns on macOS's echo cancellation, so the others' voices from the Mac's speakers are
    /// not heard a second time as yours. Set before `start`; dictation leaves it off.
    var cancelsEcho = false
    /// The input's channels and whether echo cancellation is really on, for a meeting's log line (#262, D-133).
    private(set) var inputChannels = 0
    private(set) var echoActive = false
    private var heard = false

    /// True once anything above exact silence arrived since `start` (#262, D-133): a microphone that sends only zeros
    /// is noticed in a meeting.
    var hasHeardSound: Bool {
        lock.lock(); defer { lock.unlock() }
        return heard
    }

    private let targetFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: AudioRecorder.sampleRate, channels: 1, interleaved: false)!
    private let lock = NSLock()
    private var samples: [Float] = []
    private var engine: AVAudioEngine?
    private var converter: AVAudioConverter?
    private var configObserver: NSObjectProtocol?

    var isRecording: Bool { engine != nil }

    /// Number of 16 kHz samples captured so far.
    var sampleCount: Int {
        lock.lock(); defer { lock.unlock() }
        return samples.count
    }

    func start(deviceUID: String?) throws {
        do {
            try begin(deviceUID: deviceUID, echo: cancelsEcho)
        } catch RecorderError.noInputDevice {
            throw RecorderError.noInputDevice
        } catch where cancelsEcho {
            // Echo cancellation can refuse a device or format: record without it rather than not at all.
            Log.audio.error("Recording with echo cancellation failed, retrying without: \(error.localizedDescription, privacy: .public)")
            try begin(deviceUID: deviceUID, echo: false)
        }
    }

    private func begin(deviceUID: String?, echo: Bool) throws {
        _ = stop()

        let engine = AVAudioEngine()
        let input = engine.inputNode
        // Voice processing replaces the input's audio unit, so it comes before the device is chosen.
        echoActive = false
        if echo {
            do {
                try input.setVoiceProcessingEnabled(true)
                echoActive = true
                // The meeting app keeps its volume as far as macOS allows: the least ducking of other audio.
                input.voiceProcessingOtherAudioDuckingConfiguration =
                    AVAudioVoiceProcessingOtherAudioDuckingConfiguration(enableAdvancedDucking: false, duckingLevel: .min)
            } catch {
                Log.audio.error("Echo cancellation unavailable: \(error.localizedDescription, privacy: .public)")
            }
        }
        if let deviceUID {
            // Unplugged between the key press and now: no silent switch to another device (#33).
            guard let deviceID = AudioDevices.deviceID(forUID: deviceUID) else { throw RecorderError.noInputDevice }
            if let unit = input.audioUnit {
                var id = deviceID
                let status = AudioUnitSetProperty(
                    unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                    &id, UInt32(MemoryLayout<AudioDeviceID>.size))
                if status != noErr { Log.audio.error("Could not select input device: \(status)") }
            }
        }

        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw RecorderError.noInputDevice }
        // More than two channels (the microphone with echo cancellation on) take the first one (#262, D-133).
        guard let converter = MonoInput.converter(from: format, to: targetFormat) else {
            throw RecorderError.converterUnavailable
        }
        self.converter = converter

        inputChannels = Int(format.channelCount)
        lock.lock()
        heard = false
        samples.removeAll(keepingCapacity: true)
        samples.reserveCapacity(Int(Self.sampleRate) * 60)
        lock.unlock()

        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.process(buffer)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw error
        }
        self.engine = engine

        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            Log.audio.info("Audio configuration changed while recording")
            self?.onInterrupted?()
        }
        Log.audio.info("Recording from \(format.sampleRate, privacy: .public) Hz, \(format.channelCount) ch")
    }

    /// Stops recording and returns everything captured.
    @discardableResult
    func stop() -> [Float] {
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        configObserver = nil
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        engine = nil
        converter = nil
        return snapshot()
    }

    /// The audio captured since the last call, removed from here, so a long meeting never holds more than a few
    /// seconds of the microphone (#112).
    func drain() -> [Float] {
        lock.lock(); defer { lock.unlock() }
        let out = samples
        samples.removeAll(keepingCapacity: true)
        return out
    }

    /// A copy of the audio captured so far, while recording continues.
    func snapshot() -> [Float] {
        lock.lock(); defer { lock.unlock() }
        return samples
    }

    // MARK: - Audio thread

    private func process(_ buffer: AVAudioPCMBuffer) {
        guard let converter else { return }
        let level = Self.level(of: buffer)

        let ratio = targetFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else { return }

        var delivered = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, inputStatus in
            if delivered {
                inputStatus.pointee = .noDataNow
                return nil
            }
            delivered = true
            inputStatus.pointee = .haveData
            return buffer
        }
        if status == .error || error != nil { return }

        if let channel = output.floatChannelData?[0], output.frameLength > 0 {
            let chunk = UnsafeBufferPointer(start: channel, count: Int(output.frameLength))
            let sound = chunk.contains { $0 != 0 }
            lock.lock()
            samples.append(contentsOf: chunk)
            if sound { heard = true }
            lock.unlock()
        }

        DispatchQueue.main.async { [weak self] in self?.onLevel?(level) }
    }

    /// RMS of the first channel mapped from -55...-12 dBFS to 0...1.
    private static func level(of buffer: AVAudioPCMBuffer) -> Float {
        guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        let count = Int(buffer.frameLength)
        var sum: Float = 0
        for index in 0..<count {
            let sample = channel[index]
            sum += sample * sample
        }
        let rms = (sum / Float(count)).squareRoot()
        let decibels = 20 * log10(max(rms, 1e-7))
        return min(max((decibels + 55) / 43, 0), 1)
    }
}
