import AppKit
import ApplicationServices
import AVFoundation

/// Microphone and Accessibility access. Accessibility is needed to paste into other
/// apps and to see modifier-only shortcuts such as right ⌥.
@MainActor
final class Permissions: ObservableObject {
    @Published private(set) var microphone: AVAuthorizationStatus = .notDetermined
    @Published private(set) var accessibility = false

    /// Called when Accessibility access was just granted.
    var onAccessibilityGranted: (() -> Void)?
    /// Called when microphone access was just granted, also from System Settings (#125, D-51).
    var onMicrophoneGranted: (() -> Void)?

    private var timer: Timer?
    /// Fixed states that `refresh()` leaves alone (#44).
    private var isPreview = false

    init() {
        refresh()
        // Neither permission posts a notification when it changes in System Settings.
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    /// Fixed states for `demo check` and previews, with no timer reading the real ones (#44).
    init(preview microphone: AVAuthorizationStatus, accessibility: Bool) {
        self.microphone = microphone
        self.accessibility = accessibility
        isPreview = true
    }

    /// For `demo check`: Accessibility becomes allowed, as if granted in System Settings (#44), through the same
    /// detection as `refresh()`.
    func simulateAccessibilityGrant() {
        apply(microphone: microphone, accessibility: true)
    }

    /// For `demo check`: the microphone becomes allowed, as if granted in System Settings (#125), through the
    /// same detection as `refresh()`.
    func simulateMicrophoneGrant() {
        apply(microphone: .authorized, accessibility: accessibility)
    }

    var allGranted: Bool { microphone == .authorized && accessibility }

    func refresh() {
        guard !isPreview else { return }
        apply(microphone: AVCaptureDevice.authorizationStatus(for: .audio), accessibility: AXIsProcessTrusted())
    }

    /// Takes in the current state and reports a permission that just became allowed.
    private func apply(microphone mic: AVAuthorizationStatus, accessibility trusted: Bool) {
        if mic != microphone {
            microphone = mic
            if mic == .authorized { onMicrophoneGranted?() }
        }
        if trusted != accessibility {
            accessibility = trusted
            if trusted { onAccessibilityGranted?() }
        }
    }

    @discardableResult
    func requestMicrophone() async -> Bool {
        let granted = await AVCaptureDevice.requestAccess(for: .audio)
        refresh()
        return granted
    }

    /// Shows the system prompt that leads to System Settings > Privacy > Accessibility.
    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    func openAccessibilitySettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    func openMicrophoneSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
    }

    private func open(_ string: String) {
        if let url = URL(string: string) { NSWorkspace.shared.open(url) }
    }
}
