/**
 * File: KeyboardNotice.swift
 * --------------------------
 * Layer: UI
 * Description: Whether the system's notice that the keyboard is coming up is about a keyboard: only when something that
 *              takes text has the focus.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

#if canImport(UIKit)
import PDFKit
import UIKit

/// Turning or unfolding iPhone Duo posts `keyboardWillShowNotification` while no keyboard is up, at times with the frame of
/// a whole one, and no notice that it left follows (logged in the simulator, iOS 27.2, 2026-12-24). Believed, it took the
/// note's buttons away until the next time something was typed. The frame does not tell the two apart; what has the focus
/// does.
@MainActor
enum KeyboardNotice {
    /// Whether the notice that is being delivered now is of a keyboard somebody types on.
    static var isOfAKeyboardInUse: Bool { takesText(focusedResponder()) }

    /// Whether typing goes into `responder`: a text view that can be edited, a field, a web page. The file list's place in
    /// the responder chain (`FileUndoKeyResponder`), a page of a PDF and a drawing take no text. PDFKit's view of the pages
    /// says it takes keys, though nobody types there, as a form's fields are read-only (`PDFFormFieldPages`): on iOS 26 a PDF
    /// opened from Find got the focus with such a notice, 0.15 s after the keyboard had left, and the phone's bottom bar
    /// stayed away.
    static func takesText(_ responder: UIResponder?) -> Bool {
        if let textView = responder as? UITextView { return textView.isEditable }
        if let view = responder as? UIView, isPageView(view) { return false }
        return responder is any UIKeyInput
    }

    /// Whether `view` is the one a `PDFView` draws its pages in.
    private static func isPageView(_ view: UIView) -> Bool {
        var ancestor = view.superview
        while let current = ancestor {
            if let pdfView = current as? PDFView { return pdfView.documentView === view }
            ancestor = current.superview
        }
        return false
    }

    /// The first responder of the app's key window. UIKit sends an action without a target to it.
    private static func focusedResponder() -> UIResponder? {
        let question = KeyboardFocusQuestion()
        UIApplication.shared.sendAction(#selector(UIResponder.answerKeyboardFocusQuestion(_:)), to: nil, from: question, for: nil)
        return question.focusedResponder
    }
}

/// Carried by the action as its sender, for the first responder to put itself into.
@MainActor private final class KeyboardFocusQuestion: NSObject {
    weak var focusedResponder: UIResponder?
}

private extension UIResponder {
    @objc func answerKeyboardFocusQuestion(_ question: Any?) { (question as? KeyboardFocusQuestion)?.focusedResponder = self }
}
#endif
