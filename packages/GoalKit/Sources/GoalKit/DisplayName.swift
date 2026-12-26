import Foundation

public enum DisplayName {
    /// A name like "zane.bookbinder" is taken as first.last and shown as "Zane"; anything else is unchanged.
    public static func friendly(_ raw: String) -> String {
        let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty,
              !raw.contains(" "), !raw.contains("@") else { return raw }
        return parts[0].prefix(1).uppercased() + parts[0].dropFirst()
    }
}
