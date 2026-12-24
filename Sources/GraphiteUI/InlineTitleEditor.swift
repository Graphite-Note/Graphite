/**
 * File: InlineTitleEditor.swift
 * -----------------------------
 * Layer: UI
 * Description: The phone's inline title in Live Preview and Source mode: the note's name, large, in a field that wraps
 *              like the title it replaces. Return or leaving the field renames the note; Return then puts the cursor at
 *              the start of the note's text. A name that cannot be used is said under the title, never in an alert.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 23/12/2026
 */

#if canImport(UIKit)
import GraphiteCore
import UIKit

/// The title's text view. Its typing has an undo history of its own, emptied once the name is used, so the note's Undo
/// never reaches the title and a rename is never taken back by undoing text.
final class InlineTitleField: UITextView {
    private let ownUndoManager = UndoManager()
    /// No bar above the keyboard: without a view of its own, UIKit showed the note's keyboard bar, whose buttons act on
    /// the note's text, not on its name.
    private let emptyAccessoryView = UIView(frame: .zero)

    override var undoManager: UndoManager? { ownUndoManager }

    override var inputAccessoryView: UIView? {
        get { emptyAccessoryView }
        set {} // The title never takes another bar.
    }
}

/// The editable inline title, a subview of the note's text view (`MarkdownTextView.inlineTitleView`).
final class InlineTitleEditor: UIView, UITextViewDelegate, NameBeingTyped {
    /// The room between the title and the message under it.
    private static let messageSpacing: CGFloat = 4

    // Not `UITextView(usingTextLayoutManager:)`, which skips the subclass's property defaults (its undo manager).
    private let field = InlineTitleField(frame: .zero, textContainer: nil)
    private let messageLabel = UILabel()
    /// The note's name as its file has it, which the field shows again when the edit is not used.
    private(set) var noteName = ""
    /// Checks and renames; set by the note's editor on every update.
    var renaming: InlineTitleRenaming?
    /// Return: the cursor goes to the start of the note's text.
    var moveToText: (() -> Void)?
    /// The title's height changed (a line more or less, a message shown or gone): the text view lays out again.
    var heightDidChange: (() -> Void)?
    /// True while the field gives up the keyboard after Return, whose edit was already used.
    private var isHandingOverToText = false
    /// Whether the note's vault is set to "Right-to-left".
    private var runsFromRightToLeft = false
    private var measuredHeight: (width: CGFloat, height: CGFloat)?
    /// Renaming the note to the name typed last.
    private var latestRename: Task<Void, Never>?

    init() {
        super.init(frame: .zero)
        field.delegate = self
        field.isScrollEnabled = false
        field.backgroundColor = .clear
        field.textContainerInset = .zero
        field.textContainer.lineFragmentPadding = 0
        field.returnKeyType = .next
        field.smartDashesType = .no
        field.smartQuotesType = .no
        field.autocapitalizationType = .sentences
        // A name is not corrected as it is typed. With corrections on, the keyboard took the whole selected-then-retyped
        // title for one word and offered its first word as the correction, which Return accepted: "Shopping list" was
        // saved as Shopping.md (second persona review, 2026-12-11). Files and Notes name things without corrections too.
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.inlinePredictionType = .no
        field.accessibilityLabel = "Note Name"
        field.accessibilityHint = "Renames the note"
        messageLabel.numberOfLines = 0
        messageLabel.font = UIFont.preferredFont(forTextStyle: .footnote)
        messageLabel.adjustsFontForContentSizeCategory = true
        messageLabel.textColor = .systemRed
        messageLabel.isHidden = true
        addSubview(field)
        addSubview(messageLabel)
    }

    required init?(coder: NSCoder) { nil }

    /// Shows the note's name in its title font. Once something is typed only the font changes, so a rename made elsewhere
    /// does not overwrite the typing.
    func show(name: String, font: UIFont, color: UIColor, runsFromRightToLeft: Bool = false) {
        self.runsFromRightToLeft = runsFromRightToLeft
        var changed = false
        if field.font != font { field.font = font; changed = true }
        if field.textColor != color { field.textColor = color }
        if name != noteName {
            let takesName = InlineTitleEdit.showsNameGivenElsewhere(typed: field.text, previousName: noteName,
                                                                    isEditing: field.isFirstResponder)
            noteName = name
            setMessage(nil)
            if takesName, field.text != name { replaceText(with: name); changed = true }
        }
        if changed { invalidateHeight() }
        alignField()
    }

