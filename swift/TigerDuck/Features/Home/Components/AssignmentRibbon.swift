import SwiftUI

struct AssignmentRibbon: View {
    private static let side: CGFloat = 26

    let status: AssignmentStatus
    var isGraded = false

    var body: some View {
        if let color {
            CornerTriangle()
                .fill(color.opacity(status == .archived ? 0.25 : 1))
                .overlay {
                    if status == .archived { stripes(color) }
                }
                .overlay {
                    if isGraded {
                        Image(systemName: "star.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(.white)
                            .offset(x: 4.5, y: -4.5)
                    }
                }
                .frame(width: Self.side, height: Self.side)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var color: Color? {
        switch status {
        case .submitted, .archived: TigerDuckTheme.Ribbon.done
        case .submittedLate: TigerDuckTheme.Ribbon.late
        case .overdueAcceptable, .overdueRejected: TigerDuckTheme.Ribbon.overdue
        case .pending: isGraded ? TigerDuckTheme.Ribbon.done : nil
        }
    }

    private func stripes(_ color: Color) -> some View {
        Path { path in
            for x in stride(from: -Self.side, to: Self.side, by: 6) {
                path.move(to: CGPoint(x: x, y: Self.side))
                path.addLine(to: CGPoint(x: x + Self.side, y: 0))
            }
        }
        .stroke(color, lineWidth: 2.4)
        .clipShape(CornerTriangle())
    }
}

private struct CornerTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}
