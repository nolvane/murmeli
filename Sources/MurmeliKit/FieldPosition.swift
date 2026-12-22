import Foundation

/// The numbers another app tells about its text field: where the cursor is, how much is selected, how long the text is. They are
/// used in sums, so one no text field can have counts as not told.
public enum FieldPosition {
    public static func isPlausible(location: Int, length: Int) -> Bool { isPlausible(location) && isPlausible(length) }

    public static func isPlausible(_ count: Int) -> Bool { (0...1_000_000_000).contains(count) }
}
