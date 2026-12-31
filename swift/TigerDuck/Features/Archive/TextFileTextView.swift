import SwiftUI

nonisolated struct TextFileStyle: Equatable {
    var fontSize: CGFloat
    var wrapsLines: Bool
    var showsLineNumbers: Bool
    var showsWhitespace: Bool
}

#if os(iOS)
struct TextFileTextView: UIViewRepresentable {
    let lines: TextFileLines
    let style: TextFileStyle

    func makeCoordinator() -> TextFileLayout { TextFileLayout() }

    func makeUIView(context: Context) -> CodeTextView {
        let view = CodeTextView(usingTextLayoutManager: true)
        view.isEditable = false
        view.backgroundColor = .clear
        view.alwaysBounceVertical = true
        view.textContainer.lineFragmentPadding = 0
        view.textLayoutManager?.delegate = context.coordinator
        return view
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: CodeTextView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    func updateUIView(_ view: CodeTextView, context: Context) {
        let layout = context.coordinator
        guard layout.lines?.text !== lines.text || layout.style != style else { return }
        let sideways = view.contentOffset.x
        let edge = CGPoint(x: 0, y: view.contentOffset.y + view.adjustedContentInset.top + 1)
        let top = layout.lines == nil ? nil : view.closestPosition(to: edge).map { view.offset(from: view.beginningOfDocument, to: $0) }
        let selection = view.selectedRange
        layout.use(lines, style)
        view.textContainerInset = UIEdgeInsets(
            top: TigerDuckTheme.Spacing.lg, left: TigerDuckTheme.Spacing.lg + layout.gutter,
            bottom: TigerDuckTheme.Spacing.lg, right: TigerDuckTheme.Spacing.lg
        )
        view.attributedText = nil
        view.textContainer.widthTracksTextView = style.wrapsLines
        view.fitContainer()
        view.attributedText = layout.shown
        view.selectedRange = selection
        if let top { view.showAtTop(top, sideways: style.wrapsLines ? 0 : sideways) }
    }
}

final class CodeTextView: UITextView {
    var selectedFileText: String {
        TextFileLines.copied(attributedText.attributedSubstring(from: selectedRange))
    }

    override func copy(_ sender: Any?) {
        Pasteboard.copy(selectedFileText)
    }

    /// UITextView keeps its own width even when its container is wider.
    override var contentSize: CGSize {
        get { super.contentSize }
        set { super.contentSize = CGSize(width: max(newValue.width, usedWidth), height: newValue.height) }
    }

    override func layoutSubviews() {
        fitContainer()
        super.layoutSubviews()
        if contentSize.width < usedWidth { contentSize.width = usedWidth }
    }

    /// UITextView narrows the container to its own width when it gets its first size, and leaves it
    /// wide when `widthTracksTextView` is turned on again.
    func fitContainer() {
        let width = textContainer.widthTracksTextView
            ? max(0, bounds.width - textContainerInset.left - textContainerInset.right) : Self.unwrappedWidth
        if textContainer.size.width != width { textContainer.size.width = width }
    }

    func showAtTop(_ character: Int, sideways: CGFloat) {
        guard let manager = textLayoutManager else { return }
        layoutIfNeeded()
        contentOffset = CGPoint(x: sideways, y: -adjustedContentInset.top)
        if character > 0, let location = manager.location(manager.documentRange.location, offsetBy: character) {
            let origin = textContainerInset.top - adjustedContentInset.top
            contentOffset.y = manager.textViewportLayoutController.relocateViewport(to: location) + origin
            for _ in 0..<4 {
                layoutIfNeeded()
                let y = manager.lineTop(at: location) + origin
                if abs(contentOffset.y - y) < 1 { break }
                contentOffset.y = y
            }
        }
        layoutIfNeeded()
        let end = CGPoint(
            x: contentSize.width - bounds.width, y: contentSize.height + adjustedContentInset.bottom - bounds.height
        )
        contentOffset = CGPoint(
            x: max(0, min(contentOffset.x, end.x)), y: max(-adjustedContentInset.top, min(contentOffset.y, end.y))
        )
    }

    private static let unwrappedWidth: CGFloat = 10_000_000

