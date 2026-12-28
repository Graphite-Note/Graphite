/**
 * File: PropertyListItemField.swift
 * ---------------------------------
 * Layer: UI
 * Description: The phone's field for a list's next item, which keeps the keyboard as Return adds one item after another.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

/// Whether the field for a list's next item has the keyboard, and how often it was left. A field that takes the keyboard
/// and loses it before SwiftUI draws the row again reads as never having had it: the count is what tells the row to keep
/// what was typed and to put the field away.
struct PropertyListItemFocus: Equatable {
    var hasKeyboard = false {
        didSet { if !hasKeyboard { timesLeft += 1 } }
    }
    private(set) var timesLeft = 0
}

#if canImport(UIKit)
import SwiftUI
import UIKit

/// The field the phone shows after a list's + is tapped: a native text field, which takes the keyboard as it appears and
/// decides what Return does. SwiftUI's gave the keyboard up at each Return and took it back later, so the keyboard went
/// and came between two items and letters typed right after Return were lost.
struct PropertyListItemField: UIViewRepresentable {
    @Binding var text: String
    @Binding var hasKeyboard: Bool
    let placeholder: String
    /// The suggestions under the field, which a hardware keyboard's arrows, Tab and Escape work on.
    let suggestions: PropertySuggestionState
    let submit: () -> Void
    let choose: (PropertySuggestions.Suggestion) -> Void

    static let width: CGFloat = 120

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> PropertyListItemTextField {
        let field = PropertyListItemTextField()
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.textChanged), for: .editingChanged)
        field.font = UIFont.preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.spellCheckingType = .no
        field.smartDashesType = .no
        field.smartQuotesType = .no
        field.accessibilityLabel = "New Item"
        field.text = text
        return field
    }

    func updateUIView(_ field: PropertyListItemTextField, context: Context) {
        context.coordinator.parent = self
        field.suggestions = suggestions
        field.choose = choose
        if field.placeholder != placeholder { field.placeholder = placeholder }
        if field.text != text {
            field.text = text
            field.undoManager?.removeAllActions()
        }
    }

    /// A row that closes with the keyboard in its field hears that the field was left.
    static func dismantleUIView(_ field: PropertyListItemTextField, coordinator: Coordinator) { field.resignFirstResponder() }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView field: PropertyListItemTextField, context: Context) -> CGSize? {
        CGSize(width: min(proposal.width ?? Self.width, Self.width), height: field.intrinsicContentSize.height)
    }

    @MainActor
    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: PropertyListItemField

        init(parent: PropertyListItemField) { self.parent = parent }

        @objc func textChanged(_ field: UITextField) { parent.text = field.text ?? "" }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            parent.submit()
            // Emptied now, not as SwiftUI updates the field: a letter typed before that would join the item just added.
            if field.text != parent.text { field.text = parent.text }
            return false
        }

        func textFieldDidBeginEditing(_ field: UITextField) { parent.hasKeyboard = true }

        func textFieldDidEndEditing(_ field: UITextField) { parent.hasKeyboard = false }
    }
}

/// The native field of `PropertyListItemField`. Its typing has an undo history of its own, so the note's Undo never
/// reaches it.
final class PropertyListItemTextField: UITextField {
    var suggestions: PropertySuggestionState?
    var choose: ((PropertySuggestions.Suggestion) -> Void)?
    private let ownUndoManager = UndoManager()
    /// No bar above the keyboard: without a view of its own, the field would show the note's, whose buttons act on the
    /// note's text (as `InlineTitleField`).
    private let emptyAccessoryView = UIView(frame: .zero)

    override var undoManager: UndoManager? { ownUndoManager }

    override var inputAccessoryView: UIView? {
        get { emptyAccessoryView }
        set {} // The field never takes another bar.
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, !isFirstResponder else { return }
        // Once SwiftUI has finished placing the field: taking the keyboard changes the row it is placed in.
        Task { [weak self] in self?.becomeFirstResponder() }
    }

    /// The keys that work on the suggestions, only while some are listed: otherwise they are the text's.
    override var keyCommands: [UIKeyCommand]? {
        guard suggestions?.isShowing == true, markedTextRange == nil else { return super.keyCommands }
        let commands = [UIKeyCommand.inputDownArrow, UIKeyCommand.inputUpArrow, "\t", UIKeyCommand.inputEscape].map { input in
            UIKeyCommand(input: input, modifierFlags: [], action: #selector(pressSuggestionKey))
        }
        for command in commands { command.wantsPriorityOverSystemBehavior = true }
        return commands + (super.keyCommands ?? [])
    }

    @objc private func pressSuggestionKey(_ command: UIKeyCommand) {
        guard let suggestions else { return }
        switch command.input {
        case UIKeyCommand.inputDownArrow: suggestions.moveHighlight(by: 1)
        case UIKeyCommand.inputUpArrow: suggestions.moveHighlight(by: -1)
        case UIKeyCommand.inputEscape: suggestions.dismiss(query: text ?? "")
        default: if let highlighted = suggestions.highlighted { choose?(highlighted) }
        }
    }
}
#endif
