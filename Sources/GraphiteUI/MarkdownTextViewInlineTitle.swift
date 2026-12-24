/**
 * File: MarkdownTextViewInlineTitle.swift
 * ---------------------------------------
 * Layer: UI
 * Description: The note's name above the text of the iPad's and iPhone's text view: a label, or on the phone in Live
 *              Preview and Source mode an editable title that renames the note (`InlineTitleEditor`), placed under the
 *              cover and the icon and above the properties, with the text inset below it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

#if canImport(UIKit)
import GraphiteCore
import UIKit

extension MarkdownTextView {
    /// Shows `inlineTitle` in a label, or in the editable title while `inlineTitleRenaming` is set; nothing without one.
    func updateInlineTitleView() {
        guard let inlineTitle else {
            inlineTitleView?.removeFromSuperview()
            inlineTitleView = nil
            setNeedsLayout()
            return
        }
        if let renaming = inlineTitleRenaming {
            let editor = inlineTitleView as? InlineTitleEditor ?? makeInlineTitleEditor()
            editor.renaming = renaming
            editor.show(name: inlineTitle.text, font: inlineTitle.font, color: inlineTitle.color, runsFromRightToLeft: runsFromRightToLeft)
            replaceInlineTitleView(with: editor)
        } else {
            let label = inlineTitleView as? UILabel ?? UILabel()
            label.text = inlineTitle.text
            label.font = inlineTitle.font
            // A label of the system starts from the app's side whatever its text; the reading view's title does as the note's lines do.
            let titleDirection = FirstLetterDirection(ofTitle: inlineTitle.text, inVaultFromRightToLeft: runsFromRightToLeft)
            label.textAlignment = titleDirection == .rightToLeft ? .right : .natural
            label.textColor = inlineTitle.color
            label.numberOfLines = 0
            label.accessibilityTraits = .header
            replaceInlineTitleView(with: label)
        }
        setNeedsLayout()
    }

    /// A field appears or goes only when renaming starts or stops being offered; otherwise the field keeps the keyboard
    /// and only takes the new actions.
    func inlineTitleRenamingDidChange(hadRenaming: Bool) {
        if hadRenaming == (inlineTitleRenaming != nil), let editor = inlineTitleView as? InlineTitleEditor {
            editor.renaming = inlineTitleRenaming
            return
        }
        updateInlineTitleView()
    }

    /// Puts the cursor in the editable title with the name selected; false where the title is not editable.
    @discardableResult
    func beginNamingInTitle() -> Bool {
        (inlineTitleView as? InlineTitleEditor)?.beginNaming() ?? false
    }

    /// Lays the title out at `top`, in the text's column, and returns where the text (or the row under the title) starts.
    func placeInlineTitle(at top: CGFloat, horizontalInset: CGFloat) -> CGFloat {
        guard let inlineTitleView else { return top }
        let titleWidth = max(bounds.width - 2 * horizontalInset - 2 * textContainer.lineFragmentPadding, 1)
        let titleHeight = inlineTitleHeight(of: inlineTitleView, width: titleWidth)
        let frame = CGRect(x: horizontalInset + textContainer.lineFragmentPadding, y: top, width: titleWidth, height: titleHeight)
        if inlineTitleView.frame != frame { inlineTitleView.frame = frame }
        return top + titleHeight + Self.inlineTitleSpacing
    }

    /// Measured again only when the title, its font or the width changes, not on every frame of a scroll.
    private func inlineTitleHeight(of titleView: UIView, width: CGFloat) -> CGFloat {
        if let editor = titleView as? InlineTitleEditor { return editor.height(forWidth: width) }
        guard let label = titleView as? UILabel else { return 0 }
        let titleKey = InlineTitleMeasure(text: label.attributedText ?? NSAttributedString(string: label.text ?? ""), width: width)
        if let measuredInlineTitle, measuredInlineTitle.key == titleKey { return measuredInlineTitle.height }
        let titleHeight = ceil(label.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
        measuredInlineTitle = (titleKey, titleHeight)
        return titleHeight
    }

    private func makeInlineTitleEditor() -> InlineTitleEditor {
        let editor = InlineTitleEditor()
        editor.heightDidChange = { [weak self] in self?.setNeedsLayout() }
        editor.moveToText = { [weak self] in self?.moveToTextFromTitle?() }
        return editor
    }

    private func replaceInlineTitleView(with titleView: UIView) {
        guard titleView !== inlineTitleView else { return }
        inlineTitleView?.removeFromSuperview()
        measuredInlineTitle = nil
        addSubview(titleView)
        inlineTitleView = titleView
    }
}

extension EditorConfiguration {
    /// The inline title as the text view draws it: the theme's (Phase 3), else the text font at 1.75 times, semibold,
    /// held back on a phone at the accessibility sizes (`HeadingGrowth`).
    @MainActor var shownInlineTitle: (text: String, font: UIFont, color: UIColor)? {
        inlineTitle.map { title in
            (title, InlineTitleStyle.font(textSize: textSize, typography: typography, theme: theme, growth: headingGrowth),
             theme?.inlineTitleColor ?? .label)
        }
    }
}
#endif
