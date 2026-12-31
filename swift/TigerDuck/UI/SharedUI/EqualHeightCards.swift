import SwiftUI

struct EqualHeightHStack<Content: View>: View {
    var alignment: VerticalAlignment = .top
    var spacing: CGFloat? = nil
    @ViewBuilder var content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tallest: CGFloat = 0
    @State private var height: CGFloat = 0

    var body: some View {
        HStack(alignment: alignment, spacing: spacing) {
            content()
        }
        .frame(height: height > 0 ? height : nil, alignment: .top)
        .background(measurementLayer)
        .task(id: tallest) {
            guard tallest < height, (try? await AppClock.sleep(until: .now + .seconds(1))) != nil else { return }
            withAnimation(reduceMotion ? nil : .smooth) { height = tallest }
        }
        .onDisappear { height = tallest }
    }

    private var measurementLayer: some View {
        HStack(alignment: alignment, spacing: spacing) {
            content()
        }
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
            tallest = $0
            height = max(height, $0)
        }
        .hidden()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
