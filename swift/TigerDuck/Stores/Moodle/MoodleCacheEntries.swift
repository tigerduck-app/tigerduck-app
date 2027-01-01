import Foundation

extension CacheListEntry {
    /// A course with downloaded files keeps its materials until its page asks again: a newer list no
    /// longer opens a file the teacher has replaced.
    static func moodle(
        in context: MoodleCacheContext,
        api: MoodleCourseAPI? = nil,
        downloads: MoodleFileDownloads = .shared,
        news: [InboxItem] = InboxStore.shared.document.items,
        term: String = CourseSelectionService.currentSemesterCode()
    ) -> [CacheListEntry] {
        let enrolled = context.cache.loadEnrolledMoodleCourseIds()
        let current = CourseLookup.moodleCourseIds(semester: term, in: context.cache.loadMoodleCourseIdMap()).filter(enrolled.contains)
        let past = enrolled.subtracting(current).sorted(by: >)
        let pages = MoodleCachePages(context: context, api: api ?? .live(for: context.signIn, renewsToken: false), term: current)
        return [
            pages.entry("members", days: 14, of: current, named: MoodleMemberList.cacheName, feed: \.members) { await $0.refreshMembers() },
            pages.forums(days: 7),
            pages.entry(
                "materials", days: 7, of: current, named: MoodleCourseMaterials.cacheName, feed: \.materials,
                isKept: { downloads.hasFiles(courseId: $0, account: context.account) }
            ) { await $0.refreshMaterials(removesOutdatedFiles: false) },
            pages.entry(
                "grades", days: 7, of: current, named: MoodleCourseGrades.cacheName, feed: \.grades,
                newsAt: { courseId in news.filter { $0.isAssignmentGrade && $0.course?.moodleId == courseId }.map(\.date).max() }
            ) { await $0.refreshGrades() },
            pages.entry("summary", days: 30, of: current, named: MoodleCourseSummary.cacheName, feed: \.summary) {
                await $0.refreshSummary()
            },
            pages.entry("past_members", days: nil, of: past, named: MoodleMemberList.cacheName, feed: \.members) {
                await $0.refreshMembers()
            },
        ]
    }
}

@MainActor
private struct MoodleCachePages {
    let context: MoodleCacheContext
    let api: MoodleCourseAPI
    let term: [Int]

    func entry<Value>(
        _ name: String,
        days: Double?,
        of courses: [Int],
        named cacheName: @escaping (Int) -> String,
        feed: KeyPath<MoodleCourseStore, MoodleFeed<Value>>,
        isKept: @escaping (Int) -> Bool = { _ in false },
        newsAt: @escaping (Int) -> Date? = { _ in nil },
        refresh: @escaping (MoodleCourseStore) async -> Void
    ) -> CacheListEntry {
        CacheListEntry(name: name, lifetime: days.map { $0 * 24 * 60 * 60 }, copies: courses.map { courseId in
            CacheListEntry.Copy(
                id: courseId,
                fetchedAt: { [context] in
                    let fetchedAt = context.cache.moodleDataFetchedAt(name: cacheName(courseId), account: context.account)
                    guard let fetchedAt, let news = newsAt(courseId), news > fetchedAt else { return fetchedAt }
                    return nil
                },
                isKept: { isKept(courseId) },
                load: { try await load(courseId, feed: feed, refresh: refresh) }
            )
        })
    }

    func forums(days: Double) -> CacheListEntry {
        CacheListEntry(name: "forums", lifetime: days * 24 * 60 * 60, copies: term.prefix(1).map { courseId in
            CacheListEntry.Copy(
                id: courseId,
                fetchedAt: { [context] in
                    context.cache.moodleDataFetchedAt(name: MoodleTermForums.cacheName, account: context.account)
                },
                load: { try await load(courseId, feed: \.forums) { await $0.refreshForums() } }
            )
        })
    }

    private func store(of courseId: Int) -> MoodleCourseStore {
        MoodleCourseStore(courseId: courseId, termCourseIds: term.contains(courseId) ? term : [courseId], context: context, api: api)
    }

    private func load<Value>(
        _ courseId: Int, feed: KeyPath<MoodleCourseStore, MoodleFeed<Value>>, refresh: (MoodleCourseStore) async -> Void
    ) async throws {
        let store = store(of: courseId)
        let loading = store[keyPath: feed]
        await withTaskCancellationHandler {
            await refresh(store)
        } onCancel: {
            Task { @MainActor in loading.cancelRefresh() }
        }
        if let failure = loading.failure { throw failure }
    }
}
