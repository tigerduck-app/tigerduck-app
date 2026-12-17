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
        AcademicCalendar.$cachedForTesting.withValue(.inSession("1151"), operation: body)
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

            AcademicCalendar.$cachedForTesting.withValue(.inSession("1152")) {
                viewModel.reloadFromCache()
            }

            #expect(viewModel.currentSemester == "1152")
        }
    }

    @Test func aPickedTermIsDroppedOnceItIsInSession() {
        Self.withCatalogue(["1152", "1151", "1142"], storedPick: "1152") {
            let viewModel = ClassTableViewModel()
            #expect(viewModel.currentSemester == "1152")

            AcademicCalendar.$cachedForTesting.withValue(.inSession("1152")) {
                viewModel.reloadFromCache()
            }
            #expect(Defaults[.classTableSelectedSemester] == nil)

            Self.publish(["1161", "1152", "1151"])
            AcademicCalendar.$cachedForTesting.withValue(.inSession("1161")) {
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

    @Test func aPickIsKeptWhileOnlyTheMonthEstimateNamesTheTerm() {
        Self.withCatalogue(["1152", "1151", "1142"], storedPick: nil) {
            AcademicCalendar.$cachedForTesting.withValue(.empty) {
                let estimated = SchoolTerms.current
                let viewModel = ClassTableViewModel()
                #expect(viewModel.currentSemester == estimated)

                viewModel.pickSemester(estimated, for: testSignIn)
                #expect(Defaults[.classTableSelectedSemester] == estimated)

                viewModel.reloadFromCache()
                #expect(Defaults[.classTableSelectedSemester] == estimated)
            }
        }
    }

    @Test func aPickIsKeptWhileNoTermInTheCalendarHasBegun() {
        let start = Date().addingTimeInterval(7 * 86_400)
        let upcoming = AcademicCalendar(revision: 0, terms: [
            SemesterTerm(code: "1152", start: start, end: start.addingTimeInterval(120 * 86_400)),
        ], holidays: [])
        Self.withCatalogue(["1152", "1151", "1142"], storedPick: nil) {
            AcademicCalendar.$cachedForTesting.withValue(upcoming) {
                let viewModel = ClassTableViewModel()

                viewModel.pickSemester("1152", for: testSignIn)
                #expect(Defaults[.classTableSelectedSemester] == "1152")

                viewModel.reloadFromCache()
                #expect(Defaults[.classTableSelectedSemester] == "1152")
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

extension AcademicCalendar {
    static func inSession(_ code: String) -> AcademicCalendar {
        let now = Date()
        let term = SemesterTerm(code: code, start: now.addingTimeInterval(-30 * 86_400), end: now.addingTimeInterval(60 * 86_400))
        return AcademicCalendar(revision: 0, terms: [term], holidays: [])
    }
}
