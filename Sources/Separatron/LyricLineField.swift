import AppKit
import SwiftUI

/// How a line of lyrics lies out in the editor. The text view and the layout
/// of its chords measure with the same font and wrapping, so each chord sits
/// over its word, and the words stay put when the line is clicked.
enum LyricLineText {
    /// The words: the system's large title, medium.
    static let font = NSFont.systemFont(ofSize: NSFont.preferredFont(forTextStyle: .largeTitle).pointSize, weight: .medium)
    /// The room above each line of words, for the chords: a chord's height.
    static let chordBand: CGFloat = {
        let chord = NSFont.systemFont(ofSize: NSFont.preferredFont(forTextStyle: .title3).pointSize, weight: .semibold)
        return ceil(NSLayoutManager().defaultLineHeight(for: chord))
    }()
    static let lineHeight = ceil(NSLayoutManager().defaultLineHeight(for: font))

    /// The text's look. A wrapped line leaves the chord band above the next one.
    static var attributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = chordBand
        return [.font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph]
    }

    struct Measure {
        /// Each word's left edge, and the top of the chord band over it.
        var words: [CGPoint]
        /// The left edge of each letter of each word.
        var letters: [[CGFloat]]
        /// Each word's right edge.
        var wordEnds: [CGFloat]
        /// The end of the last word, and the top of the chord band over it.
        var end: CGPoint
        /// The text's height, without the chord band over the first line.
        var height: CGFloat
    }

    /// Where the words fall in a text view of this width.
    static func measure(_ text: String, width: CGFloat) -> Measure {
        let storage = NSTextStorage(string: text, attributes: attributes)
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: max(width, 1), height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)

        func box(_ range: NSRange) -> CGRect {
            layout.boundingRect(forGlyphRange: layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil), in: container)
        }
        func top(_ range: NSRange) -> CGFloat {
            let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            return glyphs.length > 0 ? layout.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil).minY : 0
        }
        let found = text.ranges(of: /\S+/)
        let ranges = found.map { NSRange($0, in: text) }
        let words = ranges.map { CGPoint(x: box($0).minX, y: top($0)) }
        let letters = found.map { range in
            text[range].indices.map { box(NSRange($0..<text.index(after: $0), in: text)).minX }
        }
        let wordEnds = ranges.map { box($0).maxX }
        let end = ranges.last.map { CGPoint(x: box($0).maxX, y: top($0)) } ?? .zero
        let lastTop = text.isEmpty ? 0 : top(NSRange(location: (text as NSString).length - 1, length: 1))
        return Measure(words: words, letters: letters, wordEnds: wordEnds, end: end, height: lastTop + lineHeight)
    }
}

/// Where a view goes in a line of the editor: over a word, or after the line.
nonisolated enum LinePlace: LayoutValueKey {
    static let defaultValue = Place.text

    enum Place: Equatable {
        /// The text view.
        case text
        /// Over a letter of a word. A chord pushes the next one on so they
        /// never overlap; a + does not.
        case word(Int, letter: Int, pushes: Bool)
        /// After the line's last word, in a row.
        case after
    }
}

/// A line of lyrics in the editor: its text view, with the chords over its words.
struct LyricLineLayout: Layout {
    let text: String

    struct Cache {
        var text: String = ""
        var width: CGFloat = -1
        var measure: LyricLineText.Measure?
    }

    func makeCache(subviews: Subviews) -> Cache { Cache() }

    // SwiftUI lays out on the main thread.
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let width = proposal.width ?? 10_000
        let height = MainActor.assumeIsolated { arrange(subviews, width: width, cache: &cache).height }
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let arranged = MainActor.assumeIsolated { arrange(subviews, width: bounds.width, cache: &cache) }
        for (index, point) in arranged.points.enumerated() {
            let size = index == arranged.textIndex ? ProposedViewSize(width: bounds.width, height: arranged.textHeight) : .unspecified
            subviews[index].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: size)
        }
    }

    @MainActor private func arrange(_ subviews: Subviews, width: CGFloat, cache: inout Cache) -> (points: [CGPoint], height: CGFloat, textIndex: Int?, textHeight: CGFloat) {
        let band = LyricLineText.chordBand
        let measure: LyricLineText.Measure
        if let cached = cache.measure, cache.text == text, cache.width == width {
            measure = cached
        } else {
            measure = LyricLineText.measure(text, width: width)
            cache.text = text
            cache.width = width
            cache.measure = measure
        }
        var points = Array(repeating: CGPoint.zero, count: subviews.count)
        var textIndex: Int?
        // How far the chords reach in each band, by the band's top.
        var reach: [CGFloat: CGFloat] = [:]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            switch subviews[index][LinePlace.self] {
            case .text:
                textIndex = index
                points[index] = CGPoint(x: 0, y: band)
            case .word(let word, let letter, let pushes):
                var anchor = measure.words[safe: word] ?? measure.end
                if let x = measure.letters[safe: word]?[safe: letter] { anchor.x = x }
                let x = max(anchor.x, reach[anchor.y] ?? 0)
                points[index] = CGPoint(x: x, y: anchor.y + band - size.height)
                if pushes { reach[anchor.y] = x + size.width + Space.sm }
            case .after:
                break
            }
        }
        // After the line: in the band over its last words, then in rows below it.
        var height = band + measure.height
        var x = max(measure.end.x + Space.xl, reach[measure.end.y] ?? 0)
        var top = measure.end.y
        for index in subviews.indices where subviews[index][LinePlace.self] == .after {
            let size = subviews[index].sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 {
                top = height + Space.sm - band
                height += Space.sm + band
                x = 0
            }
            points[index] = CGPoint(x: x, y: top + band - size.height)
            x += size.width + Space.lg
        }
        return (points, height, textIndex, measure.height)
    }
}

