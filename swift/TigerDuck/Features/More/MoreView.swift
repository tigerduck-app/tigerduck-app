import SwiftUI

struct MoreView: View {
    @Environment(AppEnvironment.self) private var app
    @State private var navigationPath = NavigationPath()

    var body: some View {
        NavigationStack(path: $navigationPath) {
            MoreHome(navigationPath: $navigationPath) { SettingsView() }
                .navigationDestination(for: AppFeature.self) { feature in
                    if feature == .settings {
                        SettingsView()
                    } else {
                        MoreFeatureDestination { moreDestination(for: feature) }
                    }
                }
        }
        .onChange(of: app.router.pendingMoreDeepLink, initial: true) { _, new in
            guard let new else { return }
            var path = NavigationPath()
            path.append(new)
            navigationPath = path
            app.router.pendingMoreDeepLink = nil
        }
    }

    @ViewBuilder
    private func moreDestination(for feature: AppFeature) -> some View {
        switch feature {
        case .home: HomeView(embedded: true)
        case .classTable: ClassTableView(embedded: true)
        case .calendar: CalendarTabView(embedded: true)
        case .announcements: BulletinsView(embedded: true)
        case .library: LibraryView(embedded: true)
        #if os(iOS)
        case .schoolMail: SchoolMailView(embedded: true)
        #endif
        case .gpa: ScoreView(embedded: true)
        case .courseEvaluation: CourseEvaluationView(embedded: true)
        case .informationSystem: InformationSystemView(embedded: true)
        case .emptyClassroom: EmptyClassroomView(embedded: true)
        default: PlaceholderFeatureView(feature: feature)
        }
    }
}

/// Chrome for a feature page pushed from More: no back chevron, so it reads like the same
/// feature reached from the tab bar. Hiding the back button makes stock UIKit disable the edge
/// swipe. Switch Control and VoiceOver users
/// do not go back with that swipe, so `.escape` (VoiceOver's two-finger scrub) is their way back.
/// A wrapper view: `@Environment(\.dismiss)` read in `MoreView` resolves to MoreView, not the page.
/// `dismiss()` rather than trimming `navigationPath`: features push their own destinations with
/// `item:`/`isPresented:`, which never enter the bound path, so editing it could desync the stack.
struct MoreFeatureDestination<Content: View>: View {
    @Environment(\.dismiss) private var dismiss

    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .hidesBackButtonKeepingEdgeSwipe()
            .accessibilityAction(.escape) { dismiss() }
    }
}

/// More's root page. Settings comes from the caller: `SettingsView` reads `AppEnvironment`, which a
/// test host does not build.
struct MoreHome<Settings: View>: View {
    @Binding var navigationPath: NavigationPath
    @ViewBuilder let settings: () -> Settings
    @State private var viewModel = MoreViewModel()
    @State private var showNotImplementedAlert = false

    var body: some View {
        ScrollView {
            VStack(spacing: TigerDuckTheme.Spacing.lg) {
                ForEach(viewModel.groupedFeatures, id: \.category) { group in
                    FeatureCategorySection(
                        category: group.category,
                        features: group.features,
                        onFeatureTap: { feature in
                            if feature.isImplemented {
                                navigationPath.append(feature)
                            } else {
                                showNotImplementedAlert = true
                            }
                        }
                    )
                }
            }
            .padding(.bottom, TigerDuckTheme.Spacing.xxl)
        }
        .background(Color.backgroundPrimary)
        .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
        .notImplementedAlert(isPresented: $showNotImplementedAlert)
        // Under a root page without a title, a pushed page's search drawer slides in open.
        .navigationTitle(String(localized: "feature_more"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(removing: .title)
        .toolbar { toolbar }
    }

    private static var gearSize: CGFloat { HeaderMenuButton<EmptyView>.height }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if #available(iOS 26, *) {
            ToolbarItem(placement: .topBarLeading) { heading }
                .sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(destination: settings) {
                    Image(systemName: "gearshape.fill")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .frame(width: Self.gearSize, height: Self.gearSize)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .frame(width: 44, height: 44, alignment: .trailing)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "feature_settings"))
            }
            .sharedBackgroundVisibility(.hidden)
        } else {
            // iOS 18 keeps the removed bar title as a label with clear text that VoiceOver still reads.
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 0, height: 0).accessibilityHidden(true) }
            ToolbarItem(placement: .topBarLeading) { heading }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(destination: settings) {
                    Image(systemName: "gearshape.fill")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.textPrimary)
                        .frame(width: Self.gearSize, height: Self.gearSize)
                        .background(.ultraThinMaterial, in: Circle())
                        .frame(width: 44, height: 44, alignment: .trailing)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "feature_settings"))
            }
        }
    }

    // The bar offers a leading item less width than this heading needs, cutting "More" short.
    private var heading: some View {
        Text(String(localized: "feature_more"))
            .font(TigerDuckTheme.Typography.title)
            .foregroundStyle(Color.textPrimary)
            .fixedSize()
            .accessibilityAddTraits(.isHeader)
    }
}
