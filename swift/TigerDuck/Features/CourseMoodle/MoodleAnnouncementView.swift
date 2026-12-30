import SwiftUI

struct MoodleAnnouncementView: View {
    let store: MoodleCourseStore
    let discussion: MoodleDiscussion
    let open: (MoodleCourseRoute) -> Void

    @Environment(AppEnvironment.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var didOpen = false
    @State private var files = MoodleFileOpener()

    var body: some View {
        MoodleArticleView(
            markdown: MoodleText.markdown(fromHTML: discussion.message),
            page: .discussion(discussion.id),
            files: files
        ) {
            authorRow
            Text(discussion.title)
                .font(TigerDuckTheme.Typography.title)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHeading(.h1)
        } footer: {
            if !discussion.attachments.isEmpty {
                attachments
            }
        }
        .task {
            guard !didOpen else { return }
            didOpen = true
            store.open(discussion)
            InboxStore.shared.setRead(true, for: app.authService.session.currentSignIn) {
                $0.content == .announcement(discussionId: discussion.id)
            }
        }
        .moodleFilePresentation(files)
    }

    private var authorRow: some View {
        HStack(spacing: TigerDuckTheme.Spacing.sm) {
            if let name = discussion.authorName.map(MoodlePersonName.displayName), !name.isEmpty {
                let member = store.member(discussion.authorId)
                PersonAvatar(
                    name: name, studentId: discussion.authorName.flatMap(MoodlePersonName.studentId), size: 24,
                    picture: member?.pictureURL.flatMap { store.pictures[$0] }
                )
                    .task(id: member?.pictureURL) {
                        if let member { await store.loadPicture(of: member) }
                    }
                if let member {
                    Button {
                        files.forgetPendingOpen()
                        open(.member(member))
                    } label: { authorName(name) }
                        .buttonStyle(.plain)
                } else {
                    authorName(name)
                }
            }
            Spacer(minLength: 0)
            Text(discussion.created.fullDateTimeString)
                .accessibilityLabel(discussion.created.spokenDateTime)
                .font(TigerDuckTheme.Typography.caption)
                .monospacedDigit()
                .foregroundStyle(Color.textSecondary)
                .fixedSize()
        }
    }

    private func authorName(_ name: String) -> some View {
        Text(name)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.tint)
            .lineLimit(1)
    }

    private var attachments: some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.md) {
            Text(String(localized: "school_mail_attachments"))
                .font(TigerDuckTheme.Typography.headline)
                .foregroundStyle(Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            let owner = MoodleFileOwner.post(discussion.postId)
            let refs = discussion.attachments.map { MoodleFileRef(file: $0, owner: owner) }
            VStack(spacing: 0) {
                ForEach(Array(refs.enumerated()), id: \.offset) { index, ref in
                    if index > 0 {
                        Divider().padding(.leading, MoodleFileRow.textInset)
                    }
                    MoodleFileRow(
                        title: ref.file.name,
                        file: ref.file,
                        state: store.downloadState(of: ref.file, in: owner),
                        tap: { files.tap(ref, among: refs, store: store) },
                        share: { files.share(ref, store: store) },
                        openInMoodle: {
                            files.forgetPendingOpen()
                            Task { await openURL(MoodlePage.discussion(discussion.id)) }
                        },
                        removeDownload: { store.removeDownload(of: ref.file, in: owner) }
                    )
                }
            }
            .presetCard(policy: app.preferences.visualStylePolicy)
        }
        .padding(.top, TigerDuckTheme.Spacing.sm)
    }
}
