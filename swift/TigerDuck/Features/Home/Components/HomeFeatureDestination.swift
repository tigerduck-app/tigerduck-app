import SwiftUI

struct HomeFeatureDestination: View {
    let feature: AppFeature

    var body: some View {
        switch feature {
        case .announcements: BulletinsView(embedded: true)
        case .classTable: ClassTableView(embedded: true)
        case .calendar: CalendarTabView(embedded: true)
        case .library: LibraryView(embedded: true)
        case .gpa: ScoreView(embedded: true)
        case .courseEvaluation: CourseEvaluationView(embedded: true)
        case .emptyClassroom: EmptyClassroomView(embedded: true)
        #if os(iOS)
        case .penPals: PenPalsView(embedded: true)
        #endif
        default: PlaceholderFeatureView(feature: feature)
        }
    }
}