/// The words of a line, always ready to type in: a click puts the caret where
/// it lands. Return or a click elsewhere keeps the words, Esc puts them back.
struct LyricLineField: NSViewRepresentable {
    let text: String
    let label: String
    /// True to take the keyboard (a line just inserted, cut, or joined).
    let wantsFocus: Bool
    /// Where the caret goes then (UTF-16), nil at the end.
    var focusCaret: Int?
    let onFocus: () -> Void
    let onType: (String) -> Void
    let onBlur: () -> Void
    let onCancel: () -> Void
    let onInsertLine: () -> Void
    let onDeleteLine: () -> Void
    /// Return: the text as typed, and the caret (UTF-16) where it is cut.
    let onSplit: (String, Int) -> Void
    /// Delete at the start: this line goes to the end of the one above.
    let onJoinAbove: () -> Void
    /// Forward Delete at the end: the line below comes to the end of this one.
    let onJoinBelow: () -> Void

    func makeNSView(context: Context) -> LyricLineTextView {
        let view = LyricLineTextView(usingTextLayoutManager: false)
        view.delegate = context.coordinator
        view.isRichText = false
        view.importsGraphics = false
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.focusRingType = .none
        view.allowsUndo = true
        view.isContinuousSpellCheckingEnabled = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.typingAttributes = LyricLineText.attributes
        view.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: LyricLineText.attributes))
        return view
    }

    func updateNSView(_ view: LyricLineTextView, context: Context) {
        context.coordinator.parent = self
        view.setAccessibilityLabel(label)
        view.onFocus = { context.coordinator.parent.onFocus() }
        view.onBlur = { context.coordinator.parent.onBlur() }
        // The words from the draft, unless they are being typed.
        if !view.isFocused, view.string != text {
            view.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: LyricLineText.attributes))
        }
        if wantsFocus, !view.isFocused { view.takeFocus(at: focusCaret) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: LyricLineTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 10_000
        return CGSize(width: width, height: proposal.height ?? LyricLineText.measure(text, width: width).height)
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: LyricLineField

        init(parent: LyricLineField) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.onType(view.string)
        }

        func textView(_ view: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                parent.onSplit(view.string, view.selectedRange().location)
                return true
            case #selector(NSResponder.deleteBackward(_:)) where view.selectedRange() == NSRange(location: 0, length: 0):
                parent.onJoinAbove()
                return true
            case #selector(NSResponder.deleteForward(_:))
                where view.selectedRange() == NSRange(location: (view.string as NSString).length, length: 0):
                parent.onJoinBelow()
                return true
            case #selector(NSResponder.insertTab(_:)):
                view.window?.makeFirstResponder(nil)
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                parent.onCancel()
                view.window?.makeFirstResponder(nil)
                return true
            default:
                return false
            }
        }

        func textView(_ view: NSTextView, menu: NSMenu, for event: NSEvent, at charIndex: Int) -> NSMenu? {
            let insert = NSMenuItem(title: String(localized: "Insert Line Below"), action: #selector(insertLine), keyEquivalent: "")
            let delete = NSMenuItem(title: String(localized: "Delete Line"), action: #selector(deleteLine), keyEquivalent: "")
            insert.target = self
            delete.target = self
            menu.insertItem(insert, at: 0)
            menu.insertItem(delete, at: 1)
            menu.insertItem(.separator(), at: 2)
            return menu
        }

        @objc private func insertLine() { parent.onInsertLine() }
        @objc private func deleteLine() { parent.onDeleteLine() }
    }
}

/// The text view of a line: tells when it gets and loses the keyboard.
final class LyricLineTextView: NSTextView {
    var onFocus: (() -> Void)?
    var onBlur: (() -> Void)?
    private var focusPending = false
    private var focusCaret: Int?
    /// The lines on screen, so the one taking the keyboard can quiet the others.
    private static let onScreen = NSHashTable<LyricLineTextView>.weakObjects()

    var isFocused: Bool { window?.firstResponder === self }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became {
            // One caret at a time, whatever left one behind on another line.
            for line in Self.onScreen.allObjects where line !== self { line.hideCaret() }
            onFocus?()
        }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned {
            undoManager?.removeAllActions(withTarget: self)
            if let textStorage { undoManager?.removeAllActions(withTarget: textStorage) }
            onBlur?()
            // Once the window has another first responder: no caret or
            // selection left behind. Done now, the caret would blink again.
            DispatchQueue.main.async { [weak self] in self?.hideCaret() }
        }
        return resigned
    }

    /// No caret and no selection, unless this line has the keyboard.
    func hideCaret() {
        guard !isFocused else { return }
        if selectedRange().length > 0 { setSelectedRange(NSRange(location: selectedRange().location, length: 0)) }
        updateInsertionPointStateAndRestartTimer(false)
        for indicator in subviews.compactMap({ $0 as? NSTextInsertionIndicator }) { indicator.displayMode = .hidden }
    }

    /// Takes the keyboard once it is in a window, with the caret there (UTF-16), or at the end.
    func takeFocus(at caret: Int? = nil) {
        focusPending = true
        focusCaret = caret
        DispatchQueue.main.async { [weak self] in self?.focusIfPending() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { Self.onScreen.remove(self) } else { Self.onScreen.add(self) }
        focusIfPending()
    }

    private func focusIfPending() {
        guard focusPending, let window else { return }
        focusPending = false
        window.makeFirstResponder(self)
        let length = (string as NSString).length
        setSelectedRange(NSRange(location: min(focusCaret ?? length, length), length: 0))
    }
}
