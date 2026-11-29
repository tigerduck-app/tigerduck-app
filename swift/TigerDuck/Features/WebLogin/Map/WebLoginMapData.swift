import Foundation

/// One outline: `points` holds longitude and latitude pairs in degrees, and closes on its first.
nonisolated struct MapRing: Sendable {
    enum Kind: UInt8, Sendable {
        /// A country, on the world's and East Asia's maps.
        case land = 0
        /// One of Taiwan's counties and cities, whose edges are its borders.
        case county = 1
        /// A neighbor's coast, around Taiwan.
        case neighbor = 2
        /// An island of Taiwan's with no county border, drawn as Taiwan's land: on Taiwan's map one
        /// no county ring holds, Matsu's among them, and on the others each of Taiwan's.
        case island = 3

        /// Taiwan's own land, in Taiwan's color on every map and drawn last, over any neighbor's coast.
        var isTaiwan: Bool { self == .county || self == .island }
    }

    let kind: Kind
    let points: [Float]

    var count: Int { points.count / 2 }
}

/// The outlines the sign-in page's map draws, read from the app's own bundle alone: Natural Earth's
/// public-domain data in the `.tdmap` files that
/// `swift/TigerDuck/Features/WebLogin/Map/NaturalEarth/VENDORED.md` says come from the Android app.
/// Nothing here, or in what draws it, goes to the network.
nonisolated enum WebLoginMapData {
    struct Unreadable: Error {}

    static func resource(of area: MapArea) -> String {
        switch area {
        case .taiwan: "taiwan"
        case .eastAsia: "east_asia"
        case .world: "world"
        }
    }

    /// `area`'s outlines from `bundle`; throws for a file that is missing or is not one of ours.
    static func load(_ area: MapArea, from bundle: Bundle = .main) throws -> [MapRing] {
        guard let url = bundle.url(forResource: resource(of: area), withExtension: "tdmap") else { throw Unreadable() }
        return try read(Data(contentsOf: url))
    }

    /// The rings in `data`, in `TDM1`: the magic, then unsigned LEB128 varints for the units per
    /// degree and the ring count, and per ring a kind byte, a point count of 3 or more, and zigzag
    /// varint deltas of longitude then latitude, the first from 0. Throws for anything else.
    static func read(_ data: Data) throws -> [MapRing] {
        var reader = Reader(bytes: [UInt8](data))
        return try reader.rings()
    }

    private struct Reader {
        let bytes: [UInt8]
        var at = 0

        mutating func rings() throws -> [MapRing] {
            guard bytes.starts(with: Array("TDM1".utf8)) else { throw Unreadable() }
            at = 4
            let scale = try varint()
            let count = try varint()
            guard scale > 0, count <= bytes.count else { throw Unreadable() }
            var rings: [MapRing] = []
            for _ in 0..<count {
                guard let kind = MapRing.Kind(rawValue: try byte()) else { throw Unreadable() }
                let size = try varint()
                guard size >= 3, size <= bytes.count else { throw Unreadable() }
                var points = [Float](repeating: 0, count: size * 2)
                var x = 0, y = 0
                for i in 0..<size {
                    x = x &+ Self.zigzag(try varint())
                    y = y &+ Self.zigzag(try varint())
                    points[2 * i] = Float(x) / Float(scale)
                    points[2 * i + 1] = Float(y) / Float(scale)
                }
                rings.append(MapRing(kind: kind, points: points))
            }
            guard at == bytes.count else { throw Unreadable() }
            return rings
        }

        private mutating func byte() throws -> UInt8 {
            guard at < bytes.count else { throw Unreadable() }
            defer { at += 1 }
            return bytes[at]
        }

        /// At most five bytes, and no more than `Int32.max`.
        private mutating func varint() throws -> Int {
            var value = 0
            var shift = 0
            while true {
                let next = try byte()
                value |= Int(next & 0x7F) << shift
                if next & 0x80 == 0 { break }
                shift += 7
                guard shift <= 28 else { throw Unreadable() }
            }
            guard value <= Int(Int32.max) else { throw Unreadable() }
            return value
        }

        private static func zigzag(_ value: Int) -> Int { (value >> 1) ^ -(value & 1) }
    }
}
