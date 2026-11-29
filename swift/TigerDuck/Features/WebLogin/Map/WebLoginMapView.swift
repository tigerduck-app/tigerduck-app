import SwiftUI

/// Where the sign-in came from, drawn from the app's own outlines (`WebLoginMapData`): Taiwan's
/// counties for a point in or near Taiwan, East Asia's countries for one elsewhere in the region,
/// the world's otherwise, Taiwan in its own color on each, with a dot at the coarse point and `label`
/// beside it. No map service is asked, so where the browser is goes nowhere.
struct WebLoginMapView: View {
    let point: MapPoint
    let label: String?
    let place: String
    let fromTaiwan: Bool
    @State private var rings: [MapRing]?

    private var area: MapArea { WebLoginMapArea.area(of: point) }

    var body: some View {
        let viewport = WebLoginMapArea.viewport(of: area, around: point)
        Canvas { context, size in
            draw(in: &context, size: size, viewport: viewport)
        }
        .aspectRatio(WebLoginMapArea.aspect(of: area), contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: TigerDuckTheme.CornerRadius.lg))
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: String(format: String(localized: "web_login_map"), place)))
        .accessibilityAddTraits(.isImage)
        .task(id: area) { rings = await WebLoginMaps.shared.rings(of: area) }
    }

    private func draw(in context: inout GraphicsContext, size: CGSize, viewport: MapViewport) {
        context.fill(Path(CGRect(origin: .zero, size: size)), with: MapInk.surface)
        context.fill(Path(CGRect(origin: .zero, size: size)), with: MapInk.sea)
        let outlines = (rings ?? []).map { ($0.kind, Self.path(of: $0, on: viewport, size: size)) }
        let (under, over) = WebLoginMapLayers.split(outlines, isTaiwan: { $0.0.isTaiwan }, fromTaiwan: fromTaiwan)
        for (kind, path) in under { Self.drawOutline(path, kind: kind, in: &context) }
        let dot = CGPoint(x: viewport.x(point.longitude, width: size.width), y: viewport.y(point.latitude, height: size.height))
        Self.drawDot(at: dot, in: &context)
        for (kind, path) in over { Self.drawOutline(path, kind: kind, in: &context) }
        guard let label else { return }
        let keepClear = WebLoginMapLabel.keepClear(rings ?? [], viewport: viewport, map: size, fromTaiwan: fromTaiwan)
            .map { $0.insetBy(dx: -Self.border, dy: -Self.border) }
        drawLabel(label, at: dot, keepClear: keepClear, in: &context, size: size)
    }

    private func drawLabel(
        _ label: String, at dot: CGPoint, keepClear: [CGRect], in context: inout GraphicsContext,
        size: CGSize
    ) {
        let text = context.resolve(Text(verbatim: label).font(.subheadline.weight(.semibold)).foregroundStyle(.primary))
        let measured = text.measure(in: CGSize(width: max(1, size.width / 2), height: .infinity))
        let line = CGSize(width: min(measured.width, size.width / 2), height: measured.height)
        let box = CGSize(width: line.width + 2 * Self.labelPadding, height: line.height + Self.labelPadding)
        guard let placed = WebLoginMapLabel.place(dot: dot, size: box, gap: Self.halo, map: size, keepClear: keepClear) else {
            return
        }
        context.fill(Path(roundedRect: placed, cornerRadius: box.height / 2), with: MapInk.labelBackground)
        context.draw(text, in: CGRect(origin: CGPoint(x: placed.minX + Self.labelPadding, y: placed.minY + Self.labelPadding / 2), size: line))
    }

    private static func path(of ring: MapRing, on viewport: MapViewport, size: CGSize) -> Path {
        Path { path in
            for i in 0..<ring.count {
                let point = CGPoint(
                    x: viewport.x(Double(ring.points[2 * i]), width: size.width),
                    y: viewport.y(Double(ring.points[2 * i + 1]), height: size.height)
                )
                if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
        }
    }

    /// A ring filled in its kind's color and edged: the page's own color between Taiwan's counties,
    /// and Taiwan's own around an island of Taiwan's with no county border, so that one a few points
    /// across, as Taiwan is on the world map, stays Taiwan's color rather than the page's.
    private static func drawOutline(_ path: Path, kind: MapRing.Kind, in context: inout GraphicsContext) {
        context.fill(path, with: kind.isTaiwan ? MapInk.taiwan : MapInk.land)
        let edge: GraphicsContext.Shading = switch kind {
        case .county: MapInk.surface
        case .island: MapInk.taiwan
        case .land, .neighbor: MapInk.border
        }
        context.stroke(path, with: edge, lineWidth: border)
    }

    /// The point, with a faint halo for how coarse it is.
    private static func drawDot(at center: CGPoint, in context: inout GraphicsContext) {
        let circle = { (radius: CGFloat) in Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)) }
        context.fill(circle(halo), with: MapInk.halo)
        context.fill(circle(dot + dotRing), with: MapInk.surface)
        context.fill(circle(dot), with: MapInk.dot)
    }

    private static let border: CGFloat = 0.75
    private static let dot: CGFloat = 5
    private static let dotRing: CGFloat = 2
    private static let halo: CGFloat = 14
    private static let labelPadding: CGFloat = 6
}

/// The map's colors, from the app's tint and the system's grouped surfaces, light or dark: land, a
/// stronger shade for Taiwan, the sea tinted, and the dot in the tint with a faint halo.
private enum MapInk {
    static let surface = GraphicsContext.Shading.color(.secondarySystemGroupedBackgroundCompat)
    static let sea = GraphicsContext.Shading.style(.tint.opacity(0.08))
    static let land = GraphicsContext.Shading.color(Color(uiColor: .systemGray5))
    static let taiwan = GraphicsContext.Shading.color(Color(uiColor: .systemGray3))
    static let border = GraphicsContext.Shading.color(Color(uiColor: .systemGray2).opacity(0.7))
    static let dot = GraphicsContext.Shading.style(.tint)
    static let halo = GraphicsContext.Shading.style(.tint.opacity(0.2))
    static let labelBackground = GraphicsContext.Shading.color(Color.secondarySystemGroupedBackgroundCompat.opacity(0.9))
}

/// The outlines, read from the bundle once a process: a few dozen kilobytes.
@MainActor
final class WebLoginMaps {
    static let shared = WebLoginMaps()
    private var loaded: [MapArea: [MapRing]] = [:]

    /// `area`'s outlines; none for a file that would not read, which leaves the map without land.
    func rings(of area: MapArea) async -> [MapRing] {
        if let rings = loaded[area] { return rings }
        let read = await Task.detached { try? WebLoginMapData.load(area) }.value
        if let read { loaded[area] = read }
        return read ?? []
    }
}
