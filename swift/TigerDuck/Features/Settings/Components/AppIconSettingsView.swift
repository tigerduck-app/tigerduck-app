import Defaults
import SwiftUI

struct AppIconSettingsView: View {
    var host: any AlternateIconHost = UIApplication.shared
    @Default(.appIcon) private var choice
    @Default(.defaultAppIcon) private var defaultIcon
    @State private var isChanging = false
    @Environment(SettingsJump.self) private var jump: SettingsJump?
    @Environment(\.settingsScroll) private var scroll

    static let columnCount = 3
    static let iconSize: CGFloat = 76
    private static let ringWidth: CGFloat = 3
    private static let ringGap: CGFloat = 4
    private static let mainRows = rows(of: AppIcon.mainChoices)
    private static let otherRows = rows(of: AppIcon.otherChoices)

    var body: some View {
        List {
            Section { grid(Self.mainRows) }
            Section("settings_app_icon_section_other") { grid(Self.otherRows) }
        }
        .navigationTitle(SettingsRow.appIcon.label)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: jump?.flashing, initial: true) { _, mark in scroll(to: mark) }
    }

    private static func rows(of icons: [AppIcon?]) -> [[AppIcon?]] {
        stride(from: 0, to: icons.count, by: columnCount).map { Array(icons[$0..<min($0 + columnCount, icons.count)]) }
    }

    /// A list can scroll to one of its rows, not to a tile inside one.
    private func scroll(to mark: SettingsMark?) {
        guard let mark, let row = (Self.mainRows + Self.otherRows).first(where: { row in
            row.contains { .item(String(localized: AppIcon.titleKey(of: $0)), section: nil, on: .appIcon) == mark }
        }) else { return }
        DispatchQueue.main.async { scroll?.scrollTo(row, anchor: .center) }
    }

    private func grid(_ rows: [[AppIcon?]]) -> some View {
        ForEach(rows, id: \.self) { row in
            HStack(alignment: .top, spacing: TigerDuckTheme.Spacing.xs) {
                ForEach(0..<Self.columnCount, id: \.self) { column in
                    if row.indices.contains(column) {
                        cell(row[column])
                    } else {
                        Color.clear.frame(height: 0)
                    }
                }
            }
            .listRowSeparator(.hidden)
        }
    }

    private func cell(_ icon: AppIcon?) -> some View {
        let isSelected = icon == choice
        let label = String(localized: AppIcon.titleKey(of: icon))
        return Button { choose(icon) } label: {
            VStack(spacing: TigerDuckTheme.Spacing.sm) {
                preview(icon ?? defaultIcon ?? AppIcon.primary(), isSelected: isSelected)
                // One line that shrinks, as the Home Screen labels icons: a third of the width breaks a
                // single word mid-word at the accessibility sizes.
                Text(label)
                    .font(.subheadline.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .settingsItem(label, tile: true)
    }

    private func preview(_ icon: AppIcon?, isSelected: Bool) -> some View {
        let inset = Self.ringWidth + Self.ringGap
        // ictool masks a preview with the iOS icon shape, whose corners are about 22.4% of its side.
        let cornerRadius = Self.iconSize * 0.224
        return (icon?.preview ?? Image(systemName: "app"))
            .resizable()
            .frame(width: Self.iconSize, height: Self.iconSize)
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.textPrimary.opacity(0.12), lineWidth: 0.5)
            }
            .padding(inset)
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius + inset, style: .continuous)
                    .strokeBorder(.tint, lineWidth: Self.ringWidth)
                    .opacity(isSelected ? 1 : 0)
            }
            .overlay(alignment: .bottomTrailing) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 24))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .tint)
                        .background(Circle().fill(Color(uiColor: .secondarySystemGroupedBackground)).padding(-2))
                        .offset(x: 4, y: 4)
                }
            }
            .accessibilityHidden(true)
    }

    private func choose(_ icon: AppIcon?) {
        guard !isChanging else { return }
        isChanging = true
        Task {
            await AppIconSwitch.choose(icon, host: host)
            isChanging = false
        }
    }
}
