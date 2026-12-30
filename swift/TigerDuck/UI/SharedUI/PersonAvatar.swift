import SwiftUI

/// A person's picture, or a colored circle with the end of their name. Without a name, as for a
/// student known by their ID alone, the circle is gray.
struct PersonAvatar: View {
    let name: String?
    let studentId: String?
    let size: CGFloat
    var picture: CGImage?

    /// Under this size two characters are too small to read.
    private static let twoCharacterSize: CGFloat = 30

    private var initials: String? { name.flatMap { Self.initials(of: $0, short: size < Self.twoCharacterSize) } }

    private var color: Color { initials == nil ? .gray : Self.color(name: name ?? "", studentId: studentId) }

    /// The same on every page, however each spells the name.
    static func color(name: String, studentId: String?) -> Color {
        TigerDuckTheme.personColor(for: (studentId ?? name).uppercased())
    }

    var body: some View {
        Group {
            if let picture {
                Image(decorative: picture, scale: 1)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Rectangle().fill(color.gradient)
                    if let initials {
                        Text(verbatim: initials)
                            .font(.system(size: size * (initials.count > 1 ? 0.36 : 0.5), weight: .semibold, design: .rounded))
                    } else {
                        Image(systemName: "person.fill").font(.system(size: size * 0.44))
                    }
                }
                .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    /// The last two characters of a Chinese name, which are the given name, or the first letters of
    /// the first and last words of another. The short form is the first character alone.
    static func initials(of name: String, short: Bool = false) -> String? {
        let ideographs = name.filter { $0.unicodeScalars.allSatisfy(\.properties.isIdeographic) }
        if !ideographs.isEmpty { return String(short ? ideographs.prefix(1) : ideographs.suffix(2)) }
        let words = name.split { !$0.isLetter && !$0.isNumber }
        guard let first = words.first?.first else { return nil }
        guard !short, words.count > 1, let last = words.last?.first else { return String(first).uppercased() }
        return (String(first) + String(last)).uppercased()
    }
}