    private var usedWidth: CGFloat {
        guard !textContainer.widthTracksTextView, let used = textLayoutManager?.usageBoundsForTextContainer.maxX else { return 0 }
        return used + textContainerInset.left + textContainerInset.right
    }
}

private typealias PlatformFont = UIFont
private typealias PlatformColor = UIColor
#else
struct TextFileTextView: NSViewRepresentable {
    let lines: TextFileLines
    let style: TextFileStyle

    func makeCoordinator() -> TextFileLayout { TextFileLayout() }

    func makeNSView(context: Context) -> NSScrollView {
        let view = CodeTextView(usingTextLayoutManager: true)
        view.isEditable = false
        view.drawsBackground = false
        view.isVerticallyResizable = true
        view.maxSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        view.textContainer?.lineFragmentPadding = 0
        view.textLayoutManager?.delegate = context.coordinator
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.documentView = view
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let layout = context.coordinator
        guard let view = scrollView.documentView as? CodeTextView, layout.lines?.text !== lines.text || layout.style != style else { return }
        let top = layout.lines == nil ? nil : view.characterIndexForInsertion(at: CGPoint(x: 0, y: scrollView.contentView.bounds.minY))
        let sideways = scrollView.contentView.bounds.minX
        let selection = view.selectedRanges
        layout.use(lines, style)
        view.gutter = layout.gutter
        view.textContainerInset = CGSize(width: TigerDuckTheme.Spacing.lg + layout.gutter / 2, height: TigerDuckTheme.Spacing.lg)
        view.isHorizontallyResizable = !style.wrapsLines
        view.autoresizingMask = style.wrapsLines ? .width : []
        view.textContainer?.widthTracksTextView = style.wrapsLines
        if style.wrapsLines {
            view.setFrameSize(CGSize(width: scrollView.contentSize.width, height: view.frame.height))
        } else {
            view.textContainer?.size.width = 10_000_000
        }
        view.textStorage?.setAttributedString(layout.shown)
        view.selectedRanges = selection
        guard let top, top > 0, let manager = view.textLayoutManager,
              let line = manager.location(manager.documentRange.location, offsetBy: top),
              let above = NSTextRange(location: manager.documentRange.location, end: line) else { return }
        manager.ensureLayout(for: above)
        let y = manager.lineTop(at: line) + view.textContainerOrigin.y
        view.setFrameSize(CGSize(width: view.frame.width, height: max(view.frame.height, y + scrollView.contentSize.height)))
        view.scroll(CGPoint(x: style.wrapsLines ? 0 : sideways, y: y))
    }
}

private final class CodeTextView: NSTextView {
    var gutter: CGFloat = 0

    override var textContainerOrigin: CGPoint {
        CGPoint(x: TigerDuckTheme.Spacing.lg + gutter, y: TigerDuckTheme.Spacing.lg)
    }

