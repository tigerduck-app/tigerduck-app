import SwiftUI

struct SyncStatusMark: View {
    let status: ServerStatus
    let isLoading: Bool
    var pullProgress: CGFloat = 0
    var heldBackUntil: ContinuousClock.Instant?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @State private var spinning = false

    var body: some View {
        ZStack {
            if isLoading {
                ring.transition(.scale.combined(with: .opacity))
            } else if pullProgress > 0 {
                Circle()
                    .trim(from: 0, to: pullProgress)
                    .stroke(Color(.systemGray), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 18, height: 18)
            } else if let heldBackUntil {
                WaitRing(until: heldBackUntil).transition(.opacity)
            } else {
                mark.transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: 28, height: 28)
        .contentShape(Circle())
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: isLoading)
    }

    @ViewBuilder
    private var mark: some View {
        if differentiateWithoutColor, let glyph = SyncStatusText.glyph(status) {
            Image(systemName: glyph)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(SyncStatusText.color(status))
        } else {
            Circle()
                .fill(SyncStatusText.color(status))
                .frame(width: 10, height: 10)
        }
    }

    @ViewBuilder
    private var ring: some View {
        if reduceMotion {
            ProgressView().controlSize(.mini).tint(SyncStatusText.color(status))
        } else {
            Circle()
                .trim(from: 0.2, to: 1)
                .stroke(SyncStatusText.color(status), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .frame(width: 12, height: 12)
                .rotationEffect(.degrees(spinning ? 360 : 0))
                .animation(.linear(duration: 0.6).repeatForever(autoreverses: false), value: spinning)
                .onAppear { spinning = true }
                .onDisappear { spinning = false }
        }
    }
}

private struct WaitRing: View {
    let until: ContinuousClock.Instant

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let left = max(0, (until - .now) / PullLimit.window)
            Circle()
                .trim(from: 0, to: left)
                .stroke(.orange, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 18, height: 18)
                .animation(reduceMotion ? nil : .linear(duration: 1), value: left)
        }
    }
}
