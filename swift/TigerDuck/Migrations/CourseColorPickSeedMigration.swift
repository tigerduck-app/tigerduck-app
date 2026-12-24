import Foundation

enum CourseColorPickSeedMigration {
    private static let doneKey = "CourseColorPickSeedMigration.v1.done"

    static func runIfNeeded(files: CourseColorFiles = CourseColorStore.shared.files, center: NotificationCenter = .default) {
        guard !AppUserDefaults.standard.bool(forKey: doneKey) else { return }
        guard let colors = files.loadCourseColorMapIfReadable() else {
            // Counts every colour in the map as picked, as at launch, so one assigned automatically
            // before the unlock is counted too; a sign-out then only warns about it.
            return ProtectedDataRetry.once(center: center) { runIfNeeded(files: files, center: center) }
        }
        files.savePickedCourseColors(files.loadPickedCourseColors().union(colors.keys))
        AppUserDefaults.standard.set(true, forKey: doneKey)
    }
}
