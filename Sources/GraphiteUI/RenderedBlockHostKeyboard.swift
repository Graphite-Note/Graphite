/**
 * File: RenderedBlockHostKeyboard.swift
 * -------------------------------------
 * Layer: UI
 * Description: The keyboard of a field inside a rendered block's view, such as a property's field or a table's cell: whether
 *              one has it, and where it goes as the view leaves the note.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.1
 * Date: 29/12/2026
 */

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

extension RenderedBlockHost {
    /// Takes the view out of the text view. On the iPad, whatever inside it has the keyboard
    /// gives it up first: UIKit hands the first responder of a removed view to the view
    /// around it, so the note began editing, its cursor at its start and the properties
    /// showing their YAML, after a drag that started on a property scrolled them away.
    func removeFromTextView() {
        #if canImport(UIKit)
        view.endEditing(true)
        #else
        // As on the iPad: a field inside the view, such as a table cell's editor, ends its
        // editing (writing what was typed) before the view goes.
        if hasKeyboard { placedView.window?.makeFirstResponder(nil) }
        #endif
        placedView.removeFromSuperview()
    }

    /// Whether a field inside the view has the keyboard.
    var hasKeyboard: Bool {
        #if canImport(UIKit)
        view.containsFirstResponder
        #else
        (placedView.window?.firstResponder as? NSView)?.isDescendant(of: placedView) ?? false
        #endif
    }

    /// The note takes the keyboard from a field inside the view, if one has it.
    func handKeyboardToTextView() {
        guard hasKeyboard else { return }
        #if canImport(UIKit)
        MarkdownTextView.enclosing(view)?.beginEditing()
        #else
        placedView.window?.makeFirstResponder(placedView.superview)
        #endif
    }
}
