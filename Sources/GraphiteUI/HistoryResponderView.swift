/**
 * File: HistoryResponderView.swift
 * --------------------------------
 * Layer: UI
 * Description: An invisible first responder whose undo manager is a document's own history, so iPadOS's three-finger
 *              swipe and double tap, Edit › Undo and ⌘Z reach that document while it is worked in.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

#if canImport(UIKit)
import UIKit

/// Stands in the responder chain for a document that has no text view or canvas of its own to
/// hold first responder, as the canvas board: the system's undo gestures act on the first
/// responder's undo manager, and without one they reached nothing. It sits beside the
/// document's views, never above them, so a text field inside the document keeps the history
/// UIKit gives it.
final class HistoryResponderView: UIView {
    /// The history the system's undo gestures reach, asked each time; nil leaves them to the window's.
    var history: () -> UndoManager? = { nil }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("HistoryResponderView is created in code.") }

    override var canBecomeFirstResponder: Bool { history() != nil }
    override var undoManager: UndoManager? { history() ?? super.undoManager }
    /// The view never types; without this it would show the input view of a view around it.
    override var inputView: UIView? { nil }

    /// Becomes first responder on the next turn of the main queue, for a touch on the document:
    /// a change in the middle of SwiftUI's update makes SwiftUI ask its views about focus
    /// (`PencilToolPickerHostView.resignFirstResponderOnNextTurn`).
    func becomeFirstResponderOnNextTurn() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window != nil, !self.isFirstResponder, self.canBecomeFirstResponder else { return }
            self.becomeFirstResponder()
        }
    }
}
#endif
