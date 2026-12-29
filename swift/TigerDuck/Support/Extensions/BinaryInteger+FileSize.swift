import Foundation

nonisolated extension BinaryInteger {
    /// The formatter by itself writes "Zero KB" and, under a kilobyte, "821 byte" even in Chinese.
    var fileSizeText: String {
        if self > 0, self < 1000 { return "\(self) B" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.allowsNonnumericFormatting = false
        return formatter.string(fromByteCount: Swift.max(Int64(self), 0))
    }
}
