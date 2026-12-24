import Foundation
import TigerDuckCore

struct TimeSliderLayout {
    private(set) var lanes: [String: TimeSliderLane] = [:]
    private var anchors: [(time: Date, x: CGFloat)] = []
    private(set) var marks: [Mark] = []

    init(items: [TimeSliderItem] = []) {
        lanes = Self.lanes(for: items)
        anchors = Self.anchors(for: items)
        marks = Self.marks(along: anchors)
    }

    private static func anchors(for slots: [TimeSliderItem]) -> [(time: Date, x: CGFloat)] {
        let intervals = busyIntervals(slots)
        guard !intervals.isEmpty else { return [] }

        let ppm = TimeSliderMetrics.pointsPerMinute
        let refMin = TimeSliderMetrics.logarithmicReferenceMinutes
        let minGap = TimeSliderMetrics.minimumGapPoints
        let maxGap = TimeSliderMetrics.maximumGapPoints
        let dayGap = TimeSliderMetrics.dayBoundaryGapPoints

        var result: [(time: Date, x: CGFloat)] = []
        var x: CGFloat = 0

        let paddingBefore = compressedGapWidth(
            minutes: 60, refMin: refMin, ppm: ppm, minGap: minGap, maxGap: maxGap
        )
        result.append((time: intervals[0].start.addingTimeInterval(-3600), x: x))
        x += paddingBefore

        for (i, slot) in intervals.enumerated() {
            result.append((time: slot.start, x: x))

            let durationMin = slot.end.timeIntervalSince(slot.start) / 60
            x += CGFloat(durationMin) * ppm

            result.append((time: slot.end, x: x))

            if i + 1 < intervals.count {
                let next = intervals[i + 1]
                let gapMin = next.start.timeIntervalSince(slot.end) / 60

                let calendar = TaipeiTime.calendar
                let crossesDay = !calendar.isDate(slot.date, inSameDayAs: next.date)

                if crossesDay {
                    x += dayGap
                } else {
                    x += compressedGapWidth(
                        minutes: gapMin, refMin: refMin, ppm: ppm, minGap: minGap, maxGap: maxGap
                    )
                }
            }
        }

        let paddingAfter = compressedGapWidth(
            minutes: 60, refMin: refMin, ppm: ppm, minGap: minGap, maxGap: maxGap
        )
        x += paddingAfter
        if let last = intervals.last {
            result.append((time: last.end.addingTimeInterval(3600), x: x))
        }

        return result
    }

    private static func busyIntervals(_ slots: [TimeSliderItem]) -> [(start: Date, end: Date, date: Date)] {
        var result: [(start: Date, end: Date, date: Date)] = []
        for slot in slots {
            if let last = result.last, slot.start <= last.end {
                result[result.count - 1].end = max(last.end, slot.end)
            } else {
                result.append((start: slot.start, end: slot.end, date: slot.date))
            }
        }
        return result
    }

