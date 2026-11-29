import CoreGraphics

/// Where the dot's label goes: beside the dot, `gap` away, on the first side that stays on the map
/// and covers none of `keepClear`, Taiwan's land when the sign-in is not from Taiwan. The sides, in
/// order: right, left, below and above (centered, then reaching right, then left). With nothing to
/// keep clear and no side on the map, the right one if it fits across, else the left pulled onto it.
/// Nil when every side would cover some of `keepClear`: then the map draws no label, so another
/// place's name never sits on Taiwan.
nonisolated enum WebLoginMapLabel {
    static func place(
        dot: CGPoint, size: CGSize, gap: CGFloat, map: CGSize, keepClear: [CGRect]
    ) -> CGRect? {
        let middleTop = min(max(dot.y - size.height / 2, 0), max(0, map.height - size.height))
        let across = [dot.x - size.width / 2, dot.x - gap / 2, dot.x + gap / 2 - size.width]
            .map { min(max($0, 0), max(0, map.width - size.width)) }
        let sides = [
            CGRect(origin: CGPoint(x: dot.x + gap, y: middleTop), size: size),
            CGRect(origin: CGPoint(x: dot.x - gap - size.width, y: middleTop), size: size),
        ] + [dot.y + gap, dot.y - gap - size.height].flatMap { top in
            across.map { CGRect(origin: CGPoint(x: $0, y: top), size: size) }
        }
        let clear = { (side: CGRect) in !keepClear.contains { overlaps(side, $0) } }
        if let side = sides.first(where: { fits($0, in: map) && clear($0) }) { return side }
        let lastResort = dot.x + gap + size.width <= map.width
            ? sides[0]
            : CGRect(origin: CGPoint(x: max(dot.x - gap - size.width, 0), y: middleTop), size: size)
        return clear(lastResort) ? lastResort : nil
    }

    /// What a label keeps clear of: nothing for a sign-in from Taiwan, whose dot is on Taiwan; for any
    /// other, every Taiwan ring of `rings`, each as the box it covers on `viewport`'s map of `map`
    /// points, so no islet of Taiwan's is missed.
    static func keepClear(_ rings: [MapRing], viewport: MapViewport, map: CGSize, fromTaiwan: Bool) -> [CGRect] {
        guard !fromTaiwan else { return [] }
        return rings.filter(\.kind.isTaiwan).map { ring in
            var (left, top) = (CGFloat.infinity, CGFloat.infinity)
            var (right, bottom) = (-CGFloat.infinity, -CGFloat.infinity)
            for i in 0..<ring.count {
                let x = CGFloat(viewport.x(Double(ring.points[2 * i]), width: map.width))
                let y = CGFloat(viewport.y(Double(ring.points[2 * i + 1]), height: map.height))
                (left, right, top, bottom) = (min(left, x), max(right, x), min(top, y), max(bottom, y))
            }
            return CGRect(x: left, y: top, width: right - left, height: bottom - top)
        }
    }

    /// Open on every side, as two boxes that only touch cover nothing of each other.
    static func overlaps(_ one: CGRect, _ other: CGRect) -> Bool {
        one.minX < other.maxX && other.minX < one.maxX && one.minY < other.maxY && other.minY < one.maxY
    }

    static func fits(_ box: CGRect, in map: CGSize) -> Bool {
        box.minX >= 0 && box.minY >= 0 && box.maxX <= map.width && box.maxY <= map.height
    }
}
