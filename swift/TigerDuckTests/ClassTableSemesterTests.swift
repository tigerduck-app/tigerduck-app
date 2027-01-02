import Defaults
import Foundation
import Testing
@testable import TigerDuck

@Suite(.serialized)
@MainActor
struct ClassTableSemesterTests {
    private static let catalogueKey = "semesterCatalog.semesters"

    private static func withCatalogue(_ terms: [String], storedPick: String?, _ body: () -> Void) {
        let defaults = UserDefaults.standard
        let savedTerms = defaults.stringArray(forKey: catalogueKey)
        let savedPick = Defaults[.classTableSelectedSemester]
        defer {
            defaults.set(savedTerms, forKey: catalogueKey)
            Defaults[.classTableSelectedSemester, for: testSignIn] = savedPick
        }
        defaults.set(terms, forKey: catalogueKey)
        Defaults[.classTableSelectedSemester, for: testSignIn] = storedPick
        SchoolTerms.withTerms(byDate: "1151", operation: body)
    }

    private static func publish(_ terms: [String]) {
        UserDefaults.standard.set(terms, forKey: catalogueKey)
    }

    @Test func aNewerTermOnOfferLeavesAnUnpickedTableOnTheCurrentTerm() {
        Self.withCatalogue(["1151", "1142", "1141"], storedPick: nil) {
            let viewModel = ClassTableViewModel()
            #expect(viewModel.currentSemester == "1151")

            Self.publish(["1152", "1151", "1142", "1141"])
            viewModel.reloadFromCache()

            #expect(viewModel.availableSemesters.first == "1152")
            #expect(viewModel.currentSemester == "1151")
            #expect(Defaults[.classTableSelectedSemester] == nil)
        }
    }

    @Test func anUnpickedTableMovesOnWithTheCurrentTerm() {
        Self.withCatalogue(["1152", "1151", "1142"], storedPick: nil) {
            let viewModel = ClassTableViewModel()
            #expect(viewModel.currentSemester == "1151")

            SchoolTerms.$byDateForTesting.withValue("1152") {
                viewModel.reloadFromCache()
            }

            #expect(viewModel.currentSemester == "1152")
        }
    }

    @Test func aPickedTermIsDroppedOnceItIsTheCurrentOne() {
        Self.withCatalogue(["1152", "1151", "1142"], storedPick: "1152") {
            let viewModel = ClassTableViewModel()
            #expect(viewModel.currentSemester == "1152")

            SchoolTerms.$byDateForTesting.withValue("1152") {
                viewModel.reloadFromCache()
            }
            #expect(Defaults[.classTableSelectedSemester] == nil)

            Self.publish(["1161", "1152", "1151"])
            SchoolTerms.$byDateForTesting.withValue("1161") {
                viewModel.reloadFromCache()
            }
            #expect(viewModel.currentSemester == "1161")
        }
    }

    @Test func aCurrentTermMissingFromTheCatalogueTakesItsPlaceInThePicker() {
        Self.withCatalogue(["1142", "1141"], storedPick: nil) {
            #expect(ClassTableViewModel().availableSemesters == ["1151", "1142", "1141"])
        }
    }

    @Test("before its classes begin, the new term's class table opens, with today's classes and homework still the last term's")
    func theTableMovesOnBeforeTheClasses() {
        Self.withCatalogue(["1152", "1151", "1142"], storedPick: nil) {
            SchoolTerms.withTerms(byDate: "1152", ofClasses: "1151") {
                let viewModel = ClassTableViewModel()
                viewModel.assignments = ["1151", "1152", nil].enumerated().map { index, term in
                    SDAssignment(
                        assignmentId: "\(index)", courseNo: "CS1", courseName: "", title: "\(index)", dueDate: nil, semester: term
                    )
                }
                let listed = { viewModel.assignmentsFor(courseNo: "CS1", in: $0).map(\.assignmentId) }

                #expect(viewModel.currentSemester == "1152")
                #expect(viewModel.showsClubs)
                #expect(!viewModel.showsThisWeek && !viewModel.editor.offersIgnoreAssignments)
                #expect(listed("1152") == ["1"])
                #expect(listed("1151") == ["0", "2"])
                viewModel.assignments.remove(at: 1)
                #expect(!viewModel.hasAssignment(for: "CS1"))

                viewModel.pickSemester("1151", for: testSignIn)
                #expect(viewModel.editor.offersIgnoreAssignments && !viewModel.showsClubs)
                viewModel.assignments = [SDAssignment(assignmentId: "0", courseNo: "CS1", courseName: "", title: "", dueDate: nil)]
                #expect(viewModel.hasAssignment(for: "CS1"))
                #expect(Defaults[.classTableSelectedSemester] == "1151")
            }
        }
    }

    @Test("without a catalogue the picker lists the summer term whose classes run beside the regular ones", arguments: [
        ("1142", "114H", ["114H", "1142", "1141", "1132", "1131"]),
        ("1151", "114H", ["1151", "114H", "1142", "1141", "1132"]),
        ("1152", "1151", ["1152", "1151", "1142", "1141"]),
    ])
    func thePickerWithoutACatalogue(byDate: String, ofClasses: String, listed: [String]) {
        Self.withCatalogue([], storedPick: nil) {
            SchoolTerms.withTerms(byDate: byDate, ofClasses: ofClasses) {
                #expect(SchoolTerms.available() == listed)
            }
        }
    }

    @Test func pickingTheCurrentTermKeepsNoPick() {
        Self.withCatalogue(["1152", "1151", "1142"], storedPick: "1142") {
            let viewModel = ClassTableViewModel()

            viewModel.pickSemester("1152", for: testSignIn)
            #expect(Defaults[.classTableSelectedSemester] == "1152")

            viewModel.pickSemester("1151", for: testSignIn)
            #expect(viewModel.currentSemester == "1151")
            #expect(Defaults[.classTableSelectedSemester] == nil)
        }
    }

    @Test func aPickedTermStaysWhenANewerOneIsPublished() {
        Self.withCatalogue(["1151", "1142", "1141"], storedPick: "1142") {
            let viewModel = ClassTableViewModel()
            #expect(viewModel.currentSemester == "1142")

            Self.publish(["1152", "1151", "1142", "1141"])
            viewModel.reloadFromCache()

            #expect(viewModel.availableSemesters.contains("1152"))
            #expect(viewModel.currentSemester == "1142")
        }
    }

    @Test func aClearedPickFollowsTheCurrentTermOnTheNextReload() {
        Self.withCatalogue(["1152", "1151", "1142"], storedPick: "1142") {
            let viewModel = ClassTableViewModel()

            Defaults[.classTableSelectedSemester, for: testSignIn] = nil
            viewModel.reloadFromCache()

            #expect(viewModel.currentSemester == "1151")
        }
    }
}

extension SchoolTerms {
    static func withTerms<Result>(
        byDate: String, ofClasses: String? = nil, operation: () throws -> Result
    ) rethrows -> Result {
        try $byDateForTesting.withValue(byDate) {
            try AcademicCalendar.$cachedForTesting.withValue(.inSession(ofClasses ?? byDate), operation: operation)
        }
    }
}

extension AcademicCalendar {
    static func inSession(_ code: String) -> AcademicCalendar {
        let now = Date()
        let term = SemesterTerm(code: code, start: now.addingTimeInterval(-30 * 86_400), end: now.addingTimeInterval(60 * 86_400))
        return AcademicCalendar(revision: 0, terms: [term], holidays: [])
    }
}
