import Foundation

/// Which map the sign-in page draws for a point.
nonisolated enum MapArea: CaseIterable, Sendable {
    case taiwan, eastAsia, world
}

/// A coarse point, as the backend gives it: degrees to one decimal place.
nonisolated struct MapPoint: Equatable, Sendable {
    var latitude: Double
    var longitude: Double
}

/// What a map shows, in degrees: an equirectangular window, each degree of longitude `xScale` as
/// wide as one of latitude, as it is at the window's middle latitude. A box of `aspect` (width
/// over height) shows it whole, at one scale both ways.
nonisolated struct MapViewport: Equatable, Sendable {
    var west: Double
    var east: Double
    var south: Double
    var north: Double
    var xScale: Double

    var aspect: Double { (east - west) * xScale / (north - south) }

    func x(_ longitude: Double, width: Double) -> Double { (longitude - west) / (east - west) * width }

    func y(_ latitude: Double, height: Double) -> Double { (north - latitude) / (north - south) * height }

    func holds(_ point: MapPoint) -> Bool {
        (west...east).contains(point.longitude) && (south...north).contains(point.latitude)
    }
}

/// The map for a sign-in's point: Taiwan's counties for a point in or near Taiwan, Kinmen, Matsu and
/// Penghu included; East Asia's countries, Taiwan among them, for one elsewhere in the region; and the
/// world's otherwise. Each is drawn in a box of a fixed shape, so the page does not jump between
/// answers, and the window is widened to fill it.
nonisolated enum WebLoginMapArea {
    /// Width over height of Taiwan's box, which fits the island beside its neighbors' coasts, and of East Asia's.
    static let taiwanAspect = 4.0 / 3.0

    /// Where a point counts as near Taiwan: the islands and the sea between them.
    private static let nearTaiwan = MapViewport(west: 117.8, east: 122.8, south: 21.3, north: 26.6, xScale: 1)

    /// Taiwan's own window before a point outside it widens it: the main island, Penghu, and Kinmen
    /// and Matsu on every map of Taiwan, wherever the point is. Leaving either out drops a county.
    private static let taiwan = MapViewport(west: 118.1, east: 122.2, south: 21.8, north: 26.5, xScale: 1)
    private static let taiwanMargin = 0.3

    /// Where a point gets East Asia's map, which draws Taiwan beside it, where a world map's dot or
    /// label would cover Taiwan or crowd it: from 90E to Hokkaido's east end (146E), and from the
    /// Philippines' south end (4N) to Hokkaido's north (46N), past which a world map's label clears Taiwan.
    private static let eastAsia = MapViewport(west: 90, east: 146, south: 4, north: 46, xScale: 1)

    /// East Asia's window, past Taiwan's and the point: a share of its longer side, and a degree at least.
    private static let eastAsiaMargin = 0.15
    private static let eastAsiaMinMargin = 1.0

    /// The world but for the poles, where no browser signs in from.
    private static let worldWindow = MapViewport(west: -180, east: 180, south: -58, north: 84, xScale: 1)
    private static let worldMargin = 3.0
    static let worldAspect = worldWindow.aspect

    /// A window around a pole would otherwise squeeze its longitudes to nothing.
    private static let minXScale = 0.2

    /// Whether a sign-in from `country` is from Taiwan, whose dot sits on Taiwan.
    static func isFromTaiwan(_ country: String?) -> Bool { country?.uppercased() == "TW" }

    /// The map point `client` gives; nil without one, and then the page draws no map.
    static func point(of client: WebClient) -> MapPoint? {
        guard let latitude = client.latitude, let longitude = client.longitude,
              (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        return MapPoint(latitude: latitude, longitude: longitude)
    }

    static func area(of point: MapPoint) -> MapArea {
        if nearTaiwan.holds(point) { return .taiwan }
        if eastAsia.holds(point) { return .eastAsia }
        return .world
    }

    /// The window `area`'s box shows for `point`, with the point inside it, at the box's shape.
    static func viewport(of area: MapArea, around point: MapPoint) -> MapViewport {
        switch area {
        case .taiwan: fitted(grown(taiwan, toHold: point, margin: taiwanMargin), aspect: taiwanAspect, scalesLongitude: true)
        // All of Taiwan, as its own map holds it, and the point, about their middle: neither on an edge.
        case .eastAsia: fitted(padded(grown(taiwan, toHold: point, margin: 0)), aspect: taiwanAspect, scalesLongitude: true)
        case .world: fitted(grown(worldWindow, toHold: point, margin: worldMargin), aspect: worldAspect, scalesLongitude: false)
        }
    }

    /// The box's shape for `area`: East Asia's is Taiwan's, so the page keeps its height between the two.
    static func aspect(of area: MapArea) -> Double {
        area == .world ? worldAspect : taiwanAspect
    }

    /// `base` grown to hold `point` with `margin` degrees around it, the poles as far as it goes.
    private static func grown(_ base: MapViewport, toHold point: MapPoint, margin: Double) -> MapViewport {
        var window = base
        window.west = min(base.west, point.longitude - margin)
        window.east = max(base.east, point.longitude + margin)
        window.south = max(-90, min(base.south, point.latitude - margin))
        window.north = min(90, max(base.north, point.latitude + margin))
        return window
    }

    /// `window` grown on every side by a share of its longer side, a degree at least.
    private static func padded(_ window: MapViewport) -> MapViewport {
        let margin = max(eastAsiaMinMargin, eastAsiaMargin * max(window.east - window.west, window.north - window.south))
        return MapViewport(
            west: window.west - margin, east: window.east + margin,
            south: window.south - margin, north: window.north + margin, xScale: window.xScale
        )
    }

    /// `window` widened about its middle to `aspect`, longitude scaled as at its middle latitude.
    private static func fitted(_ window: MapViewport, aspect: Double, scalesLongitude: Bool) -> MapViewport {
        let middle = (window.south + window.north) / 2
        var scaled = window
        scaled.xScale = scalesLongitude ? max(cos(middle * .pi / 180), minXScale) : 1
        if scaled.aspect < aspect {
            let width = aspect * (scaled.north - scaled.south) / scaled.xScale
            let center = (scaled.west + scaled.east) / 2
            scaled.west = center - width / 2
            scaled.east = center + width / 2
        } else {
            let height = (scaled.east - scaled.west) * scaled.xScale / aspect
            let center = (scaled.south + scaled.north) / 2
            scaled.south = center - height / 2
            scaled.north = center + height / 2
        }
        return scaled
    }
}
