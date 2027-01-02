import Foundation
import TigerDuckCore

extension DemoFixture.Course {
    func course(in language: DemoLanguage, semester: String, onMoodle: Bool) -> SDCourse {
        let byWeekday = (schedule ?? [:]).compactMap { key, periods in Int(key).map { ($0, periods) } }
        return SDCourse(
            courseNo: courseNo, courseName: name.text(in: language), instructor: instructor?.text(in: language) ?? "",
            credits: credits ?? 0, classroom: classroom ?? "", enrolledCount: students ?? 0, maxCount: capacity ?? 0,
            schedule: Dictionary(byWeekday, uniquingKeysWith: { first, _ in first }),
            moodleIdNumber: onMoodle ? semester + courseNo : nil, semester: semester, classroomMap: classroomMap ?? [:],
            dimension: dimension ?? "", allYear: allYear ?? "", requireOption: requireOption ?? ""
        )
    }

    var pickedHex: UInt32? {
        guard let colorHex, colorHex.hasPrefix("#") else { return nil }
        return UInt32(colorHex.dropFirst(), radix: 16)
    }
}

extension DemoFixture.Assignment {
    func assignment(in language: DemoLanguage, on moodle: DemoMoodleCourses? = nil) -> SDAssignment? {
        guard let dueDate = DemoTime.date(due) else { return nil }
        let isCompleted = completed ?? false
        let onMoodle = Int(id).flatMap { moodle?.assignment($0) }
        return SDAssignment(
            assignmentId: id, courseNo: courseNo, courseName: courseName?.text(in: language) ?? "",
            title: title.text(in: language), dueDate: dueDate, isCompleted: isCompleted,
            moodleUrl: onMoodle.map { SDAssignment.moodleUrl(cmId: $0.cmid) },
            submittedAt: isCompleted ? onMoodle?.submission?.modified : nil
        )
    }
}

private extension UUID {
    init(demo kind: String, studentId: String) {
        self = UUID(uuidString: "\(kind)-0000-4000-8000-0000\(studentId.suffix(8))") ?? UUID()
    }
}

extension DemoFixture.PenPal {
    var id: UUID { UUID(demo: "DE300000", studentId: studentId) }

    func person(in language: DemoLanguage, semesters: [String], now: Date) -> ImportedPerson {
        let shared = courses ?? []
        let all = PenPalAPI.Allows(latestClassTable: true, pastClassTables: true, clubs: true, assignments: true)
        var record = ImportedPerson.PenPal(
            name: name.text(in: language), pairedAt: DemoTime.date(pairedAt) ?? now, allowsMe: allowsMe ?? all, iAllow: iAllow ?? all
        )
        record.pairedByMe = pairedByMe
        record.paused = pausedBy != nil
        record.pausedBy = pausedBy
        record.listed = PenPalAPI.Versions(classTable: "demo", clubs: "demo", assignments: "demo")
        record.clubs = (clubs ?? []).map { PenPalAPI.Clubs.Club(id: $0.id, color: $0.colorHex) }
        let colors = Dictionary(shared.compactMap { course in course.colorHex.map { (course.courseNo, $0) } }) { first, _ in first }
        record.colors = Dictionary(uniqueKeysWithValues: semesters.map { ($0, colors) })
        var person = ImportedPerson(
            id: id, studentId: studentId, nickname: "", importedAt: now, sharedAt: nil,
            terms: courses == nil ? [] : semesters.map { semester in
                ImportedPerson.Term(
                    semester: semester, courseNos: shared.map(\.courseNo),
                    courses: shared.map { $0.course(in: language, semester: semester, onMoodle: false) }
                )
            },
            placement: placement.flatMap(ImportedPerson.Placement.init) ?? .rotation, penPal: record
        )
        person.nickname = nickname?.text(in: language) ?? person.defaultNickname
        return person
    }

    func shared(in language: DemoLanguage, semester: String) -> [PenPalAPI.Assignment] {
        (assignments ?? []).map {
            PenPalAPI.Assignment(
                id: $0.id, semester: semester, courseNo: $0.courseNo, title: $0.title.text(in: language), dueAt: DemoTime.date($0.due),
                cutoffAt: nil, description: $0.description?.text(in: language) ?? "", done: false
            )
        }
    }
}

extension DemoFixture.PenPalRequests {
    func requests(in language: DemoLanguage) -> PenPalAPI.Requests {
        let student = { (request: Request) in
            PenPalAPI.Student(studentId: request.studentId, name: request.name?.text(in: language))
        }
        return PenPalAPI.Requests(
            received: received.compactMap { request in
                DemoTime.date(request.date).map {
                    .init(
                        id: UUID(demo: "DE310000", studentId: request.studentId), student: student(request), receivedAt: $0,
                        withdrawn: request.withdrawn ?? false
                    )
                }
            },
            sent: sent.compactMap { request in DemoTime.date(request.date).map { .init(student: student(request), sentAt: $0) } }
        )
    }
}

