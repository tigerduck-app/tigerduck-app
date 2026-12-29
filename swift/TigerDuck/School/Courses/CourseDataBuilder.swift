import Foundation

enum CourseDataBuilder {
    nonisolated static func fallbackCourseData(
        courseNo: String,
        moodle: MoodleEnrolledCourse?,
        grade: CourseGrade?
    ) -> CourseData? {
        if let moodle {
            return CourseData(
                courseNo: courseNo,
                courseName: moodle.fullname,
                instructor: "",
                credits: grade?.credits ?? 0,
                classroom: "",
                enrolledCount: 0,
                maxCount: 0,
                schedule: [:],
                moodleIdNumber: moodle.idnumber,
                classroomMap: [:],
                dimension: "",
                allYear: "",
                requireOption: ""
            )
        }
        if let grade {
            return CourseData(
                courseNo: courseNo,
                courseName: grade.name,
                instructor: "",
                credits: grade.credits ?? 0,
                classroom: "",
                enrolledCount: 0,
                maxCount: 0,
                schedule: [:],
                moodleIdNumber: nil,
                classroomMap: [:],
                dimension: "",
                allYear: "",
                requireOption: ""
            )
        }
        return nil
    }

    nonisolated static func buildSDCourse(
        from results: [CourseSearchResult],
        semester: String,
        fallbackMoodleIdNumber: String?,
        rooms: [String: String] = [:]
    ) -> SDCourse {
        let first = results[0]

        var mergedSchedule: [Int: [String]] = [:]
        var classroomMap: [String: String] = [:]
        var allClassrooms: [String] = []
        var seenClassrooms = Set<String>()
        let withoutRepeats = { (room: String) in
            var seen = Set<String>()
            return SDCourse.splitRoom(room).filter { seen.insert($0).inserted }.joined(separator: ", ")
        }

        for row in results {
            let partial = CourseLookupService.parseNodeToSchedule(row.Node)
            let room = withoutRepeats(row.ClassRoomNo ?? "")
            var rowRooms = partial.isEmpty ? [room] : []

            for (day, periods) in partial.sorted(by: { $0.key < $1.key }) {
                mergedSchedule[day, default: []].append(contentsOf: periods)
                for period in periods {
                    let slot = "\(day)-\(period)"
                    let slotRoom = rooms[slot].map(withoutRepeats) ?? room
                    if !slotRoom.isEmpty { classroomMap[slot] = slotRoom }
                    rowRooms.append(slotRoom)
                }
            }

            for part in rowRooms.flatMap(SDCourse.splitRoom) where !seenClassrooms.contains(part) {
                seenClassrooms.insert(part)
                allClassrooms.append(part)
            }
        }

        return SDCourse(
            courseNo: first.CourseNo,
            courseName: first.CourseName,
            instructor: results.map(\.CourseTeacher).first { !$0.isEmpty } ?? "",
            credits: Double(first.CreditPoint) ?? 0,
            classroom: allClassrooms.joined(separator: ", "),
            enrolledCount: first.ChooseStudent ?? 0,
            maxCount: Int(first.Restrict2 ?? "0") ?? 0,
            schedule: mergedSchedule,
            moodleIdNumber: fallbackMoodleIdNumber ?? "\(first.Semester)\(first.CourseNo)",
            semester: semester,
            classroomMap: classroomMap,
            dimension: results.compactMap(\.Dimension).first { !$0.isEmpty } ?? "",
            allYear: results.compactMap(\.AllYear).first { !$0.isEmpty } ?? "",
            requireOption: results.compactMap(\.RequireOption).first { !$0.isEmpty } ?? ""
        )
    }
}