    /// Puts the name on the side the title that is only shown has (`MarkdownTextView.updateInlineTitleView`), also while it is
    /// typed. Text an input method is still composing is left alone until it is written.
    private func alignField() {
        guard field.markedTextRange == nil else { return }
        let direction = FirstLetterDirection(ofTitle: field.text, inVaultFromRightToLeft: runsFromRightToLeft)
        let alignment: NSTextAlignment = direction == .rightToLeft ? .right : .natural
        if field.textAlignment != alignment { field.textAlignment = alignment }
    }

    /// Puts `name` in the field. A name selected whole (New Note) stays selected whole; a cursor stays where it was.
    private func replaceText(with name: String) {
        let selection = field.selectedRange
        let wasSelectedWhole = selection.length > 0 && selection.length == (field.text as NSString).length
        field.text = name
        guard field.isFirstResponder else { return }
        field.undoManager?.removeAllActions()
        let length = (name as NSString).length
        field.selectedRange = wasSelectedWhole ? NSRange(location: 0, length: length)
            : NSRange(location: min(selection.location, length), length: 0)
    }

    /// Puts the cursor in the title with the whole name selected, so typing replaces it (New Note on the phone).
    @discardableResult
    func beginNaming() -> Bool {
        guard field.becomeFirstResponder() else { return false }
        field.selectedRange = NSRange(location: 0, length: (field.text as NSString).length)
        return true
    }

    var isEditingName: Bool { field.isFirstResponder }

    // MARK: Layout

    /// The title's height at `width`, measured again only when the text, its font or the width changed.
    func height(forWidth width: CGFloat) -> CGFloat {
        if let measuredHeight, measuredHeight.width == width { return measuredHeight.height }
        let fieldHeight = ceil(field.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
        var height = fieldHeight
        if !messageLabel.isHidden {
            height += Self.messageSpacing + ceil(messageLabel.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
        }
        measuredHeight = (width, height)
        return height
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        let fieldHeight = ceil(field.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
        field.frame = CGRect(x: 0, y: 0, width: width, height: fieldHeight)
        messageLabel.frame = CGRect(x: 0, y: fieldHeight + Self.messageSpacing, width: width,
                                    height: max(bounds.height - fieldHeight - Self.messageSpacing, 0))
    }

    private func invalidateHeight() {
        measuredHeight = nil
        setNeedsLayout()
        heightDidChange?()
    }

    private func setMessage(_ message: String?) {
        guard messageLabel.text != message || messageLabel.isHidden != (message == nil) else { return }
        messageLabel.text = message
        messageLabel.isHidden = message == nil
        if let message { UIAccessibility.post(notification: .announcement, argument: message) }
        invalidateHeight()
    }

    // MARK: Typing

    func keepNameBeingTyped() async {
        if field.isFirstResponder { field.resignFirstResponder() } // Uses the name, as a tap elsewhere does.
        await latestRename?.value
    }

    func textViewDidBeginEditing(_ textView: UITextView) {
        renaming?.typingBegan(self)
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        guard text == "\n" else { return true }
        finishEditing(movesToText: true)
        return false
    }

    func textViewDidChange(_ textView: UITextView) {
        setMessage(nil)
        invalidateHeight()
        alignField()
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        guard !isHandingOverToText else { return }
        finishEditing(movesToText: false)
    }

    /// Uses what was typed: nothing or the same name shows the name again; a name that cannot be used is said under the
    /// title (Return then keeps the keyboard in the title to fix it); any other renames the note.
    private func finishEditing(movesToText: Bool) {
        switch InlineTitleEdit.outcome(typed: field.text, currentName: noteName) {
        case .keep:
            field.text = noteName
            setMessage(nil)
        case .rename(let name):
            if let problem = renaming?.problem(name) {
                setMessage(problem)
                if movesToText { return }
                field.text = noteName
            } else {
                setMessage(nil)
                field.text = name
                rename(to: name)
            }
        }
        field.undoManager?.removeAllActions()
        invalidateHeight()
        alignField()
        guard movesToText else { return }
        isHandingOverToText = true
        defer { isHandingOverToText = false }
        moveToText?()
        if field.isFirstResponder { field.resignFirstResponder() }
    }

    private func rename(to name: String) {
        guard let renaming else { return }
        latestRename = Task { @MainActor [weak self] in
            let nameAfterwards = await renaming.rename(name)
            // A rename that did not happen (refused by the vault, or the question about links answered No) shows the
            // name the file still has.
            guard let self, !self.field.isFirstResponder, self.field.text != nameAfterwards else { return }
            self.noteName = nameAfterwards
            self.field.text = nameAfterwards
            self.invalidateHeight()
            self.alignField()
        }
    }
}
#endif