    override func copy(_ sender: Any?) {
        let selected = selectedRanges.compactMap { attributedSubstring(forProposedRange: $0.rangeValue, actualRange: nil) }
        Pasteboard.copy(selected.map(TextFileLines.copied).joined(separator: "\n"))
    }
}

private typealias PlatformFont = NSFont
private typealias PlatformColor = NSColor
#endif

private extension NSTextLayoutManager {
    func lineTop(at location: any NSTextLocation) -> CGFloat {
        guard let paragraph = textLayoutFragment(for: location) else { return 0 }
        let line = paragraph.textLineFragment(for: location, isUpstreamAffinity: false)
        return paragraph.layoutFragmentFrame.minY + (line?.typographicBounds.minY ?? 0)
    }
}

nonisolated final class TextFileLayout: NSObject, NSTextLayoutManagerDelegate {
    private(set) var lines: TextFileLines?
    private(set) var style: TextFileStyle?
    private(set) var shown = NSAttributedString()
    private(set) var gutter: CGFloat = 0
    private(set) var tabWidth: CGFloat = 0
    private var numberAttributes: [NSAttributedString.Key: Any] = [:]

    func use(_ lines: TextFileLines, _ style: TextFileStyle) {
        self.lines = lines
        self.style = style
        let font = PlatformFont.monospacedSystemFont(ofSize: style.fontSize, weight: .regular)
        let digit = NSAttributedString(string: "8", attributes: [.font: font]).size().width
        numberAttributes = [.font: font, .foregroundColor: PlatformColor(.textSecondary)]
        gutter = style.showsLineNumbers ? digit * CGFloat(String(lines.numbers.count).count) + TigerDuckTheme.Spacing.md : 0
        tabWidth = digit * 4
        let paragraph = NSMutableParagraphStyle()
        paragraph.tabStops = []
        paragraph.defaultTabInterval = tabWidth
        paragraph.baseWritingDirection = .leftToRight
        let text = NSMutableAttributedString(attributedString: lines.text)
        let all = NSRange(0..<text.length)
        text.addAttributes([.font: font, .paragraphStyle: paragraph], range: all)
        text.enumerateAttribute(.foregroundColor, in: all) { value, range, _ in
            if value == nil { text.addAttribute(.foregroundColor, value: PlatformColor(.textPrimary), range: range) }
        }
        shown = text
    }

    func number(at start: Int) -> CTLine? {
        guard style?.showsLineNumbers == true, let number = lines?.numbers[start] else { return nil }
        return CTLineCreateWithAttributedString(NSAttributedString(string: "\(number)", attributes: numberAttributes))
    }

    func textLayoutManager(
        _ manager: NSTextLayoutManager, textLayoutFragmentFor location: any NSTextLocation, in element: NSTextElement
    ) -> NSTextLayoutFragment {
        let line = CodeLine(textElement: element, range: element.elementRange)
        line.layout = self
        return line
    }
}

nonisolated final class CodeLine: NSTextLayoutFragment {
    weak var layout: TextFileLayout?

    private var gutter: CGFloat { layout?.gutter ?? 0 }

    override var renderingSurfaceBounds: CGRect {
        super.renderingSurfaceBounds.union(CGRect(x: -gutter, y: 0, width: gutter, height: layoutFragmentFrame.height))
    }

    override func draw(at point: CGPoint, in context: CGContext) {
        super.draw(at: point, in: context)
        drawNumber(at: point, in: context)
        if layout?.style?.showsWhitespace == true { drawMarks(at: point, in: context) }
    }

    private func drawNumber(at point: CGPoint, in context: CGContext) {
        guard let manager = textLayoutManager, let first = textLineFragments.first,
              let number = layout?.number(at: manager.offset(from: manager.documentRange.location, to: rangeInElement.location)) else { return }
        context.saveGState()
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = CGPoint(
            x: point.x - TigerDuckTheme.Spacing.md - CTLineGetTypographicBounds(number, nil, nil, nil),
            y: point.y + first.typographicBounds.minY + first.glyphOrigin.y
        )
        CTLineDraw(number, context)
        context.restoreGState()
    }

    private func drawMarks(at point: CGPoint, in context: CGContext) {
        let marks = CGMutablePath()
        let tabWidth = layout?.tabWidth ?? 0
        var ascent: CGFloat = 0
        for line in textLineFragments {
            let text = line.attributedString.string as NSString
            ascent = max(ascent, line.glyphOrigin.y)
            for index in line.characterRange.location..<NSMaxRange(line.characterRange) {
                let unit = text.character(at: index)
                guard unit == 0x09 || Unicode.Scalar(unit)?.properties.generalCategory == .spaceSeparator else { continue }
                let edges = [line.locationForCharacter(at: index).x, line.locationForCharacter(at: index + 1).x].sorted()
                let (start, end) = (edges[0], edges[1])
                guard end - start <= tabWidth + 1 else { continue }
                let y = point.y + line.typographicBounds.minY + line.glyphOrigin.y * 0.7
                let x = point.x + line.typographicBounds.minX
                if unit == 0x09 {
                    let inset = min(line.glyphOrigin.y, end - start) / 4
                    let (tail, tip) = (x + start + inset, x + end - inset)
                    marks.addLines(between: [CGPoint(x: tail, y: y), CGPoint(x: tip, y: y)])
                    marks.addLines(between: [CGPoint(x: tip - inset, y: y - inset), CGPoint(x: tip, y: y), CGPoint(x: tip - inset, y: y + inset)])
                } else {
                    marks.addLines(between: [CGPoint(x: x + (start + end) / 2, y: y), CGPoint(x: x + (start + end) / 2, y: y)])
                }
            }
        }
        context.saveGState()
        context.addPath(marks)
        context.setStrokeColor(PlatformColor(.textSecondary.opacity(0.7)).cgColor)
        context.setLineWidth(max(1, ascent * 0.12))
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.strokePath()
        context.restoreGState()
    }
}
