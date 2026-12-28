import Defaults
import Foundation
import Testing
@testable import TigerDuck

// In this suite because `SSOServerStub` is shared and the suite's tests reset it; serialized with
// them, the queued answers stay.
extension SSOServiceLoginTests {
    private static let departmentRoot = URL.knownGood("https://cour01.ntust.edu.tw/StudentDoubleMajor/")
    private static let studentInfo = URL.knownGood(
        "https://cour01.ntust.edu.tw/StudentDoubleMajor/Announcement/QueryStudentInfo"
    )

    private static func info(studentId: String = "B00000000", department: String = "資訊工程系 ") -> String {
        #"{"serverModel":"{\"StudentId\":\"\#(studentId)\",\"Department\":\"\#(department)\",\"Email\":null}","serverMessage":"\"\""}"#
    }

    private func department(answering answer: SSOServerStub.Answer) async throws -> String? {
        SSOServerStub.reset()
        SSOServerStub.enqueue(.page(Self.servicePage), for: Self.departmentRoot)
        SSOServerStub.enqueue(answer, for: Self.studentInfo)
        return try await StudentDepartmentService.fetch(
            studentId: "b00000000", session: SSOServerStub.session(), for: testSignIn
        )
    }

    @Test("the department is the one the school names for this student, asked for on the live session")
    func departmentOnTheLiveSession() async throws {
        #expect(try await department(answering: .page(Self.info())) == "資訊工程系")
        #expect(SSOServerStub.requests.map(\.method) == ["GET", "POST"])
        #expect(posts.map(\.body) == ["{}"])
    }

    @Test("an answer that names no department, or is a page, gives none")
    func noDepartmentNamed() async throws {
        #expect(try await department(answering: .page(Self.info(department: ""))) == nil)
        #expect(try await department(answering: .page(Pages.maintenance)) == nil)
    }

    @Test("another student's answer and a server failure are errors")
    func departmentErrors() async {
        await #expect(throws: CourseServiceError.self) {
            _ = try await department(answering: .page(Self.info(studentId: "B00000001")))
        }
        await #expect(throws: SchoolServerError.self) {
            _ = try await department(answering: .page(Pages.maintenance, status: 503))
        }
    }

    @Test("a sign-in page in its answer is a refusal, sent no password")
    func departmentRefused() async throws {
        SSOServerStub.reset()
        Self.enqueueSignInForm(for: Self.departmentRoot)

        let name = try await StudentDepartmentService.fetch(
            studentId: "B00000000", session: SSOServerStub.session(), for: testSignIn
        )

        #expect(name == nil)
        #expect(posts.isEmpty)
    }

    @Test("nothing is asked for a student who signed out while the read waited")
    func departmentAfterASignOut() async {
        SSOServerStub.reset()
        let signIns = SignInSeries()
        let old = signIns.currentSignIn
        signIns.end()

        await #expect(throws: CancellationError.self) {
            _ = try await StudentDepartmentService.fetch(studentId: "B00000000", session: SSOServerStub.session(), for: old)
        }
        #expect(SSOServerStub.requests.isEmpty)
    }
}
