/**
 * File: MarkdownMacTextViewInlineTitle.swift
 * ------------------------------------------
 * Layer: UI
 * Description: The note's name above the text in the Mac's note editor, as on the iPad, below the cover and the icon when
 *              the note has them.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore

extension MarkdownMacTextView {
    private static let topInset: CGFloat = 32
    private static let inlineTitleSpacing: CGFloat = 20
    /// How far a label draws its text inside its frame: AppKit's text field cell leaves 2 points on each side, so a title
    /// framed at the text's edge stood 2 to 3 points right of the note's first letters (seen 2026-12-14).
    static let inlineTitleTextInset: CGFloat = 2

    func updateInlineTitleLabel() {
        measuredInlineTitle = nil
        guard let inlineTitle else {
            inlineTitleLabel?.removeFromSuperview()
            inlineTitleLabel = nil
            layOutInlineTitle()
            return
        }
        let label = inlineTitleLabel ?? NSTextField(wrappingLabelWithString: inlineTitle.text)
        label.stringValue = inlineTitle.text
        label.font = inlineTitle.font
        // A label of the system starts from the app's side whatever its text; the reading view's title does as the note's lines do.
        let titleDirection = FirstLetterDirection(ofTitle: inlineTitle.text, inVaultFromRightToLeft: runsFromRightToLeft)
        label.alignment = titleDirection == .rightToLeft ? .right : .natural
        label.textColor = inlineTitle.color
        if label.superview == nil { addSubview(label) }
        inlineTitleLabel = label
        layOutInlineTitle()
    }

    /// Lays out the cover and icon above the title, then the title, and insets the text below both.
    func layOutInlineTitle() {
        let titleTop = placePageHeader(defaultTop: Self.topInset)
        guard let inlineTitleLabel else { return setTopInset(titleTop + layOutAddPropertyRow(top: titleTop)) }
        guard frame.width > 0 else { return }
        let padding = textContainer?.lineFragmentPadding ?? 0
        let width = max(frame.width - 2 * textContainerInset.width - 2 * padding + 2 * Self.inlineTitleTextInset, 1)
        let height: CGFloat
        if let measuredInlineTitle, measuredInlineTitle.width == width {
            height = measuredInlineTitle.height
        } else {
            let measuringBounds = NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude)
            height = ceil(inlineTitleLabel.cell?.cellSize(forBounds: measuringBounds).height ?? 0)
            measuredInlineTitle = (width, height)
        }
        inlineTitleLabel.frame = NSRect(x: textContainerInset.width + padding - Self.inlineTitleTextInset, y: titleTop, width: width, height: height)
        let roomBelowTitle = titleTop + height
        setTopInset(roomBelowTitle + layOutAddPropertyRow(top: roomBelowTitle) + Self.inlineTitleSpacing)
    }

    /// AppKit's inset is the same above and below the text, so a title leaves more room below too.
    private func setTopInset(_ inset: CGFloat) {
        guard abs(textContainerInset.height - inset) > 0.5 else { return }
        textContainerInset = CGSize(width: textContainerInset.width, height: inset)
        didMoveTextColumn?()
    }
}
#endif
