import Foundation
import Observation

enum MoodleDownloadState: Equatable {
    case notDownloaded
    case downloading(progress: Double)
    case downloaded(URL)
    case failed(message: String)
}

nonisolated enum MoodleFileOwner: Hashable, Sendable {
    case module(Int)
    case post(Int)
    case submission(Int)

    fileprivate var folderName: String {
        switch self {
        case .module(let id): "m\(id)"
        case .post(let id): "p\(id)"
        case .submission(let id): "s\(id)"
        }
    }
}

@Observable
@MainActor
final class MoodleFileDownloads {
    typealias Fetch = @Sendable (_ file: MoodleFile, _ progress: @escaping @Sendable (Double) -> Void) async throws -> URL

    static let shared = MoodleFileDownloads(root: MoodleFiles.shared.moodleFilesDir)

    nonisolated let root: URL
    private var progress: [URL: Double] = [:]
    private var failures: [URL: String] = [:]
    private var revision = 0
    @ObservationIgnored private var running: [URL: Running] = [:]

    private struct Running {
        let version: Date?
        let attempt: UUID
        let task: Task<URL?, Never>
    }

    init(root: URL) {
        self.root = root
    }

    private nonisolated func folder(courseId: Int, account: String) -> URL {
        let accountFolder = String(account.unicodeScalars.filter(CharacterSet.alphanumerics.contains).map(Character.init))
        return root
            .appendingPathComponent(accountFolder.isEmpty ? "_" : accountFolder, isDirectory: true)
            .appendingPathComponent(Self.filesFolder, isDirectory: true)
            .appendingPathComponent(String(courseId), isDirectory: true)
    }

    nonisolated func hasFiles(courseId: Int, account: String) -> Bool {
        FileManager.default.enumerator(at: folder(courseId: courseId, account: account), includingPropertiesForKeys: nil)?
            .contains { ($0 as? URL)?.hasDirectoryPath == false } ?? false
    }

    nonisolated func location(of file: MoodleFile, owner: MoodleFileOwner, courseId: Int, account: String) -> URL {
        folder(courseId: courseId, account: account)
            .appendingPathComponent(owner.folderName, isDirectory: true)
            .appendingPathComponent(file.downloadDigest, isDirectory: true)
            .appendingPathComponent(Self.safeName(file.name))
    }

    func state(of file: MoodleFile, at location: URL) -> MoodleDownloadState {
        _ = revision
        if let share = progress[location] { return .downloading(progress: share) }
        if Self.hasCopy(of: file, at: location) { return .downloaded(location) }
        if let message = failures[location] { return .failed(message: message) }
        return .notDownloaded
    }

    @discardableResult
    func download(_ file: MoodleFile, to location: URL, fetch: @escaping Fetch, for signIn: SignIn) async -> URL? {
        if Self.hasCopy(of: file, at: location) { return location }
        if let current = running[location] {
            if Self.isSameVersion(current.version, file.modified) { return await current.task.value }
            cancel(location)
        }
        failures[location] = nil
        progress[location] = 0
        let attempt = UUID()
        let task = Task { await self.transfer(file, to: location, attempt: attempt, fetch: fetch, signIn: signIn) }
        running[location] = Running(version: file.modified, attempt: attempt, task: task)
        let copy = await task.value
        if running[location]?.task == task {
            running[location] = nil
            progress[location] = nil
        }
        revision += 1
        return copy
    }

    func cancel(_ location: URL) {
        guard let current = running.removeValue(forKey: location) else { return }
        progress[location] = nil
        current.task.cancel()
    }

    func remove(_ location: URL) {
        try? FileManager.default.removeItem(at: location)
        revision += 1
    }

    func cancelAll() {
        running.values.forEach { $0.task.cancel() }
        running = [:]
        progress = [:]
        failures = [:]
        revision += 1
    }

    nonisolated static let filesFolder = "files"
    nonisolated static let picturesFolder = "pictures"

    nonisolated func measure() async -> Int {
        let root = root
        return await Task.detached { Self.downloaded(in: root).reduce(0) { $0 + FileManager.default.bytes(at: $1) } }.value
    }

    func clear() async -> Int {
        cancelAll()
        let root = root
        let left = await Task.detached {
            let downloaded = Self.downloaded(in: root)
            for file in downloaded { try? FileManager.default.removeItem(at: file) }
            return downloaded.reduce(0) { $0 + FileManager.default.bytes(at: $1) }
        }.value
        revision += 1
        return left
    }

