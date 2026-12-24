/**
 * File: MathSnippetFormulaHelp.swift
 * ----------------------------------
 * Layer: UI
 * Description: What an editor shows for the formula the cursor is in: its brackets in color and a preview beside it.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import GraphiteCore

#if canImport(UIKit)
typealias MathSnippetTextView = UITextView
#else
typealias MathSnippetTextView = NSTextView
#endif

/// Follows the cursor of one editor. Off, or with the cursor outside math, it keeps nothing.
@MainActor
final class MathSnippetFormulaHelp {
    /// A `$$` that is not closed yet reaches to the end of the note, which is no formula to color or draw.
    private static let maximumFormulaLength = 8000

    private let brackets = MathSnippetBracketColoring()
    let preview = MathSnippetPreviewPresenter()
    /// Whether the cursor is in a formula, for the keyboard's Tab key.
    private(set) var isInFormula = false

    var isShowing: Bool { isInFormula || brackets.isShowing || preview.isShowing }

    /// - Parameters:
    ///   - source: The note's text, as the text view holds it.
    ///   - library: Nil while Math Snippets is off.
    ///   - macros: What the formulas before `location` define of the names a formula there uses. Asked for only when it is drawn.
    func update(in textView: MathSnippetTextView, source: NSString, library: MathSnippetLibrary?, configuration: EditorConfiguration,
                macros: @escaping (_ formula: String, _ location: Int) -> LaTeXMacros = { _, _ in .none },
                blockCheckpoint: @escaping (Int) -> MarkdownBlockCheckpoint) {
        // An input method's text is not in the note yet.
        if textView.isComposingText { return }
        guard textView.hasKeyboard, let engine = library?.engine, let settings = library?.contents?.files.settings else { return hide(in: textView) }
        let selection = textView.styledSelection
        guard NSMaxRange(selection) <= source.length else { return }
        let place = MathSnippetPlace(at: NSMaxRange(selection), in: source, mathCodeLanguages: engine.mathCodeLanguages, blockCheckpoint: blockCheckpoint)
        guard let formulaRange = place.formulaRange, let wholeRange = place.wholeRange, formulaRange.length <= Self.maximumFormulaLength else {
            return hide(in: textView)
        }
        isInFormula = true
        let latex = source.substring(with: formulaRange)
        brackets.show(latex, at: formulaRange, selection: selection, in: textView, configuration: configuration,
                      colorsPairs: settings[.colorsBrackets], highlightsPair: settings[.highlightsBrackets])
        guard settings[.showsPreview], latex.contains(where: { character in !character.isWhitespace }) else { return preview.hide() }
        let firstLine = source.substring(with: source.lineRange(for: NSRange(location: wholeRange.location, length: 0)))
        preview.show(in: textView, configuration: configuration, wholeRange: wholeRange, isDisplayed: place.region != .inlineMath,
                     prefersAbove: settings[.showsPreviewAbove]) { marksGroup in
            let marks = MathSnippetPreviewSource.Marks(cursor: settings[.previewCursor], cursorColor: configuration.accentHex,
                                                       groupColor: settings[.highlightsBracketsInPreview] ? marksGroup : nil)
            return engine.previewSource(latex: latex, cursor: NSMaxRange(selection) - formulaRange.location, quoteMarkerSource: firstLine, marks: marks)
                .drawn(with: macros(latex, wholeRange.location))
        }
    }

    func hide(in textView: MathSnippetTextView) {
        isInFormula = false
        brackets.clear(in: textView)
        preview.hide()
    }
}

extension MathSnippetTextView {
    fileprivate var hasKeyboard: Bool {
        #if canImport(UIKit)
        isFirstResponder
        #else
        window?.firstResponder === self
        #endif
    }

    func mathSnippetTextRange(_ range: NSRange) -> NSTextRange? {
        guard let contentManager = textLayoutManager?.textContentManager,
              let start = contentManager.location(contentManager.documentRange.location, offsetBy: range.location),
              let end = contentManager.location(start, offsetBy: range.length) else { return nil }
        return NSTextRange(location: start, end: end)
    }
}

/// Colors the brackets of the formula being edited. The colors are TextKit's rendering
/// attributes, over the note's own styling, so nothing is laid out again for them.
@MainActor
private final class MathSnippetBracketColoring {
    private var coloredRange: NSRange?
    private var textLength = 0
    /// The brackets as they are on screen.
    private var shown: MathSnippetBrackets?

    /// Three colors told apart from each other and from the text, in turn from the outermost pair.
    private static let pairKinds: [CodeTokenKind] = [.property, .keyword, .number]
    private static let highlightOpacity: CGFloat = 0.25

    var isShowing: Bool { coloredRange != nil }

    func show(_ latex: String, at formulaRange: NSRange, selection: NSRange, in textView: MathSnippetTextView, configuration: EditorConfiguration,
              colorsPairs: Bool, highlightsPair: Bool) {
        let shownBefore = shown, rangeBefore = coloredRange, lengthBefore = textLength
        removeColors(in: textView)
        defer {
            // The line a key changes is drawn again for it.
            let isInTheTypedLine = !latex.contains("\n") && (rangeBefore == nil || rangeBefore?.location == formulaRange.location)
            let isTyping = textView.styledTextStorage.length != lengthBefore && isInTheTypedLine
            if !isTyping, shown != shownBefore || coloredRange != rangeBefore { Self.redraw(textView) }
        }
        guard colorsPairs || highlightsPair, let textLayoutManager = textView.textLayoutManager else { return }
        let selectionInFormula = NSRange(location: max(0, selection.location - formulaRange.location),
                                         length: NSMaxRange(selection) - max(selection.location, formulaRange.location))
        let brackets = MathSnippetBrackets(latex: latex, selection: selectionInFormula)
        guard !brackets.brackets.isEmpty else { return }
        let palette = CodeSyntaxColors.palette(codeTheme: configuration.codeColorTheme, noteTheme: configuration.theme)
        func add(_ attribute: NSAttributedString.Key, _ value: PlatformColor, to range: NSRange) {
            guard let textRange = textView.mathSnippetTextRange(NSRange(location: formulaRange.location + range.location, length: range.length)) else { return }
            textLayoutManager.addRenderingAttribute(attribute, value: value, for: textRange)
        }
        if colorsPairs {
            for bracket in brackets.brackets {
                let kind = bracket.depth.map { depth in Self.pairKinds[depth % Self.pairKinds.count] } ?? .operator
                add(.foregroundColor, palette.color(for: kind), to: bracket.range)
            }
        }
        if highlightsPair {
            let accent = configuration.theme?.accent ?? PlatformColor(graphiteHex: configuration.accentHex) ?? .systemBlue
            for range in brackets.pairAtSelection { add(.backgroundColor, accent.withAlphaComponent(Self.highlightOpacity), to: range) }
        }
        coloredRange = formulaRange
        shown = brackets
        textLength = textView.styledTextStorage.length
    }

    func clear(in textView: MathSnippetTextView) {
        guard isShowing else { return }
        removeColors(in: textView)
        Self.redraw(textView)
    }

    /// iOS keeps showing a line as it was when only its rendering attributes change (measured on iOS 27.2); the Mac draws it again itself.
    private static func redraw(_ textView: MathSnippetTextView) {
        #if canImport(UIKit)
        textView.setNeedsDisplay()
        #endif
    }

    private func removeColors(in textView: MathSnippetTextView) {
        guard let coloredRange, let textLayoutManager = textView.textLayoutManager else { return }
        self.coloredRange = nil
        shown = nil
        // What was typed since may have moved the brackets by as much as the text grew or shrank.
        let length = textView.styledTextStorage.length, shift = abs(length - textLength)
        let start = max(0, min(coloredRange.location - shift, length)), end = min(length, NSMaxRange(coloredRange) + shift)
        guard end > start, let textRange = textView.mathSnippetTextRange(NSRange(location: start, length: end - start)) else { return }
        textLayoutManager.removeRenderingAttribute(.foregroundColor, for: textRange)
        textLayoutManager.removeRenderingAttribute(.backgroundColor, for: textRange)
    }
}

#if canImport(UIKit)
/// The Tab key a touch keyboard lacks, in a button of the bar above it. A long press gives Shift-Tab.
@MainActor
enum MathSnippetTabKey {
    static func show(on button: UIButton, symbol: UIImage.SymbolConfiguration, run: @escaping (EditorCommand) -> Void) {
        button.showsMenuAsPrimaryAction = false
        button.menu = UIMenu(children: [
            UIAction(title: "Previous Place", image: UIImage(systemName: "arrow.left.to.line")) { _ in run(.mathSnippet(.backtab)) }
        ])
        button.configuration?.image = UIImage(systemName: "arrow.right.to.line", withConfiguration: symbol)
        button.accessibilityLabel = "Tab"
        button.toolTip = "Tab"
        button.setNeedsUpdateConfiguration()
    }
}
#endif
