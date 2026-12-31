import QuickLook
import SwiftUI

/// A person's avatar, which opens the picture they uploaded full screen.
struct PersonPictureButton: View {
    let name: String?
    let studentId: String?
    let size: CGFloat
    let picture: CGImage?
    let largePicture: () async -> URL?

    @State private var opened: URL?
    @State private var isOpening = false

    var body: some View {
        let avatar = PersonAvatar(name: name, studentId: studentId, size: size, picture: picture)
        Group {
            if picture != nil {
                Button(action: open) {
                    avatar.overlay { if isOpening { ProgressView() } }
                }
                .buttonStyle(.plain)
                .disabled(isOpening)
                .accessibilityLabel(String(localized: "course_member_profile_picture"))
            } else {
                avatar
            }
        }
        .quickLookPreview($opened)
    }

    private func open() {
        opened = nil
        isOpening = true
        Task {
            opened = await largePicture()
            isOpening = false
        }
    }
}
