import CoreGraphics
import Foundation
import Testing
@testable import TigerDuck

/// Where the map's label goes: beside its dot, on the map, and never on Taiwan when the sign-in is
/// from somewhere else; and the order the map draws in.
@MainActor
struct WebLoginMapLabelTests {
    private static let gap: CGFloat = 40
    private static let map = CGSize(width: 1000, height: 750)

    private func place(_ x: CGFloat, _ y: CGFloat, width: CGFloat, keepClear: [CGRect] = []) -> CGRect? {
        WebLoginMapLabel.place(
            dot: CGPoint(x: x, y: y), size: CGSize(width: width, height: 70), gap: Self.gap, map: Self.map, keepClear: keepClear
        )
    }

    private static func box(_ left: CGFloat, _ top: CGFloat, _ right: CGFloat, _ bottom: CGFloat) -> CGRect {
        CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    /// The label of a sign-in from another country at `point`, placed as the page places it,
    /// checked against every Taiwan ring the bundled map draws, each as the box it covers.
    @discardableResult
    private func placeOnMap(_ name: String, _ point: MapPoint, widthShare: CGFloat) throws -> CGRect? {
        let area = WebLoginMapArea.area(of: point)
        let viewport = WebLoginMapArea.viewport(of: area, around: point)
        let map = CGSize(width: 1000, height: 1000 / WebLoginMapArea.aspect(of: area))
        let rings = try WebLoginMapData.load(area)
        let taiwan = rings.filter(\.kind.isTaiwan).map { ring in
            let xs = ring.mapPoints.map { viewport.x($0.longitude, width: map.width) }
            let ys = ring.mapPoints.map { viewport.y($0.latitude, height: map.height) }
            return Self.box(xs.min()!, ys.min()!, xs.max()!, ys.max()!)
        }
        #expect(!taiwan.isEmpty, "no Taiwan on the map for \(name)")
        let keepClear = WebLoginMapLabel.keepClear(rings, viewport: viewport, map: map, fromTaiwan: false)
        let label = WebLoginMapLabel.place(
            dot: CGPoint(x: viewport.x(point.longitude, width: map.width), y: viewport.y(point.latitude, height: map.height)),
            size: CGSize(width: map.width * widthShare, height: 70), gap: Self.gap, map: map, keepClear: keepClear
        )
        if let label {
            #expect(WebLoginMapLabel.fits(label, in: map), "\(name) (\(widthShare)) off the map: \(label)")
            let covered = taiwan.filter { WebLoginMapLabel.overlaps(label, $0) }
            #expect(covered.isEmpty, "\(name) (\(widthShare)) on Taiwan's land \(covered): \(label)")
        }
        return label
    }

    @Test("the label sits right of the dot when there is room")
    func right() {
        #expect(place(100, 100, width: 200) == Self.box(140, 65, 340, 135))
    }

    @Test("a label with no room on the right goes left")
    func left() {
        #expect(place(900, 100, width: 200) == Self.box(660, 65, 860, 135))
    }

    @Test("a label that would sit on Taiwan goes to the other side")
    func otherSide() {
        #expect(place(300, 100, width: 200, keepClear: [Self.box(400, 50, 450, 150)]) == Self.box(60, 65, 260, 135))
    }

    @Test("a label hemmed in by the map's edge and Taiwan goes below the dot, clear of Taiwan")
    func below() throws {
        let taiwan = Self.box(650, 50, 750, 150)
        let label = try #require(place(950, 100, width: 200, keepClear: [taiwan]))
        #expect(label.minY >= 100 + Self.gap)
        #expect(!WebLoginMapLabel.overlaps(label, taiwan))
        #expect(WebLoginMapLabel.fits(label, in: Self.map))
    }

    @Test("with no side clear of Taiwan, there is no label at all")
    func none() {
        #expect(place(500, 300, width: 200, keepClear: [Self.box(0, 0, 1000, 750)]) == nil)
    }

    @Test("nothing to keep clear always gives a label on the map")
    func alwaysOnMap() throws {
        for (x, y) in [(100.0, 100.0), (900, 100), (500, 740), (990, 5)] {
            let label = try #require(place(x, y, width: 300), "\(x),\(y)")
            #expect(WebLoginMapLabel.fits(label, in: Self.map), "\(label)")
        }
    }

    @Test("a long label beside Matsu is dropped rather than laid on it")
    func pingtan() throws {
        for share in [0.3, 0.45, 0.54] { try placeOnMap("Pingtan", MapPoint(latitude: 25.5, longitude: 119.8), widthShare: share) }
    }

    @Test("ordinary places far from Taiwan keep their label")
    func farPlaces() throws {
        let places = ["Hong Kong": (22.3, 114.2), "Tokyo": (35.7, 139.7), "Frankfurt": (50.1, 8.7), "Mumbai": (19.1, 72.9)]
        for (name, (latitude, longitude)) in places {
            #expect(try placeOnMap(name, MapPoint(latitude: latitude, longitude: longitude), widthShare: 0.22) != nil, "\(name)")
        }
    }

    @Test("no other place's label sits on Taiwan's land, on any map")
    func neverOnTaiwan() throws {
        let places: [String: (Double, Double)] = [
            "Xiamen": (24.5, 118.1), "Fuzhou": (26.1, 119.3), "Shantou": (23.4, 116.7), "Hong Kong": (22.3, 114.2),
            "Yonaguni": (24.5, 123.0), "Ishigaki": (24.3, 124.2), "Okinawa": (26.2, 127.7), "Manila": (14.6, 121.0),
            "Shanghai": (31.2, 121.5), "Tokyo": (35.7, 139.7), "Guam": (13.4, 144.8), "Dhaka": (23.8, 90.4),
            "Mumbai": (19.1, 72.9), "Dubai": (25.2, 55.3), "Honolulu": (21.3, -157.9), "Frankfurt": (50.1, 8.7),
            "Pingtan": (25.5, 119.8), "Pingtan north": (25.6, 119.8), "Minami-Torishima": (24.3, 154.0), "Sydney": (-33.9, 151.2),
        ]
        // Labels up to half the map wide, the most the page lets one be: each is placed clear of Taiwan, or dropped.
        for (name, (latitude, longitude)) in places {
            for share in [0.12, 0.22, 0.3, 0.5] {
                try placeOnMap(name, MapPoint(latitude: latitude, longitude: longitude), widthShare: share)
            }
        }
    }

    @Test("a sign-in from Taiwan keeps nothing clear, and any other keeps every Taiwan ring clear")
    func keepClear() throws {
        #expect(WebLoginMapArea.isFromTaiwan("TW") && WebLoginMapArea.isFromTaiwan("tw"))
        for country in ["CN", "HK", "JP", nil] { #expect(!WebLoginMapArea.isFromTaiwan(country), "\(String(describing: country))") }
        for area in MapArea.allCases {
            let rings = try WebLoginMapData.load(area)
            let viewport = WebLoginMapArea.viewport(of: area, around: MapPoint(latitude: 25.0, longitude: 121.5))
            #expect(WebLoginMapLabel.keepClear(rings, viewport: viewport, map: Self.map, fromTaiwan: true).isEmpty)
            #expect(WebLoginMapLabel.keepClear(rings, viewport: viewport, map: Self.map, fromTaiwan: false).count
                == rings.filter(\.kind.isTaiwan).count, "\(area)")
        }
    }

    @Test("a sign-in from elsewhere draws Taiwan's land again over its dot, and one from Taiwan keeps its dot on top")
    func layers() {
        let outlines = ["China", "Japan", "Kinmen", "Taiwan", "Matsu"]
        let taiwan: Set = ["Kinmen", "Taiwan", "Matsu"]
        let elsewhere = WebLoginMapLayers.split(outlines, isTaiwan: taiwan.contains, fromTaiwan: false)
        #expect(elsewhere.under == outlines)
        #expect(elsewhere.over == ["Kinmen", "Taiwan", "Matsu"])
        let fromTaiwan = WebLoginMapLayers.split(outlines, isTaiwan: taiwan.contains, fromTaiwan: true)
        #expect(fromTaiwan.under == outlines)
        #expect(fromTaiwan.over.isEmpty)
    }
}
