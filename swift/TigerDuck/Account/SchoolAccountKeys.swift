import Defaults
import Foundation

enum SchoolAccountKeys: AccountScoped {
    static func forgetAccount(in storage: AccountStorage) {
        Defaults.reset(.schoolDataSyncedAt, .schoolDepartment, .classTableSelectedSemester, .emptyClassroomBuilding, .manualGrades)
        SyncProgress.forget()
    }

    static func noteSchoolDataSynced(for signIn: SignIn) {
        Defaults[.schoolDataSyncedAt, for: signIn] = Date()
    }

    /// An answer that names no department keeps the one named before.
    static func noteDepartment(_ name: String?, checkedAt: Date, for signIn: SignIn) {
        Defaults[.schoolDepartment, for: signIn] = SchoolDepartment(
            name: name ?? Defaults[.schoolDepartment]?.name, checkedAt: checkedAt, isConfirmed: name != nil
        )
    }

    /// A pick of the current term is not kept, so the class table moves on with the current term.
    static func pickSemester(_ semester: String, for signIn: SignIn) {
        Defaults[.classTableSelectedSemester, for: signIn] = semester == SchoolTerms.confirmedCurrent ? nil : semester
    }

    static func pickGrade(_ grade: ManualGrade?, for course: CourseGrade, signIn: SignIn) {
        Defaults[.manualGrades, for: signIn][course.manualGradeKey] = grade?.rawValue
    }

    static func pickEmptyClassroomBuilding(_ building: String?, for signIn: SignIn) {
        Defaults[.emptyClassroomBuilding, for: signIn] = building
    }
}
