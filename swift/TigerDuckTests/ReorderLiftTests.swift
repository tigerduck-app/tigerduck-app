import CoreGraphics
import Testing
@testable import TigerDuck

struct ReorderLiftTests {
    private static let ids = ["a", "b", "c", "d"]

    private static func line(_ layout: ReorderLift.Layout) -> [String: CGRect] {
        Dictionary(uniqueKeysWithValues: ids.enumerated().map { place, id in
            let start = CGFloat(place) * 110
            return (id, layout == .row ? CGRect(x: start, y: 0, width: 100, height: 40) : CGRect(x: 0, y: start, width: 300, height: 100))
        })
    }

    private static func lift(_ id: String, _ layout: ReorderLift.Layout) throws -> ReorderLift {
        try #require(ReorderLift(id, among: ids, frames: line(layout), layout: layout))
    }

    @Test("the place in a row follows the centre along it, whatever the finger's height", arguments: [0, 45, -400] as [CGFloat])
    func rowIgnoresHeight(height: CGFloat) throws {
        var lift = try Self.lift("b", .row)
        lift.move(by: CGSize(width: 59, height: height))
        #expect(lift.target == "b")
        lift.move(by: CGSize(width: 61, height: height))
        #expect(lift.target == "c")
        #expect(lift.shift(of: "c") == CGSize(width: -110, height: 0))
        #expect(lift.shift(of: "a") == .zero && lift.shift(of: "d") == .zero)
        lift.move(by: CGSize(width: -61, height: height))
        #expect(lift.target == "a")
        #expect(lift.shift(of: "a") == CGSize(width: 110, height: 0))
    }

    @Test("an item in a row stays in it, and gives only a little across it")
    func rowIsElastic() throws {
        var lift = try Self.lift("b", .row)
        lift.move(by: CGSize(width: 5000, height: 900))
        #expect(lift.offset.width == 228)
        #expect(lift.offset.height > 10 && lift.offset.height < 16)
        lift.move(by: CGSize(width: -5000, height: -900))
        #expect(lift.offset.width == -118)
        #expect(lift.offset.height < -10 && lift.offset.height > -16)
    }

    @Test("an item in a column follows the finger anywhere, and its place follows its centre down the column")
    func columnIsFree() throws {
        var lift = try Self.lift("a", .column)
        lift.move(by: CGSize(width: 250, height: 175))
        #expect(lift.offset == CGSize(width: 250, height: 175))
        #expect(lift.target == "c")
        #expect(["b", "c", "d"].map { lift.shift(of: $0).height } == [-110, -110, 0])
    }

    @Test("a tall item lands where the items it passed end, and they move by its height")
    func unevenColumn() throws {
        let frames = ["a": CGRect(x: 0, y: 0, width: 300, height: 200), "b": CGRect(x: 0, y: 220, width: 300, height: 50)]
        var lift = try #require(ReorderLift("a", among: ["a", "b"], frames: frames, layout: .column))
        lift.move(by: CGSize(width: 30, height: 121))
        #expect(lift.target == "b")
        #expect(lift.shift(of: "b").height == -220)
        lift.land()
        #expect(lift.offset == CGSize(width: 0, height: 70))
    }

    @Test("a cell of a grid takes the nearest place, and the cells between move on by one")
    func grid() throws {
        let frames = Dictionary(uniqueKeysWithValues: Self.ids.enumerated().map { place, id in
            (id, CGRect(x: CGFloat(place % 2) * 110, y: CGFloat(place / 2) * 60, width: 100, height: 50))
        })
        var lift = try #require(ReorderLift("a", among: Self.ids, frames: frames, layout: .grid))
        lift.move(by: CGSize(width: 90, height: 45))
        #expect(lift.target == "d")
        #expect(lift.shift(of: "b") == CGSize(width: -110, height: 0))
        #expect(lift.shift(of: "c") == CGSize(width: 110, height: -60))
        lift.land()
        #expect(lift.offset == CGSize(width: 110, height: 60))
    }

    @Test("an item on its way out closes its gap, and opens one again when it comes back")
    func leaves() throws {
        let frames = Dictionary(uniqueKeysWithValues: Self.ids.enumerated().map {
            ($1, CGRect(x: CGFloat($0) * 70, y: 0, width: 60, height: 40))
        })
        var lift = try #require(ReorderLift(Self.ids[0], among: Self.ids, frames: frames, layout: .grid))
        let others = Self.ids.dropFirst()
        lift.move(by: CGSize(width: 0, height: 200), isLeaving: true)
        #expect(others.allSatisfy { lift.shift(of: $0) == CGSize(width: -70, height: 0) })
        lift.move(by: .zero)
        #expect(!lift.isLeaving && others.allSatisfy { lift.shift(of: $0) == .zero })
        lift.move(by: CGSize(width: 0, height: 200), isLeaving: true)
        lift.goBack()
        #expect(!lift.isLeaving && lift.target == Self.ids[0])
    }

    @Test("an item put back lands in its own place, and one without a frame for every neighbour is not lifted")
    func putBack() throws {
        var lift = try Self.lift("c", .row)
        lift.move(by: CGSize(width: -300, height: 0))
        lift.goBack()
        lift.land()
        #expect(lift.target == "c" && lift.offset == .zero && lift.shift(of: "b") == .zero)
        #expect(ReorderLift("a", among: Self.ids, frames: ["a": .zero], layout: .row) == nil)
        #expect(ReorderLift("gone", among: Self.ids, frames: Self.line(.row), layout: .row) == nil)
    }
}
