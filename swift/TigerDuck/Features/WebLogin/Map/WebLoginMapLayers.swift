/// What the map draws under its dot and what over it. Every outline goes under the dot; for a
/// sign-in from somewhere other than Taiwan, Taiwan's outlines are drawn again over it, so a dot
/// beside Kinmen or Matsu never hides any of Taiwan's land. A sign-in from Taiwan keeps its dot on top.
nonisolated enum WebLoginMapLayers {
    static func split<T>(_ outlines: [T], isTaiwan: (T) -> Bool, fromTaiwan: Bool) -> (under: [T], over: [T]) {
        (outlines, fromTaiwan ? [] : outlines.filter(isTaiwan))
    }
}