extension DemoFixture.CalendarEntry {
    func event(index: Int) -> SDCalendarEvent? {
        guard let date = DemoTime.date(self.date) else { return nil }
        return SDCalendarEvent(
            eventId: id ?? "demo-calendar-\(index)", title: title, date: date,
            source: source.flatMap(EventSource.init(rawValue:)) ?? .school
        )
    }
}

extension DemoFixture.CourseChange {
    func row(from today: Date) -> CourseChangesDTO.Row {
        let day = ClassTableViewModel.nextDate(onWeekday: weekday, from: today)
        return CourseChangesDTO.Row(
            id: id, course_no: courseNo, kind: kind, periods: periods, class_days: [TaipeiTime.dayKey(for: day)],
            room: room, start: start, end: end, note_zh: note?.text(in: .zh), note_en: note?.text(in: .en)
        )
    }
}

extension AcademicTerm {
    func regular(termsAgo: Int) -> AcademicTerm { (0..<termsAgo).reduce(self) { later, _ in later.previousRegular } }
}

extension DemoFixture.Scores {
    /// As the school counts them, a grade of the current term leaves its credits under enrolled.
    func report(in language: DemoLanguage, currentTerm: String, enrolledCredits: Double) -> ScoreReport? {
        guard let current = AcademicTerm(code: currentTerm) else { return nil }
        let placed = (terms ?? []).map { ($0, current.regular(termsAgo: $0.termsAgo).code) }
        let rankings = placed.compactMap { term, code in
            term.semester.map { SemesterRanking(term: code, semester: $0.stats, cumulative: (term.cumulative ?? $0).stats) }
        }
        let courses = placed.flatMap { term, code in
            (term.courses ?? []).enumerated().map { index, course in
                CourseGrade(
                    index: index + 1, term: code, code: course.code, name: course.name.text(in: language),
                    credits: course.credits, creditType: course.creditType.flatMap(CreditType.init) ?? .normal, grade: course.grade,
                    status: course.status.flatMap(GradeStatus.init(rawValue:)) ?? .graded, remark: course.remark ?? "",
                    geDimension: course.dimension, distanceLearning: course.distanceLearning ?? false, manualGrade: course.manualGrade
                )
            }
        }
        let earned = courses
            .filter { $0.term != current.code && [.graded, .passed, .exempted].contains($0.status) && !$0.isUnearned }
        let distance = earned.filter(\.distanceLearning).compactMap(\.credits).reduce(0, +)
        let inPerson = earned.compactMap(\.credits).reduce(0, +) - distance
        func breakdown(_ inPerson: Double, distance: Double = 0) -> CreditBreakdown {
            CreditBreakdown(inPerson: inPerson, distance: distance, total: inPerson + distance)
        }
        return ScoreReport(
            student: student?.text(in: language) ?? "", currentTerm: currentTerm, rankings: rankings, courses: courses,
            creditSummary: CreditSummary(
                earned: breakdown(inPerson, distance: distance), enrolled: breakdown(enrolledCredits),
                total: breakdown(inPerson + enrolledCredits, distance: distance)
            )
        )
    }

    func inboxItems(of report: ScoreReport) -> [InboxItem] {
        let given = (terms ?? []).first { $0.termsAgo == 0 }?.courses ?? []
        return given.compactMap { course in
            guard let date = DemoTime.date(course.gradedAt),
                  let grade = report.courses.first(where: { $0.term == report.currentTerm && $0.code == course.code }) else { return nil }
            return InboxItem(grade, date: date)
        }
    }
}

extension DemoFixture.Club {
    func card(in language: DemoLanguage) -> ClubCard {
        ClubCard(
            id: id, name: name.text(in: .zh), enName: name.text(in: .en), attribute: attribute,
            tagline: tagline?.text(in: language)
        )
    }

    /// `start` and `end` are `HH:mm`, and the feed's times `HH:mm:ss`.
    func activities(in language: DemoLanguage, from today: Date) -> [ClubActivity] {
        (activities ?? []).map { activity in
            let day = TaipeiTime.dayKey(for: ClassTableViewModel.nextDate(onWeekday: activity.weekday, from: today))
            return ClubActivity(
                id: activity.id, name: activity.name.text(in: language), clubID: id, clubName: name.text(in: .zh),
                date: day, endDate: day, startTime: activity.start + ":00", endTime: activity.end + ":00",
                location: activity.location?.text(in: language) ?? "", kind: activity.type ?? .meeting,
                content: activity.content?.text(in: language) ?? ""
            )
        }
    }
}

private extension DemoFixture.Scores.Rank {
    var stats: RankingStats { RankingStats(classRank: classRank, deptRank: deptRank, gpa: gpa) }
}

extension DemoFixture.Bulletin {
    func detail(index: Int) -> BulletinAPI.BulletinDetail {
        let id = self.id ?? index + 1
        return BulletinAPI.BulletinDetail(
            id: id, externalId: "demo-\(id)", title: title, titleClean: nil, canonicalOrg: org, contentTags: tags ?? [],
            importance: nil, summary: summary, sourceUrl: sourceUrl ?? "", postedAt: DemoTime.date(postedAt),
            isDeleted: false, bodyClean: nil, bodyMd: summary, rawPublisher: org
        )
    }
}
