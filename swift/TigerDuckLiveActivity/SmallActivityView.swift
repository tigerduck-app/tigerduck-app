import SwiftUI
import TigerDuckCore

/// On Apple Watch and in CarPlay: a class to come by its room, a class on now by its name with the
/// time left.
struct SmallActivityView: View {
    let snapshot: LiveActivitySnapshot
    let language: AppLanguage

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch snapshot.scenario {
            case .classPreparing:
                if let room {
                    roomLine(room, font: .largeTitle)
                } else {
                    name.font(.title.bold()).minimumScaleFactor(0.5)
                }
                HStack(spacing: 6) {
                    remaining.layoutPriority(1)
                    if room != nil { name.foregroundStyle(.secondary) }
                }
                .layoutPriority(1)
            case .inClass:
                name
                if let room { roomLine(room, font: .title3) }
                HStack(spacing: 8) {
                    AutoProgressBar(snapshot: snapshot)
                    countdown(alignment: .trailing).layoutPriority(1)
                }
            case .assignmentUrgent:
                name.lineLimit(2)
                remaining.foregroundStyle(ink)
            }
        }
        .font(.headline)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .lineLimit(1)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appLanguage(language)
    }

    private var room: String? { snapshot.locationText.flatMap { $0.isEmpty ? nil : $0 } }
    private var name: some View { activityTitle(snapshot, on: colorScheme) }
    private var ink: Color { colorScheme == .dark ? hexColor(snapshot.accentHex) : .primary }

    private func roomLine(_ room: String, font: Font) -> some View {
        FittedRoom(room: room, isChanged: snapshot.roomChanged == true, font: font)
            .foregroundStyle(snapshot.roomChanged == true ? changeInk(colorScheme) : ink)
    }

    private var remaining: some View {
        HStack(spacing: 3) {
            Image(systemName: "timer").accessibilityHidden(true)
            countdown(alignment: .leading)
        }
    }

    @ViewBuilder
    private func countdown(alignment: Alignment) -> some View {
        if let left = snapshot.countdownTarget?.timeIntervalSince(AppClock.now()), left > 0 {
            Text(CountdownWidth.widest(seconds: Int(left)))
                .hidden()
                .overlay(alignment: alignment) {
                    countdownLabel(snapshot, in: language)
                        .multilineTextAlignment(alignment == .trailing ? .trailing : .leading)
                }
                .monospacedDigit()
        } else {
            countdownLabel(snapshot, in: language)
        }
    }
}
