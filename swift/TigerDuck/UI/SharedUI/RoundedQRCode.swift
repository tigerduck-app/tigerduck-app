import CoreImage.CIFilterBuiltins
import SwiftUI

nonisolated enum QRCodeImage {
    /// Core Image leaves one module of light margin, and the QR code standard asks for four.
    private static let extraMargin: CGFloat = 3
    /// Creating one compiles Core Image's Metal pipeline.
    private static let context = CIContext()

    /// One pixel to a module. Core Image writes a text in upper case in alphanumeric mode, the
    /// smallest symbol for it.
    static func image(for text: String, correctionLevel: String = "M") -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = correctionLevel
        guard let symbol = filter.outputImage else { return nil }
        let bounds = symbol.extent.insetBy(dx: -extraMargin, dy: -extraMargin)
        return context.createCGImage(symbol.composited(over: CIImage(color: .white).cropped(to: bounds)), from: bounds)
    }
}

/// A QR code with joined, rounded modules.
nonisolated struct RoundedQRCode {
    /// The white card around a code, as shares of the code's side.
    static let cardMargin: CGFloat = 0.127
    static let cardCorner: CGFloat = 0.17
    private static let finder = 7

    private let modules: [[Bool]]
    /// The modules of a side left out in the middle.
    private let hole: Int

    /// Nil for a text no code can hold.
    init?(_ text: String, correctionLevel: String = "M", emptyMiddle share: Double = 0) {
        guard let image = QRCodeImage.image(for: text, correctionLevel: correctionLevel) else { return nil }
        let count = image.width
        var pixels = [UInt8](repeating: 255, count: count * count)
        let isDrawn = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: count, height: count, bitsPerComponent: 8, bytesPerRow: count,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: count, height: count))
            return true
        }
        guard isDrawn else { return nil }
        let rows = (0..<count).map { row in (0..<count).map { pixels[row * count + $0] < 128 } }
        guard let first = rows.firstIndex(where: { $0.contains(true) }), let last = rows.lastIndex(where: { $0.contains(true) }) else {
            return nil
        }
        modules = rows[first...last].map { Array($0[first...last]) }
        hole = share > 0 ? Int((Double(modules.count) * share).rounded()) | 1 : 0
    }

    private var count: Int { modules.count }

    /// The side of what fits in the empty middle with half a module around it.
    func middleSide(ofCode side: CGFloat) -> CGFloat {
        side / CGFloat(count) * CGFloat(max(0, hole - 1))
    }

    func path(side: CGFloat) -> Path {
        let unit = side / CGFloat(count)
        var path = joinedModules(unit)
        for (row, column) in [(0, 0), (0, count - Self.finder), (count - Self.finder, 0)] {
            let size = unit * CGFloat(Self.finder)
            let frame = CGRect(x: CGFloat(column) * unit, y: CGFloat(row) * unit, width: size, height: size)
            let ring = Path(roundedRect: frame.insetBy(dx: unit / 2, dy: unit / 2), cornerRadius: unit * 1.9, style: .continuous)
            path.addPath(ring.strokedPath(StrokeStyle(lineWidth: unit)))
            path.addPath(Path(roundedRect: frame.insetBy(dx: unit * 2, dy: unit * 2), cornerRadius: unit * 0.95, style: .continuous))
        }
        return path
    }

    private func isFinder(_ row: Int, _ column: Int) -> Bool {
        let nearTop = row < Self.finder, nearLeft = column < Self.finder
        return (nearTop && (nearLeft || column >= count - Self.finder)) || (nearLeft && row >= count - Self.finder)
    }

    private func isDark(_ row: Int, _ column: Int) -> Bool {
        let middle = ((count - hole) / 2)..<((count + hole) / 2)
        return modules.indices.contains(row) && modules.indices.contains(column) && modules[row][column]
            && !isFinder(row, column) && !(middle.contains(row) && middle.contains(column))
    }

    private func joinedModules(_ unit: CGFloat) -> Path {
        var path = Path()
        let radius = unit * 0.5
        for row in 0..<count {
            for column in 0..<count where isDark(row, column) {
                let up = isDark(row - 1, column), down = isDark(row + 1, column)
                let left = isDark(row, column - 1), right = isDark(row, column + 1)
                let shape = UnevenRoundedRectangle(
                    topLeadingRadius: up || left ? 0 : radius, bottomLeadingRadius: down || left ? 0 : radius,
                    bottomTrailingRadius: down || right ? 0 : radius, topTrailingRadius: up || right ? 0 : radius
                )
                // The sliver over the module's edge closes the hairline between two joined ones.
                let frame = CGRect(x: CGFloat(column) * unit, y: CGFloat(row) * unit, width: unit + 0.15, height: unit + 0.15)
                path.addPath(shape.path(in: frame))
            }
        }
        return path
    }
}

#if os(iOS)
nonisolated extension RoundedQRCode {
    /// About what the largest card takes in pixels.
    private static let cardPixels: CGFloat = 1024

    /// The code on its white card, with clear corners. `HDRQRCodeImage` brightens the white as it
    /// draws, since Core Image clamps it and SwiftUI does not tag synthetic images as HDR.
    func card() -> UIImage {
        let side = Self.cardPixels
        let codeSide = side / (1 + 2 * Self.cardMargin)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { renderer in
            let context = renderer.cgContext
            let card = Path(
                roundedRect: CGRect(x: 0, y: 0, width: side, height: side), cornerRadius: codeSide * Self.cardCorner, style: .continuous
            )
            context.setFillColor(gray: 1, alpha: 1)
            context.addPath(card.cgPath)
            context.fillPath()
            context.translateBy(x: codeSide * Self.cardMargin, y: codeSide * Self.cardMargin)
            context.setFillColor(gray: 0, alpha: 1)
            context.addPath(path(side: codeSide).cgPath)
            context.fillPath()
        }
    }
}
#endif
