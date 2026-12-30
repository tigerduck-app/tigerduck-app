import Foundation

public enum CountdownWidth {
    /// The widest value a timer of `seconds` shows. In a widget, timer text fills the width it is
    /// offered, so a hidden copy of this sizes it:
    /// https://developer.apple.com/documentation/swiftui/text/init(timerinterval:pausetime:countsdown:showshours:)
    public static func widest(seconds: Int) -> String {
        func zeros(_ value: Int) -> String { String(repeating: "0", count: String(value).count) }
        return seconds >= 3_600 ? zeros(seconds / 3_600) + ":00:00" : zeros(seconds / 60) + ":00"
    }
}
