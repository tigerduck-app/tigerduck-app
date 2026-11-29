import Foundation
import Testing
@testable import TigerDuck

/// The sign-in page's map: which one a point gets, where the point lands on it, and the outlines it
/// draws, which the app carries itself so that drawing them asks no one.
@MainActor
struct WebLoginMapTests {
    private static let taipei = MapPoint(latitude: 25.0, longitude: 121.5)
    private static let kinmen = MapPoint(latitude: 24.4, longitude: 118.3)
    private static let matsu = MapPoint(latitude: 26.2, longitude: 120.0)
    private static let penghu = MapPoint(latitude: 23.6, longitude: 119.6)
    private static let orchidIsland = MapPoint(latitude: 22.0, longitude: 121.5)
    private static let xiamen = MapPoint(latitude: 24.5, longitude: 118.1)
    private static let tokyo = MapPoint(latitude: 35.7, longitude: 139.7)
    private static let taipeiCity = MapPoint(latitude: 25.04, longitude: 121.56)

    /// Hong Kong, Macau, Shanghai, Beijing, Seoul, Tokyo, Sapporo, Okinawa, Manila, Hanoi.
    private static let eastAsia = [
        MapPoint(latitude: 22.3, longitude: 114.2), MapPoint(latitude: 22.2, longitude: 113.5),
        MapPoint(latitude: 31.2, longitude: 121.5), MapPoint(latitude: 39.9, longitude: 116.4),
        MapPoint(latitude: 37.6, longitude: 127.0), tokyo, MapPoint(latitude: 43.1, longitude: 141.4),
        MapPoint(latitude: 26.2, longitude: 127.7), MapPoint(latitude: 14.6, longitude: 121.0),
        MapPoint(latitude: 21.0, longitude: 105.8),
    ]

    /// The regions the Android app's `tools/maps/build_web_login_maps.py` cuts the neighbors' coasts
    /// to, at the commit `swift/TigerDuck/Features/WebLogin/Map/NaturalEarth/VENDORED.md` names:
    /// west, south, east, north.
    private static let regions: [MapArea: (Double, Double, Double, Double)] = [
        .taiwan: (115.0, 19.0, 125.5, 29.0), .eastAsia: (78.0, -2.0, 159.0, 52.0),
    ]

    @Test("a point in or near Taiwan gets Taiwan's map, one in East Asia the region's, and any other the world's")
    func areas() {
        for point in [Self.taipei, Self.kinmen, Self.matsu, Self.penghu, Self.orchidIsland, Self.xiamen] {
            #expect(WebLoginMapArea.area(of: point) == .taiwan, "\(point)")
        }
        for point in Self.eastAsia {
            #expect(WebLoginMapArea.area(of: point) == .eastAsia, "\(point)")
        }
        // Frankfurt, San Francisco, Sydney, New York, Delhi, Ulaanbaatar.
        for point in [(50.1, 8.7), (37.8, -122.4), (-33.9, 151.2), (40.7, -74.0), (28.6, 77.2), (47.9, 106.9)]
            .map({ MapPoint(latitude: $0.0, longitude: $0.1) }) {
            #expect(WebLoginMapArea.area(of: point) == .world, "\(point)")
        }
    }

    @Test("no map without both coordinates")
    func noPoint() {
        #expect(WebLoginMapArea.point(of: WebClient()) == nil)
        #expect(WebLoginMapArea.point(of: WebClient(latitude: 25.0)) == nil)
        #expect(WebLoginMapArea.point(of: WebClient(longitude: 121.5)) == nil)
        #expect(WebLoginMapArea.point(of: WebClient(latitude: 25.0, longitude: 121.5)) == Self.taipei)
    }

    @Test("the point projects inside its map, at the box's shape")
    func projection() {
        var points = [Self.taipei, Self.kinmen, Self.matsu, Self.penghu, Self.orchidIsland, Self.tokyo]
        for latitude in stride(from: -90, through: 90, by: 15) {
            for longitude in stride(from: -180, through: 180, by: 30) {
                points.append(MapPoint(latitude: Double(latitude), longitude: Double(longitude)))
            }
        }
        points += [MapPoint(latitude: 26.6, longitude: 117.8), MapPoint(latitude: 21.3, longitude: 122.8),
                   MapPoint(latitude: -77.8, longitude: 166.7)]
        let width = 1000.0
        for point in points {
            let area = WebLoginMapArea.area(of: point)
            let viewport = WebLoginMapArea.viewport(of: area, around: point)
            let aspect = WebLoginMapArea.aspect(of: area)
            #expect(abs(viewport.aspect - aspect) < 1e-9, "\(point)")
            let height = width / aspect
            #expect((0...width).contains(viewport.x(point.longitude, width: width)), "\(point)")
            #expect((0...height).contains(viewport.y(point.latitude, height: height)), "\(point)")
        }
    }

