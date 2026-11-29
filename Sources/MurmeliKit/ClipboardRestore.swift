/// Which clipboard contents Murmeli puts back after pasting a dictation.
public enum ClipboardRestore {
    /// The type password managers add to what they copy (nspasteboard.org).
    public static let concealedType = "org.nspasteboard.ConcealedType"

    /// Password managers clear a copied password after a while, but only while it is still the
    /// clipboard's latest entry. Writing it back after the paste would keep it there for good, so a
    /// clipboard holding anything concealed is left empty instead.
    public static func shouldRestore(itemTypes: [[String]]) -> Bool {
        !itemTypes.contains { $0.contains(concealedType) }
    }
}
