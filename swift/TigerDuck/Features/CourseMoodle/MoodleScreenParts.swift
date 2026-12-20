import SwiftUI

struct MoodleFirstLoadView: View {
    let failure: (any Error)?
    var layout: LoadingSkeleton.Layout = .rows()
    var inset = TigerDuckTheme.Spacing.lg
    let retry: () async -> Void

    @Environment(AppEnvironment.self) private var app: AppEnvironment?
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 36

    var body: some View {
        Group {
            if let failure {
                VStack(spacing: TigerDuckTheme.Spacing.md) {
                    Image(systemName: Self.isNetworkError(failure) ? "wifi.slash" : "exclamationmark.triangle")
                        .font(.system(size: iconSize))
                        .foregroundStyle(Color.schoolOrange)
                        .accessibilityHidden(true)
                    Text(Self.message(for: failure))
                        .font(TigerDuckTheme.Typography.body)
                        .foregroundStyle(Color.textPrimary)
                        .multilineTextAlignment(.center)
                    Button(String(localized: "action_retry")) {
                        Task { await retry() }
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.horizontal, TigerDuckTheme.Spacing.xl)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 60)
            } else {
                LoadingSkeleton(
                    layout: layout, policy: app?.preferences.visualStylePolicy ?? VisualStylePolicy(preset: .default), inset: inset
                )
                    .padding(.vertical, TigerDuckTheme.Spacing.xs)
            }
        }
    }

    static func isNetworkError(_ error: any Error) -> Bool { MoodleFailure.isNetworkError(error) }

    static func message(for error: any Error) -> String { MoodleFailure.message(for: error) }
}

struct MoodleOpenCapsule: View {
    let page: MoodlePage
    var willOpen: () -> Void = {}

    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            willOpen()
            Task { await openURL(page) }
        } label: {
            Label(String(localized: "action_open_in_moodle"), systemImage: "arrow.up.right.square")
                .font(.callout.bold())
                .foregroundStyle(.white)
                .padding(.horizontal, TigerDuckTheme.Spacing.lg)
                .padding(.vertical, TigerDuckTheme.Spacing.md)
                .background(.tint, in: Capsule())
                .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
        }
        .buttonStyle(.plain)
    }
}

/// A Moodle user as the app names them. NTUST's Moodle spells a full name "student ID @ name",
/// or "name student ID@" in some users' display order; any other full name is the name whole.
/// The backend stores names by the same rule:
/// https://github.com/tigerduck-app/tigerduck-backend/blob/main/server/auth/moodle.py
nonisolated enum MoodlePersonName {
    static func displayName(_ fullName: String) -> String {
        let trimmed = fullName.trimmingCharacters(in: .whitespacesAndNewlines)
        return parts(of: trimmed)?.name ?? trimmed
    }

    /// The student ID in the full name, for a user whose `idnumber` Moodle leaves out.
    static func studentId(_ fullName: String) -> String? {
        guard let at = fullName.firstIndex(of: "@") else { return nil }
        let id = parts(of: fullName)?.id ?? fullName[..<at].trimmingCharacters(in: .whitespacesAndNewlines)
        return id.isEmpty ? nil : id
    }

    private static func parts(of fullName: String) -> (id: String, name: String)? {
        guard let at = fullName.firstIndex(of: "@") else { return nil }
        let before = fullName[..<at].trimmingCharacters(in: .whitespacesAndNewlines)
        let after = fullName[fullName.index(after: at)...].trimmingCharacters(in: .whitespacesAndNewlines)
        if !after.isEmpty { return (before, after) }
        // A student ID has digits, so a name that only ends in `@` stays whole.
        guard let space = before.lastIndex(where: \.isWhitespace) else { return nil }
        let id = String(before[before.index(after: space)...])
        let name = before[..<space].trimmingCharacters(in: .whitespacesAndNewlines)
        return id.contains(where: \.isNumber) && !name.isEmpty ? (id, name) : nil
    }
}

struct MoodleAvatar: View {
    let name: String
    let size: CGFloat
    var picture: CGImage?

    var body: some View {
        Group {
            if let picture {
                Image(decorative: picture, scale: 1)
                    .resizable()
                    .scaledToFill()
            } else {
                Circle()
                    .fill(Color.textSecondary.opacity(0.25))
                    .overlay {
                        Text(name.first.map { String($0) } ?? "")
                            .font(.system(size: size * 0.5, weight: .semibold))
                            .foregroundStyle(Color.textPrimary)
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}
