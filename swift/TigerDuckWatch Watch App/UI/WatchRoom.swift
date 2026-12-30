import SwiftUI

/// Where a class meets, or its name when it has no room.
struct WatchRoom: View {
    let course: WatchCourse
    let font: Font

    var body: some View {
        let isChanged = course.dayChange?.room != nil
        FittedRoom(room: course.roomOrName, isChanged: isChanged, font: font)
            .foregroundStyle(isChanged ? Color.changeInk : course.color)
    }
}

extension WatchCourse {
    var startInk: AnyShapeStyle { ink(changed: dayChange?.start != nil) }
    var timeInk: AnyShapeStyle { ink(changed: dayChange?.start ?? dayChange?.end != nil) }

    private func ink(changed: Bool) -> AnyShapeStyle {
        changed ? AnyShapeStyle(Color.changeInk) : AnyShapeStyle(.secondary)
    }
}
