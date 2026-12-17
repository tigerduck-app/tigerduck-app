import Defaults
import Foundation

enum SchoolAccountKeys: AccountScoped {
    static func forgetAccount(in storage: AccountStorage) {
        Defaults.reset(.schoolDataSyncedAt, .classTableSelectedSemester, .emptyClassroomBuilding)
        SyncProgress.forget()
    }

    static func noteSchoolDataSynced(for signIn: SignIn) {
        Defaults[.schoolDataSyncedAt, for: signIn] = Date()
    }

    /// A pick of the current term is not kept, so the class table moves on with the current term.
    static func pickSemester(_ semester: String, for signIn: SignIn) {
        Defaults[.classTableSelectedSemester, for: signIn] = semester == SchoolTerms.confirmedCurrent ? nil : semester
    }

    static func pickEmptyClassroomBuilding(_ building: String?, for signIn: SignIn) {
        Defaults[.emptyClassroomBuilding, for: signIn] = building
    }
}
