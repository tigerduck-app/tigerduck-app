import SwiftUI

struct FontSizeSettingsView: View {
    @Environment(AppEnvironment.self) private var app
    @State private var viewModel = ClassTableViewModel(isClassDay: { SchoolCalendar.isClassDay($0) })

    var body: some View {
        FontSizePage(viewModel: viewModel, preferences: app.preferences) {
            ScheduleDisplay.shared.setCardTextScale(Double($0) / 100, for: app.authService.session.currentSignIn)
        }
        .onAppear { Self.showOwnTable(in: viewModel) }
    }

    static func showOwnTable(in viewModel: ClassTableViewModel) {
        viewModel.people.showNobody()
        viewModel.reloadFromCache()
    }
}

struct FontSizePage: View {
    let viewModel: ClassTableViewModel
    let preferences: AppPreferences
    let setPercent: (Int) -> Void

    var body: some View {
        ScrollView {
            Group {
                if viewModel.hasGrid {
                    TimetableGridView(viewModel: viewModel).environment(preferences)
                } else {
                    ClassCardPreview(scale: preferences.courseCardFontScale)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .padding(.vertical, TigerDuckTheme.Spacing.sm)
        }
        .background(Color.backgroundPrimary)
        .overlay {
            let size = String(localized: "settings_font_size_picker_section")
            let percent = preferences.courseNamePercent
            ZoomButtons(
                percent: percent, zoom: .courseName, smaller: "text_size_smaller", larger: "text_size_larger",
                reset: "settings_font_size_reset_button", change: setPercent
            )
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .padding(TigerDuckTheme.Spacing.xs)
            .floatingGlass(in: Capsule())
            .sensoryFeedback(.selection, trigger: percent)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(size)
            .settingsItem(size, tile: true)
        }
        .navigationTitle(String(localized: "settings_font_size_title"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ClassCardPreview: View {
    let scale: Double

    private let cellHeight: CGFloat = 52
    private let rowSpacing: CGFloat = 3
    private let cornerRadius: CGFloat = 8
    @ScaledMetric(relativeTo: .caption2) private var courseNameBaseSize: CGFloat = 8

    private var courseFontSize: CGFloat {
        courseNameBaseSize * CGFloat(CourseCardFontScale.renderScale(scale))
    }

    var body: some View {
        HStack(alignment: .top, spacing: rowSpacing) {
            soloCell
                .frame(maxWidth: .infinity)
                .frame(height: cellHeight)

            conflictCluster
                .frame(maxWidth: .infinity)
                .frame(height: cellHeight * 2 + rowSpacing)
        }
        .padding(.horizontal, 4)
    }

    private var soloCell: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(.tint.opacity(0.35))
            .overlay {
                Text(String(localized: "settings_font_size_preview_course_name"))
                    .font(.system(size: courseFontSize, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .multilineTextAlignment(.center)
                    .padding(2)
            }
    }

    private var conflictCluster: some View {
        VStack(spacing: rowSpacing) {
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(Color.green.opacity(0.4))
                .overlay {
                    Text(String(localized: "settings_font_size_preview_course_name_alt_1"))
                        .font(.system(size: courseFontSize, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .multilineTextAlignment(.center)
                        .padding(2)
                }
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(Color.orange.opacity(0.4))
                .overlay {
                    Text(String(localized: "settings_font_size_preview_course_name_alt_2"))
                        .font(.system(size: courseFontSize, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .multilineTextAlignment(.center)
                        .padding(2)
                }
        }
    }
}