    static func lanes(for slots: [TimeSliderItem]) -> [String: TimeSliderLane] {
        var lanes: [String: TimeSliderLane] = [:]
        var group: [TimeSliderItem] = []
        var groupEnd = Date.distantPast
        func assignGroup() {
            guard group.count > 1 else { return }
            let assigned = OverlapLanes.assign(group.map { (start: $0.start, end: $0.end) })
            for (slot, lane) in zip(group, assigned.lanes) {
                lanes[slot.id] = TimeSliderLane(lane: lane, count: assigned.count)
            }
        }
        let byStart = slots.enumerated().sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }
        for slot in byStart.map(\.element) {
            if slot.start < groupEnd {
                group.append(slot)
                groupEnd = max(groupEnd, slot.end)
            } else {
                assignGroup()
                group = [slot]
                groupEnd = slot.end
            }
        }
        assignGroup()
        return lanes
    }

    private static func compressedGapWidth(
        minutes: Double, refMin: Double, ppm: CGFloat, minGap: CGFloat, maxGap: CGFloat
    ) -> CGFloat {
        guard minutes > 0 else { return minGap }
        let linear = CGFloat(minutes) * ppm
        let compressed = CGFloat(log(1 + minutes / refMin)) * ppm * CGFloat(refMin)
        let width = min(linear, compressed)
        return min(max(width, minGap), maxGap)
    }

    func x(for time: Date) -> CGFloat {
        guard anchors.count >= 2 else { return 0 }

        if time <= anchors.first!.time {
            let dist = anchors.first!.time.timeIntervalSince(time) / 60
            return anchors.first!.x - CGFloat(dist) * TimeSliderMetrics.pointsPerMinute
        }

        if time >= anchors.last!.time {
            let dist = time.timeIntervalSince(anchors.last!.time) / 60
            return anchors.last!.x + CGFloat(dist) * TimeSliderMetrics.pointsPerMinute
        }

        for i in 0..<anchors.count - 1 {
            let a = anchors[i]
            let b = anchors[i + 1]
            if time >= a.time && time <= b.time {
                let totalSec = b.time.timeIntervalSince(a.time)
                guard totalSec > 0 else { return a.x }
                let fraction = CGFloat(time.timeIntervalSince(a.time) / totalSec)
                return a.x + fraction * (b.x - a.x)
            }
        }

        return 0
    }

    func time(for x: CGFloat, fallback: Date) -> Date {
        guard anchors.count >= 2 else { return fallback }

        if x <= anchors.first!.x {
            let dist = anchors.first!.x - x
            let minutes = Double(dist / TimeSliderMetrics.pointsPerMinute)
            return anchors.first!.time.addingTimeInterval(-minutes * 60)
        }

        if x >= anchors.last!.x {
            let dist = x - anchors.last!.x
            let minutes = Double(dist / TimeSliderMetrics.pointsPerMinute)
            return anchors.last!.time.addingTimeInterval(minutes * 60)
        }

        for i in 0..<anchors.count - 1 {
            let a = anchors[i]
            let b = anchors[i + 1]
            if x >= a.x && x <= b.x {
                let totalX = b.x - a.x
                guard totalX > 0 else { return a.time }
                let fraction = Double((x - a.x) / totalX)
                let totalSec = b.time.timeIntervalSince(a.time)
                return a.time.addingTimeInterval(fraction * totalSec)
            }
        }

        return fallback
    }
}

extension TimeSliderLayout {
    struct Mark: Equatable {
        let time: Date
        let x: CGFloat
        let isLong: Bool
    }

    func mark(atOrBefore time: Date) -> Mark? {
        marks.last { $0.time <= time }
    }

    private static func marks(along anchors: [(time: Date, x: CGFloat)]) -> [Mark] {
        guard let first = anchors.first, let last = anchors.last else { return [] }
        let margin = TimeInterval(TimeSliderMetrics.timelineDayRadius) * 24 * 3600
        let width = CGFloat(margin / 60) * TimeSliderMetrics.pointsPerMinute
        let ends = [(time: first.time - margin, x: first.x - width)] + anchors + [(time: last.time + margin, x: last.x + width)]
        return zip(ends, ends.dropFirst()).reduce(into: []) { result, ends in
            let previous = result.last?.x ?? -.infinity
            result += marks(from: ends.0, to: ends.1).drop { $0.x - previous < TimeSliderMetrics.minimumMarkerSpacing }
        }
    }

    /// A night is drawn as wide as three quarters of an hour of class, so its marks stand for more
    /// time each, far enough apart to be told from each other and from the first in the next class.
    private static func marks(from start: (time: Date, x: CGFloat), to end: (time: Date, x: CGFloat)) -> [Mark] {
        let minutes = end.time.timeIntervalSince(start.time) / 60
        guard minutes > 0 else { return [] }
        let pointsPerMinute = (end.x - start.x) / CGFloat(minutes)
        let spacing = TimeSliderMetrics.minimumMarkerSpacing
        let scales = TimeSliderMetrics.markerScales
        guard let index = scales.firstIndex(where: { CGFloat($0.minutes) * pointsPerMinute >= spacing }) else { return [] }
        let scale = scales[index]
        let midnight = TaipeiTime.calendar.startOfDay(for: start.time)
        let offset = start.time.timeIntervalSince(midnight) / 60
        let first = (offset / scale.minutes).rounded(.up) * scale.minutes
        let margin = index == 0 ? 0 : Double(spacing / pointsPerMinute)
        return stride(from: first, to: offset + minutes - margin, by: scale.minutes).map { minute in
            let distance = CGFloat(minute - offset) * pointsPerMinute
            let isLong = minute.truncatingRemainder(dividingBy: scale.longMinutes) == 0
            return Mark(time: midnight.addingTimeInterval(minute * 60), x: start.x + distance, isLong: isLong)
        }
    }
}

struct TimeSliderLane: Equatable {
    let lane: Int
    let count: Int
}
