import Foundation
import TigerDuckCore

extension DemoFixture.Course {
    func course(in language: DemoLanguage, semester: String, onMoodle: Bool) -> SDCourse {
        let byWeekday = (schedule ?? [:]).compactMap { key, periods in Int(key).map { ($0, periods) } }
        return SDCourse(
            courseNo: courseNo, courseName: name.text(in: language), instructor: instructor?.text(in: language) ?? "",
            credits: credits ?? 0, classroom: classroom ?? "",
            schedule: Dictionary(byWeekday, uniquingKeysWith: { first, _ in first }),
            moodleIdNumber: onMoodle ? semester + courseNo : nil, semester: semester, classroomMap: classroomMap ?? [:]
        )
    }

    var pickedHex: UInt32? {
        guard let colorHex, colorHex.hasPrefix("#") else { return nil }
        return UInt32(colorHex.dropFirst(), radix: 16)
    }
}

extension DemoFixture.Assignment {
    func assignment(in language: DemoLanguage) -> SDAssignment? {
        guard let dueDate = DemoTime.date(due) else { return nil }
        return SDAssignment(
            assignmentId: id, courseNo: courseNo, courseName: courseName?.text(in: language) ?? "",
            title: title.text(in: language), dueDate: dueDate, isCompleted: completed ?? false
        )
    }
}

extension DemoFixture.PenPal {
    static let id = UUID(uuidString: "DE300000-0000-4000-8000-00000000DE30") ?? UUID()

    func person(in language: DemoLanguage, semester: String, now: Date) -> ImportedPerson {
        let courses = (courses ?? []).filter { CourseSelectionService.isCourseNo(Substring($0.courseNo)) }
        let allows = PenPalAPI.Allows(latestClassTable: true, pastClassTables: true, clubs: true, assignments: true)
        var record = ImportedPerson.PenPal(name: name.text(in: language), pairedAt: now, allowsMe: allows, iAllow: allows)
        record.listed = PenPalAPI.Versions(classTable: "demo", clubs: "demo", assignments: "demo")
        record.clubs = (clubs ?? []).map { PenPalAPI.Clubs.Club(id: $0.id, color: $0.colorHex) }
        record.colors = [semester: Dictionary(courses.compactMap { course in course.colorHex.map { (course.courseNo, $0) } }) { first, _ in first }]
        var person = ImportedPerson(
            id: Self.id, studentId: studentId, nickname: "", importedAt: now, sharedAt: nil,
            terms: [ImportedPerson.Term(
                semester: semester, courseNos: courses.map(\.courseNo),
                courses: courses.map { $0.course(in: language, semester: semester, onMoodle: false) }
            )],
            penPal: record
        )
        person.nickname = person.defaultNickname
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
    private static let receivedId = UUID(uuidString: "DE300000-0000-4000-8000-00000000DE31") ?? UUID()

    func requests(in language: DemoLanguage, now: Date) -> PenPalAPI.Requests {
        PenPalAPI.Requests(
            received: [.init(
                id: Self.receivedId, student: .init(studentId: received.studentId, name: received.name.text(in: language)),
                receivedAt: now.addingTimeInterval(-3600), withdrawn: false
            )],
            sent: [.init(student: .init(studentId: sentTo, name: nil), sentAt: now.addingTimeInterval(-86_400))]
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

extension DemoFixture.Scores {
    /// Earned credits are those of every listed course, and enrolled ones those of the current term.
    func report(in language: DemoLanguage, currentTerm: String, enrolledCredits: Double) -> ScoreReport? {
        guard let current = AcademicTerm(code: currentTerm) else { return nil }
        let placed = (terms ?? []).map { term in
            (term, (0..<term.termsAgo).reduce(current) { later, _ in later.previousRegular }.code)
        }
        let rankings = placed.compactMap { term, code in
            term.semester.map { SemesterRanking(term: code, semester: $0.stats, cumulative: (term.cumulative ?? $0).stats) }
        }
        let courses = placed.flatMap { term, code in
            (term.courses ?? []).enumerated().map { index, course in
                CourseGrade(
                    index: index + 1, term: code, code: course.code, name: course.name.text(in: language),
                    credits: course.credits, creditType: .normal, grade: course.grade,
                    status: course.status.flatMap(GradeStatus.init(rawValue:)) ?? .graded, remark: "",
                    geDimension: nil, distanceLearning: false
                )
            }
        }
        let earned = courses.compactMap(\.credits).reduce(0, +)
        func inPerson(_ credits: Double) -> CreditBreakdown { CreditBreakdown(inPerson: credits, distance: 0, total: credits) }
        return ScoreReport(
            student: student?.text(in: language) ?? "", currentTerm: currentTerm, rankings: rankings, courses: courses,
            creditSummary: CreditSummary(
                earned: inPerson(earned), enrolled: inPerson(enrolledCredits), total: inPerson(earned + enrolledCredits)
            )
        )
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