    @Test("Taiwan's map shows the whole main island and Penghu for a Taipei point")
    func taiwanWindow() {
        let viewport = WebLoginMapArea.viewport(of: .taiwan, around: Self.taipei)
        #expect(viewport.west <= 119.3 && viewport.east >= 122.0)
        #expect(viewport.south <= 21.9 && viewport.north >= 25.3)
    }

    @Test("Taiwan's map always holds Kinmen and Matsu, wherever in Taiwan the point is")
    func kinmenAndMatsu() {
        // The far ends of Taiwan's land: Lesser Kinmen's west, Dongyin's north and east, Juguang,
        // Pengjia Islet, Orchid Island's south.
        let ends = [(24.43, 118.22), (26.37, 120.49), (25.96, 119.94), (25.63, 122.07), (22.0, 121.55)]
            .map { MapPoint(latitude: $0.0, longitude: $0.1) }
        let kaohsiung = MapPoint(latitude: 22.6, longitude: 120.3)
        let hualien = MapPoint(latitude: 24.0, longitude: 121.6)
        for point in [Self.taipei, kaohsiung, hualien, Self.penghu, Self.orchidIsland, Self.kinmen, Self.matsu] {
            let viewport = WebLoginMapArea.viewport(of: .taiwan, around: point)
            for end in ends {
                #expect(viewport.holds(end), "\(end) outside the map for \(point): \(viewport)")
            }
        }
    }

