import Foundation

/// Which window a launch opens by itself (#125, D-51).
public enum FirstLaunch: Equatable, Sendable {
    /// The setup assistant: only on the first launch of an installation.
    case assistant
    /// Settings → General, because Microphone or Accessibility is missing (D-19).
    case settings
    case nothing

    /// `showSettings` is false for test sessions, which open no window by themselves.
    public static func decide(isFirstLaunch: Bool, allGranted: Bool, showSettings: Bool) -> FirstLaunch {
        guard showSettings else { return .nothing }
        if isFirstLaunch { return .assistant }
        return allGranted ? .nothing : .settings
    }
}

/// The screens of the setup assistant and where you are in them (#125, D-51). Continue is never blocked:
/// every step can be skipped and finished later in Settings.
public struct SetupSteps: Equatable, Sendable {
    public enum Step: String, CaseIterable, Sendable {
        case microphone, accessibility, model, folder, howToDictate, done
    }

    public let steps: [Step]
    public private(set) var index = 0

    public static let full = SetupSteps(steps: [.microphone, .accessibility, .model, .folder, .howToDictate, .done])
    /// Opened again from Settings → About: only the tutorial.
    public static let tutorial = SetupSteps(steps: [.howToDictate, .done])

    public var current: Step { steps[index] }
    public var isFirst: Bool { index == 0 }
    public var isLast: Bool { index == steps.count - 1 }

    /// Moves to the next step and returns it, or nil on the last one.
    @discardableResult
    public mutating func advance() -> Step? {
        guard !isLast else { return nil }
        index += 1
        return current
    }

    /// Moves to the previous step and returns it, or nil on the first one.
    @discardableResult
    public mutating func goBack() -> Step? {
        guard !isFirst else { return nil }
        index -= 1
        return current
    }
}
