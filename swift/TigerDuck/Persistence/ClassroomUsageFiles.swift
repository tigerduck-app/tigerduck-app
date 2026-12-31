import Foundation

struct ClassroomUsageFiles: AccountScoped {
    var folders: CacheFolders = .app

    static func forgetAccount(in storage: AccountStorage) {
        storage.folders.cacheFiles.remove("classroom_usage.json")
    }

    func load() -> [Int: ClassroomUsageService.KeptUsage]? {
        folders.cacheFiles.load("classroom_usage.json")
    }

    func save(_ kept: [Int: ClassroomUsageService.KeptUsage]) {
        folders.cacheFiles.save(kept, to: "classroom_usage.json")
    }
}
