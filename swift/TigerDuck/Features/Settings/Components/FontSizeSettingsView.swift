import SwiftUI
#if os(iOS)
import UIKit
#endif

struct FontSizeSettingsView: View {
    @Environment(AppEnvironment.self) private var app
    #if os(iOS)
    /// Matches the `TimeSliderViewModel` pattern — keep one generator
    /// alive for the lifetime of the view so `prepare()` actually warms
    /// the haptic engine; a fresh-per-call generator skips priming and
    /// the first selection feels delayed.
    @State private var hapticGenerator = UISelectionFeedbackGenerator()
    #endif
    @State private var lastHapticScale: Double?

    var body: some View {
        List {
            let preview = String(localized: "settings_font_size_preview_section")
            Section {
                ClassCardPreview(scale: app.preferences.courseCardFontScale)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .settingsItem(preview)
            } header: {
                Text(preview)
            } footer: {
                Text(String(localized: "settings_font_size_preview_footer"))
            }

            let size = String(localized: "settings_font_size_picker_section")
            let reset = String(localized: "settings_font_size_reset_button")
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("A")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                        Slider(
                            value: Binding(
                                get: { app.preferences.courseCardFontScale },
                                set: { ScheduleDisplay.shared.setCardTextScale($0, for: app.authService.session.currentSignIn) }
                            ),
                            in: CourseCardFontScale.minimum...CourseCardFontScale.maximum,
                            step: CourseCardFontScale.step
                        )
                        Text("A")
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Spacer()
                        Text(scaleLabel(app.preferences.courseCardFontScale))
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                }
                .padding(.vertical, 4)
                #if os(iOS)
                .onChange(of: app.preferences.courseCardFontScale) { _, newValue in
                    let snapped = CourseCardFontScale.normalize(newValue)
                    defer { lastHapticScale = snapped }
                    guard let last = lastHapticScale, snapped != last else { return }
                    hapticGenerator.selectionChanged()
                    // Re-prime for the next tick so the kernel keeps the
                    // engine warm — `selectionChanged()` invalidates the
                    // primed state.
                    hapticGenerator.prepare()
                }
                .onAppear {
                    hapticGenerator.prepare()
                    if lastHapticScale == nil {
                        lastHapticScale = CourseCardFontScale.normalize(app.preferences.courseCardFontScale)
                    }
                }
                #endif
                .settingsItem(size)

                Button {
                    ScheduleDisplay.shared.setCardTextScale(CourseCardFontScale.default, for: app.authService.session.currentSignIn)
                } label: {
                    Text(reset)
                        .foregroundStyle(.primary)
                }
                .disabled(
                    CourseCardFontScale.normalize(app.preferences.courseCardFontScale)
                        == CourseCardFontScale.default
                )
                .settingsItem(reset)
            } header: {
                Text(size)
            }
        }
        .navigationTitle(String(localized: "settings_font_size_title"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func scaleLabel(_ scale: Double) -> String {
        let normalized = CourseCardFontScale.normalize(scale)
        return normalized.formatted(.number.precision(.fractionLength(2))) + "×"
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
