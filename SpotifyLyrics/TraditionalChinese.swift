import Foundation

/// Converts Simplified Chinese lyric text to Traditional Chinese using
/// the system ICU transform. Text that is already Traditional (or not
/// Chinese) passes through unchanged.
enum TraditionalChinese {
    static func convert(_ text: String) -> String {
        let mutable = NSMutableString(string: text)
        CFStringTransform(mutable, nil, "Hans-Hant" as CFString, false)
        return mutable as String
    }
}
