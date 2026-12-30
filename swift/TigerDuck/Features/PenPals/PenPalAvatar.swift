import SwiftUI

struct PenPalAvatar: View {
    let name: String?
    let studentId: String
    let moodleUserId: Int?
    var size: CGFloat = 44

    @Environment(PenPalPictures.self) private var pictures: PenPalPictures?

    var body: some View {
        let userId = pictures?.userId(moodleUserId, studentId: studentId)
        PersonAvatar(name: name, size: size, picture: pictures?.picture(of: userId))
            .task(id: userId) { await pictures?.load(userId, studentId: studentId) }
    }
}

extension PenPalAvatar {
    init(_ student: PenPalRequestStore.Student, size: CGFloat = 44) {
        self.init(name: student.name, studentId: student.studentId, moodleUserId: student.moodleUserId, size: size)
    }
}
