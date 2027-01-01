import Foundation

/// NTUST letter-grade points from Appendix Table 1 of the school's student academic grade
/// guidelines: the column for students admitted from academic year 105 on (A+ = 4.3).
/// Transcripts have carried letter grades since academic year 100; the percentage bands
/// below are the same table's percentage ranges, for the odd numeric entry.
///
/// ponytail: students admitted 100–104 had A+ = 4.0. They have long
/// graduated; if one ever shows up, key the table off the student id year.
nonisolated enum NTUSTGradePoints {
    struct Band: Sendable {
        let letter: String
        let points: Double
        let scores: ClosedRange<Int>
    }

    static let bands = [
        Band(letter: "A+", points: 4.3, scores: 90...100),
        Band(letter: "A", points: 4.0, scores: 85...89),
        Band(letter: "A-", points: 3.7, scores: 80...84),
        Band(letter: "B+", points: 3.3, scores: 77...79),
        Band(letter: "B", points: 3.0, scores: 73...76),
        Band(letter: "B-", points: 2.7, scores: 70...72),
        Band(letter: "C+", points: 2.3, scores: 67...69),
        Band(letter: "C", points: 2.0, scores: 63...66),
        Band(letter: "C-", points: 1.7, scores: 60...62),
        Band(letter: "D", points: 1.0, scores: 50...59),
        Band(letter: "E", points: 0.0, scores: 1...49),
        Band(letter: "X", points: 0.0, scores: 0...0),
    ]

    static func points(forGrade raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let grade = (trimmed.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? trimmed).uppercased()
        if let band = bands.first(where: { $0.letter == grade }) { return band.points }
        guard let score = Double(grade) else { return nil }
        return bands.first { score >= Double($0.scores.lowerBound) }?.points ?? 0
    }

    static func gpa(of courses: [CourseGrade]) -> Double? {
        var weighted = 0.0
        var credits = 0.0
        for course in courses {
            guard let grade = course.status == .graded ? course.grade : course.manualGrade?.rawValue,
                  let credit = course.credits, credit > 0, let points = points(forGrade: grade) else { continue }
            weighted += points * credit
            credits += credit
        }
        return credits > 0 ? weighted / credits : nil
    }
}