    @Test("East Asia's map holds Taiwan's main island and the point, apart and off its edges")
    func eastAsiaWindow() {
        #expect(WebLoginMapArea.aspect(of: .eastAsia) == WebLoginMapArea.taiwanAspect)
        let width = 1000.0
        let edge = width / 20
        for point in Self.eastAsia {
            let viewport = WebLoginMapArea.viewport(of: .eastAsia, around: point)
            let height = width / viewport.aspect
            let (left, right) = (viewport.x(120.0, width: width), viewport.x(122.1, width: width))
            let (top, bottom) = (viewport.y(25.3, height: height), viewport.y(21.9, height: height))
            let (x, y) = (viewport.x(point.longitude, width: width), viewport.y(point.latitude, height: height))
            for at in [left, right, x] { #expect((edge...width - edge).contains(at), "\(point): \(viewport)") }
            for at in [top, bottom, y] { #expect((edge...height - edge).contains(at), "\(point): \(viewport)") }
            let apart = hypot(max(0, left - x, x - right), max(0, top - y, y - bottom))
            #expect(apart >= width / 10, "\(point) \(apart)")
        }
    }

    @Test("every window lies inside the region its outlines' neighbors were cut to")
    func windowsInsideRegions() {
        for (area, (west, south, east, north)) in Self.regions {
            for latitude in -20...280 {
                for longitude in 240...720 {
                    let point = MapPoint(latitude: Double(latitude) / 4, longitude: Double(longitude) / 4)
                    guard WebLoginMapArea.area(of: point) == area else { continue }
                    let viewport = WebLoginMapArea.viewport(of: area, around: point)
                    let inside = viewport.west >= west && viewport.east <= east && viewport.south >= south && viewport.north <= north
                    if !inside { Issue.record("\(point): \(viewport)"); return }
                }
            }
        }
    }
}

/// The bundled outlines and the reader of their format.
@MainActor
struct WebLoginMapDataTests {
    private static let taipeiCity = MapPoint(latitude: 25.04, longitude: 121.56)

    @Test("Taiwan is its own land on the world's and East Asia's maps, and nothing else is")
    func taiwanIsItsOwn() throws {
        for area in [MapArea.world, .eastAsia] {
            let rings = try WebLoginMapData.load(area)
            let own = rings.filter(\.kind.isTaiwan)
            #expect(!own.isEmpty && rings.allSatisfy { $0.kind.isTaiwan || $0.kind == .land }, "\(area)")
            for ring in own {
                for point in ring.mapPoints {
                    #expect(WebLoginMapArea.area(of: point) == .taiwan, "\(area) \(point)")
                }
            }
            #expect(!rings.filter { !$0.kind.isTaiwan }.contains { $0.holds(Self.taipeiCity) }, "\(area)")
        }
    }

    @Test("Taiwan's land is drawn last on every map, over any neighbor's coarser coast")
    func taiwanLast() throws {
        for area in MapArea.allCases {
            let kinds = try WebLoginMapData.load(area).map(\.kind.isTaiwan)
            #expect(kinds.contains(true), "\(area)")
            #expect(kinds == kinds.sorted { !$0 && $1 }, "\(area)")
        }
    }

    @Test("the bundled outlines read, Taiwan's counties among them, each where Taiwan's map is drawn for")
    func outlinesRead() throws {
        #expect(try WebLoginMapData.load(.world).count > 150)
        let taiwan = try WebLoginMapData.load(.taiwan)
        #expect(taiwan.filter { $0.kind == .county }.count >= 21)
        #expect(taiwan.contains { $0.kind == .neighbor })
        for ring in taiwan where ring.kind != .neighbor {
            for point in ring.mapPoints { #expect(WebLoginMapArea.area(of: point) == .taiwan, "\(point)") }
        }
    }

    @Test("on every map, Taiwan's land is Taiwan's color at Taipei, Kinmen, Lesser Kinmen, Nangan and Magong")
    func taiwanColorEverywhere() throws {
        // Nangan's point is south of 26.16, which lies in its north bay by the 1:10m coast.
        let places = [Self.taipeiCity] + [(24.44, 118.32), (24.43, 118.24), (26.15, 119.94), (23.57, 119.58)]
            .map { MapPoint(latitude: $0.0, longitude: $0.1) }
        for area in MapArea.allCases {
            let rings = try WebLoginMapData.load(area)
            for place in places {
                let top = rings.last { $0.holds(place) }
                #expect(top?.kind.isTaiwan == true, "\(area) \(place): \(String(describing: top?.kind))")
            }
        }
    }

    @Test("the bundled outlines stay small, and are the Android app's to the byte")
    func small() throws {
        let sizes = try MapArea.allCases.map { area in
            let url = try #require(Bundle.main.url(forResource: WebLoginMapData.resource(of: area), withExtension: "tdmap"))
            return try Data(contentsOf: url).count
        }
        #expect(sizes == [4025, 17069, 20440])
        #expect(sizes.reduce(0, +) <= 300 * 1024)
    }

    @Test("a file that is not a map is refused")
    func corrupt() throws {
        let url = try #require(Bundle.main.url(forResource: "taiwan", withExtension: "tdmap"))
        let taiwan = try Data(contentsOf: url)
        var trailing = taiwan
        trailing.append(0)
        var badKind = taiwan
        badKind[6] = 9
        for data in [Data(), Data("TDM2".utf8), Data("TDM1".utf8), taiwan.prefix(100), trailing,
                     Data("TDM1".utf8) + Data([0x80, 0x80, 0x80, 0x80, 0x80, 0x01]), Data("TDM1".utf8) + Data([0, 0])] {
            #expect(throws: WebLoginMapData.Unreadable.self) { try WebLoginMapData.read(data) }
        }
        #expect(throws: (any Error).self) { try WebLoginMapData.read(badKind) }
        #expect(try WebLoginMapData.read(Data("TDM1".utf8) + Data([1, 0])).isEmpty)
    }

    @Test("the map asks no one: nothing that draws it reaches the network, and the page's calls are its own")
    func noNetwork() async throws {
        let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "TigerDuck/Features/WebLogin/Map")
        let sources = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        #expect(sources.count == 5)
        for source in sources {
            let text = try String(contentsOf: source, encoding: .utf8)
            for network in ["URLSession", "URLRequest", "MapKit", "WebKit", "WKWebView", "URL(string", "http"] {
                #expect(!text.contains(network), "\(source.lastPathComponent): \(network)")
            }
        }

        let pairings = FakePairings(answer: .test())
        let model = WebLoginModel(pairings: pairings, access: .signedIn(testSignIn), link: WebLoginPreview.link)
        try await waitUntil { model.step.asking != nil }
        let point = try #require(model.step.asking.flatMap { WebLoginMapArea.point(of: $0.pairing.client) })
        #expect(await !WebLoginMaps.shared.rings(of: WebLoginMapArea.area(of: point)).isEmpty)
        #expect(pairings.calls == ["inspect"])
    }
}

extension MapRing {
    var mapPoints: [MapPoint] {
        (0..<count).map { MapPoint(latitude: Double(points[2 * $0 + 1]), longitude: Double(points[2 * $0])) }
    }

    /// Whether `point` lies inside the ring, by the crossings of a ray east from it.
    func holds(_ point: MapPoint) -> Bool {
        let (x, y) = (Float(point.longitude), Float(point.latitude))
        var inside = false
        var j = count - 1
        for i in 0..<count {
            let (xi, yi, xj, yj) = (points[2 * i], points[2 * i + 1], points[2 * j], points[2 * j + 1])
            if (yi > y) != (yj > y), x < (xj - xi) * (y - yi) / (yj - yi) + xi { inside.toggle() }
            j = i
        }
        return inside
    }
}
