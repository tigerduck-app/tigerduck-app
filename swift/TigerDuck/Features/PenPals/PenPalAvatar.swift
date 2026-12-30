import SwiftUI

struct PenPalAvatar: View {
    let name: String?
    let studentId: String
    let moodleUserId: Int?
    var size: CGFloat = 44
    var opensPicture = false

    @Environment(PenPalPictures.self) private var pictures: PenPalPictures?

    var body: some View {
        let userId = pictures?.userId(moodleUserId, studentId: studentId)
        let picture = pictures?.picture(of: userId)
        Group {
            if opensPicture {
                PersonPictureButton(name: name, studentId: studentId, size: size, picture: picture) {
                    await pictures?.preview(of: userId, studentId: studentId, name: name ?? studentId)
                }
            } else {
                PersonAvatar(name: name, studentId: studentId, size: size, picture: picture)
            }
        }
        .task(id: userId) { await pictures?.load(userId, studentId: studentId) }
    }
}

extension PenPalAvatar {
    init(_ student: PenPalRequestStore.Student, size: CGFloat = 44) {
        self.init(name: student.name, studentId: student.studentId, moodleUserId: student.moodleUserId, size: size)
    }
}
