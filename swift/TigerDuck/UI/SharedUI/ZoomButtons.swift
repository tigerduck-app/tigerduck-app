import SwiftUI

struct ZoomButtons: View {
    let percent: Int
    let zoom: PageZoom
    let smaller: LocalizedStringResource
    let larger: LocalizedStringResource
    var reset: LocalizedStringResource?
    let change: (Int) -> Void

    var body: some View {
        HStack(spacing: 4) {
            step("textformat.size.smaller", smaller, to: zoom.smaller(than: percent))
            Button { change(PageZoom.standard) } label: {
                Text(PageZoom.text(percent))
                    .monospacedDigit()
                    .frame(minWidth: 52)
                    .accessibilityLabel(Text(verbatim: [reset.map { String(localized: $0) }, PageZoom.text(percent)].compactMap(\.self).joined(separator: ", ")))
            }
            .buttonStyle(.plain)
            step("textformat.size.larger", larger, to: zoom.larger(than: percent))
        }
        .padding(3)
    }

    private func step(_ symbol: String, _ label: LocalizedStringResource, to target: Int?) -> some View {
        Button { target.map(change) } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .frame(width: 40, height: 32)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .disabled(target == nil)
        .accessibilityLabel(Text(label))
    }
}
