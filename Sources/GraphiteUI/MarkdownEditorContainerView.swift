/**
 * File: MarkdownEditorContainerView.swift
 * ---------------------------------------
 * Layer: UI
 * Description: The view that holds a note's text view on the iPad, the iPhone and the Mac. On the iPhone and the
 *              iPad it also hands VoiceOver the note's rendered blocks, which the text view, one element, hides.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.4
 * Date: 25/12/2026
 */

import SwiftUI
import GraphiteCore

#if canImport(UIKit)
import UIKit

final class MarkdownEditorContainerView: UIView {
    private(set) weak var hostedTextView: MarkdownTextView?
    /// The latest update of this container's SwiftUI view, made while an earlier view of
    /// the note still showed the text view. It runs when the text view arrives here.
    var updateWhenTextViewArrives: ((MarkdownTextView) -> Void)?

    func host(_ textView: MarkdownTextView) {
        textView.removeFromSuperview()
        addSubview(textView)
        hostedTextView = textView
        fitTextView()
        let waitingUpdate = updateWhenTextViewArrives
        updateWhenTextViewArrives = nil
        waitingUpdate?(textView)
    }

    override var frame: CGRect { didSet { fitTextView() } }
    override var bounds: CGRect { didSet { fitTextView() } }

    /// The text view fills the container, but a kept one waits until the container is on screen. SwiftUI makes a container
    /// without a size, and on the phone gives it another small one on the way: a text view that followed it to a width of 0
    /// lost its whole layout, and a very long note was laid out again from its start each time it came back on screen
    /// (Docs/Snappiness-iPhone-and-iPad-todo.md, section 13).
    private func fitTextView() {
        guard bounds.width > 0, let textView = textViewShownHere, textView.frame != bounds,
              window != nil || textView.bounds.width == 0 else { return }
        textView.frame = bounds
    }

    /// The text view, while this container shows it rather than another view of the note.
    var textViewShownHere: MarkdownTextView? {
        guard let hostedTextView, hostedTextView.superview === self else { return nil }
        return hostedTextView
    }

    /// The keyboard moves the view's bottom edge, which decides whether the phone's bottom bar covers the text.
    override func layoutSubviews() {
        super.layoutSubviews()
        fitTextView()
        if let textView = textViewShownHere, textView.phoneBars.covered != .zero { textView.updatePhoneBarsBottomInset() }
    }

    /// The text view, then the rendered blocks drawn over it from top to bottom (pictures, PDFs, tables, diagrams):
    /// the text view is one accessibility element, the note's text, and VoiceOver never goes inside an element, so
    /// the blocks' own elements, with their actions (Move Up and Move Down, Edit Source, Draw on Image, the picture's
    /// resize handle), were out of its reach (Docs/Embed-moving-todo.md, Later). Listed here, beside the text view,
    /// they come after the text; the text view keeps UIKit's own reading and editing of the text.
    override var accessibilityElements: [Any]? {
        get {
            guard let textView = textViewShownHere else { return super.accessibilityElements }
            return [textView] + Self.accessibleBlockViews(of: textView)
        }
        set { super.accessibilityElements = newValue }
    }

    /// The rendered blocks' views on the text view, in the order they are drawn. A phone's properties are one of them,
    /// though their view carries no block menu: VoiceOver could not reach them there (HUNT-1235).
    static func accessibleBlockViews(of textView: UITextView) -> [UIView] {
        textView.subviews
            .filter { view in !view.isHidden && view.alpha > 0 && view.frame.minX >= 0 && RenderedBlockEditSourceMenu.belongsToRenderedBlock(view) }
            .sorted { first, second in (first.frame.minY, first.frame.minX) < (second.frame.minY, second.frame.minX) }
    }
}
#endif

#if os(macOS)
import AppKit

final class MarkdownEditorContainerView: NSView {
    private(set) weak var hostedScrollView: NSScrollView?
    /// The latest update of this container's SwiftUI view, made while an earlier view of
    /// the note still showed the editor. It runs when the editor arrives here.
    var updateWhenScrollViewArrives: ((NSScrollView) -> Void)?

    func host(_ scrollView: NSScrollView) {
        scrollView.removeFromSuperview()
        scrollView.frame = bounds
        scrollView.autoresizingMask = [.width, .height]
        addSubview(scrollView)
        hostedScrollView = scrollView
        let waitingUpdate = updateWhenScrollViewArrives
        updateWhenScrollViewArrives = nil
        waitingUpdate?(scrollView)
    }

    /// The scroll view, while this container shows it rather than another view of the note.
    var scrollViewShownHere: NSScrollView? {
        guard let hostedScrollView, hostedScrollView.superview === self else { return nil }
        return hostedScrollView
    }
}
#endif
