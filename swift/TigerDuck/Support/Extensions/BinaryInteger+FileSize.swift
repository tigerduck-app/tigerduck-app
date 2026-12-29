import Foundation

nonisolated extension BinaryInteger {
    /// The formatter by itself writes "Zero KB" and, under a kilobyte, "821 byte" even in Chinese.
    var fileSizeText: String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.allowsNonnumericFormatting = false
        return formatter.string(fromByteCount: self > 0 ? max(Int64(self), 1000) : 0)
    }
}
