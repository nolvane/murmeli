/// What Murmeli was started with. macOS and Sparkle start it without arguments or with options such as `-AppleLanguages (de)`; a
/// first word without a dash is a command (D-154).
public enum LaunchArguments {
    public static func nameCommand(_ arguments: [String]) -> Bool {
        arguments.first.map { !$0.hasPrefix("-") } ?? false
    }
}