    private nonisolated static func downloaded(in root: URL) -> [URL] {
        let files = FileManager.default
        let accounts = (try? files.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        return accounts.flatMap { account -> [URL] in
            guard (try? account.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { return [account] }
            let entries = (try? files.contentsOfDirectory(at: account, includingPropertiesForKeys: nil)) ?? []
            return entries.filter { $0.lastPathComponent != picturesFolder }
        }
    }

    func removeOutdated(_ files: [(file: MoodleFile, location: URL)]) {
        var changed = false
        for (file, location) in files {
            if let current = running[location] {
                guard !Self.isSameVersion(current.version, file.modified) else { continue }
                cancel(location)
                changed = true
            } else if Self.hasOutdatedCopy(of: file, at: location) {
                try? FileManager.default.removeItem(at: location)
                changed = true
            }
        }
        if changed { revision += 1 }
    }

    private func transfer(
        _ file: MoodleFile,
        to location: URL,
        attempt: UUID,
        fetch: Fetch,
        signIn: SignIn
    ) async -> URL? {
        do {
            let temporary = try await fetch(file) { share in
                Task { @MainActor in self.report(share, for: location, attempt: attempt) }
            }
            defer { try? FileManager.default.removeItem(at: temporary) }
            guard !Task.isCancelled, signIn.isCurrent else { return nil }
            try Self.place(temporary, at: location, modified: file.modified)
            return location
        } catch is CancellationError {
            return nil
        } catch {
            guard !Task.isCancelled, signIn.isCurrent else { return nil }
            failures[location] = MoodleFailure.message(for: error)
            AppLogger.breadcrumb("moodle file download failed: \(error)", category: "moodle")
            return nil
        }
    }

    private func report(_ share: Double, for location: URL, attempt: UUID) {
        guard running[location]?.attempt == attempt else { return }
        let percent = (min(max(share, 0), 1) * 100).rounded(.down) / 100
        if progress[location] != percent { progress[location] = percent }
    }

    private nonisolated static func place(_ temporary: URL, at location: URL, modified: Date?) throws {
        let files = FileManager.default
        try files.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? files.removeItem(at: location)
        try files.moveItem(at: temporary, to: location)
        let attributes = placedAttributes(modified: modified)
        if !attributes.isEmpty {
            try files.setAttributes(attributes, ofItemAtPath: location.path)
        }
    }

    nonisolated static func placedAttributes(modified: Date?) -> [FileAttributeKey: Any] {
        var attributes: [FileAttributeKey: Any] = [:]
        #if os(iOS)
        attributes[.protectionKey] = FileProtectionType.completeUnlessOpen
        #endif
        if let modified { attributes[.modificationDate] = modified }
        return attributes
    }

    private nonisolated static func hasCopy(of file: MoodleFile, at location: URL) -> Bool {
        guard let copied = modificationDate(at: location) else { return false }
        return file.modified.map { isSameSecond($0, copied) } ?? true
    }

    private nonisolated static func hasOutdatedCopy(of file: MoodleFile, at location: URL) -> Bool {
        guard let copied = modificationDate(at: location), let modified = file.modified else { return false }
        return !isSameSecond(modified, copied)
    }

    private nonisolated static func isSameVersion(_ lhs: Date?, _ rhs: Date?) -> Bool {
        switch (lhs, rhs) {
        case let (lhs?, rhs?): isSameSecond(lhs, rhs)
        case (nil, nil): true
        default: false
        }
    }

    private nonisolated static func modificationDate(at location: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: location.path))?[.modificationDate] as? Date
    }

    private nonisolated static func isSameSecond(_ lhs: Date, _ rhs: Date) -> Bool {
        lhs.timeIntervalSince1970.rounded() == rhs.timeIntervalSince1970.rounded()
    }

    /// A leading dot would hide the file in the Files app.
    nonisolated static func safeName(_ name: String) -> String {
        let cleaned = String(name.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_").drop { $0 == "." })
        guard !cleaned.isEmpty else { return "file" }
        let (stem, suffix) = nameParts(cleaned)
        return fileName(stem, suffix)
    }

    /// The stem and the extension with its dot; an extension longer than any real one stays in the
    /// stem, where it can be shortened.
    nonisolated static func nameParts(_ name: String) -> (stem: String, suffix: String) {
        let suffix = (name as NSString).pathExtension
        guard !suffix.isEmpty, suffix.utf8.count <= 32 else { return (name, "") }
        return ((name as NSString).deletingPathExtension, "." + suffix)
    }

    /// POSIX `NAME_MAX` is 255 bytes, the limit of file systems such as ext4 that a shared copy may
    /// land on, so the stem gives up whole characters to fit the ending.
    nonisolated static func fileName(_ stem: String, _ ending: String) -> String {
        var stem = stem
        while !stem.isEmpty, stem.utf8.count + ending.utf8.count > 255 { stem.removeLast() }
        return stem + ending
    }
}
