import SwiftUI

extension DynamicTypeSize {
    var rowLayout: AnyLayout {
        isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: TigerDuckTheme.Spacing.xs))
            : AnyLayout(HStackLayout(spacing: TigerDuckTheme.Spacing.md))
    }
}

enum TigerDuckTheme {
    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    enum CourseFill {
        static let card = 0.3
        static let glass = 0.6
    }

    enum CornerRadius {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 18
    }

    enum Typography {
        static let largeTitle = Font.largeTitle.bold()
        static let title = Font.title2.bold()
        static let headline = Font.headline
        static let body = Font.body
        static let caption = Font.caption
        static let caption2 = Font.caption2
    }

    /// Status and grade tints. The light shades are darker versions of the dark page's pastels,
    /// dark enough to read on their own tinted badge fill over the light cards.
    enum Tint {
        static let green = adaptive(light: 0x196F3D, dark: 0x2ECC71)
        static let blue = adaptive(light: 0x216794, dark: 0x3498DB)
        static let yellow = adaptive(light: 0x785F00, dark: 0xF7DC6F)
        static let coral = adaptive(light: 0xAF3427, dark: 0xFF6B6B)
        static let red = adaptive(light: 0xAF3427, dark: 0xFF7A72)
        static let grey = adaptive(light: 0x576565, dark: 0x95A5A6)
        static let skyBlue = adaptive(light: 0x1F618D, dark: 0x85C1E9)
        static let teal = adaptive(light: 0x0C6D67, dark: 0x4ECDC4)
        static let cyan = adaptive(light: 0x1B6984, dark: 0x45B7D1)
        static let orange = adaptive(light: 0x9C4900, dark: 0xE67E22)
        static let purple = adaptive(light: 0x824B99, dark: 0xBB8FCE)

        fileprivate static func adaptive(light: UInt, dark: UInt) -> Color {
            Color.adaptive(light: Color(hex: light), dark: Color(hex: dark))
        }
    }

    enum Ribbon {
        static let done = Tint.adaptive(light: 0x7CC49A, dark: 0x5FA97F)
        static let late = Tint.adaptive(light: 0xF2BE5C, dark: 0xD6A347)
        static let overdue = Tint.adaptive(light: 0xE88B82, dark: 0xCF7067)
    }

    nonisolated static let coursePaletteHexes: [UInt32] = [
        0xFF6B6B,
        0x4ECDC4,
        0x45B7D1,
        0xF39C12,
        0xDDA0DD,
        0x2ECC71,
        0xE74C3C,
        0x3498DB,
        0xF7DC6F,
        0x9B59B6,
        0x1ABC9C,
        0xE67E22,
        0x85C1E9,
        0xD35400,
        0x27AE60,
        0xC0392B,
        0x8E44AD,
        0x16A085,
        0xF1C40F,
        0x2980B9,
    ]

    private static let personColors: [UInt] = [0x3498DB, 0xE67E22, 0x27AE60, 0x9B59B6, 0xFF6B6B, 0x16A085]

    /// The color of a person's avatar without a picture.
    static func personColor(for person: String) -> Color {
        Color(hex: personColors[Int(fnv1a(person)) % personColors.count])
    }

    /// Moodle's default `coursecolor1` to `coursecolor10`, made readable on the cards.
    /// Its `core_renderer::get_generated_color_for_id` picks `coursecolor{id % 10 + 1}`.
    nonisolated static let moodleCourseColors: [UInt32] = [
        0x81ECEC, 0x74B9FF, 0xA29BFE, 0xDFE6E9, 0x00B894, 0x0984E3, 0xB2BEC3, 0xFDCB6E, 0xFD79A8, 0x6C5CE7,
    ].map { UInt32(AccentContrast.readable($0)) }

    nonisolated static func moodleCourseColor(forCourseId id: Int) -> UInt32 {
        moodleCourseColors[Int(id.magnitude % UInt(moodleCourseColors.count))]
    }

    nonisolated static func moodleCourseColor(forCourseNo courseNo: String) -> UInt32 {
        moodleCourseColor(forCourseId: Int(fnv1a(courseNo)))
    }

    static let courseColors: [Color] = coursePaletteHexes.map { Color(hex: UInt($0)) }

    static func courseColorHex(for courseNo: String) -> String {
        String(format: "#%06X", assignedHex(for: courseNo))
    }

    private static var store: CourseColorStore { .shared }

    static var courseColorMap: [String: UInt32] {
        store.state.snapshot()
    }

    static func ensureAssignments(courses: [SDCourse], for signIn: SignIn) {
        store.ensureAssignments(courses: courses, ids: CourseLookup.moodleCourseIds, for: signIn)
    }

    static func courseColor(for courseNo: String) -> Color {
        Color(hex: UInt(assignedHex(for: courseNo)))
    }

    static func assignedHex(for courseNo: String) -> UInt32 {
        store.hex(for: courseNo, palette: coursePaletteHexes)
    }

    @discardableResult
    static func setColor(hex: UInt32, for courseNo: String, signIn: SignIn) -> [String: UInt32] {
        store.pick(hex & 0xFFFFFF, courseNo: courseNo, palette: coursePaletteHexes, for: signIn)
    }

    @discardableResult
    static func applyColors(_ colors: [(courseNo: String, hex: UInt32)], for signIn: SignIn) -> Bool {
        store.applyColors(colors, palette: coursePaletteHexes, for: signIn)
    }

    nonisolated static func assigning(
        _ hex: UInt32,
        to courseNo: String,
        in map: [String: UInt32],
        palette: [UInt32] = coursePaletteHexes
    ) -> (map: [String: UInt32], changed: [String: UInt32]) {
        ColorState.assigning(hex & 0xFFFFFF, to: courseNo, in: map, palette: palette)
    }

    /// 32-bit FNV-1a over the Unicode scalar values, which for ASCII text is FNV-1a over its UTF-8
    /// bytes.
    nonisolated static func fnv1a(_ text: String) -> UInt32 {
        text.unicodeScalars.reduce(2_166_136_261) { ($0 ^ $1.value) &* 16_777_619 }
    }

    static func snapshot() -> [String: UInt32] {
        store.state.snapshot()
    }

    static func reload() {
        store.reload()
    }

    static func reassignAll(courses: [SDCourse], for signIn: SignIn) {
        store.reassignAll(courses: courses, ids: CourseLookup.moodleCourseIds(), for: signIn)
    }
}
