/**
 * File: FileUndoKeyResponder.swift
 * --------------------------------
 * Layer: UI
 * Description: The file list's place in the responder chain on the iPad: after a file action, while nothing else has the
 *              keyboard, it takes first responder with the window's history, so Edit > Undo and Command-Z reach the action.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

#if canImport(UIKit)
import SwiftUI
import UIKit

/// UIKit sends Edit > Undo, Command-Z and the three-finger gestures down the responder chain from the first responder. Once a
/// row's menu or a swipe has closed, nothing holds first responder and they reached no one (checked with a hardware
/// keyboard in the iPad simulator, 2026-12-04), although the action was in the window's history. A new offer makes this
/// invisible `HistoryResponderView` first responder when no other view is, so a note, a PDF or a drawing that has the
/// keyboard keeps its own history.
struct FileUndoKeyResponder: UIViewRepresentable {
    /// The window's history the last action is registered in.
    let history: UndoManager?
    /// Changes with each new offer of the file list (its deadline), and is nil without one.
    let offerDeadline: Duration?

    func makeUIView(context: Context) -> HistoryResponderView {
        HistoryResponderView(frame: .zero)
    }

    func updateUIView(_ responder: HistoryResponderView, context: Context) {
        let history = history
        responder.history = { [weak history] in history }
        guard offerDeadline != nil, offerDeadline != context.coordinator.claimedDeadline else { return }
        context.coordinator.claimedDeadline = offerDeadline
        DispatchQueue.main.async { [weak responder] in
            guard let responder, let window = responder.window, Self.firstResponder(in: window) == nil else { return }
            responder.becomeFirstResponderOnNextTurn()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        /// The offer first responder was last claimed for, so an update for the same offer claims nothing.
        var claimedDeadline: Duration?
    }

    /// The view with the keyboard in `view`'s hierarchy, if any.
    static func firstResponder(in view: UIView) -> UIView? {
        if view.isFirstResponder { return view }
        for subview in view.subviews { if let responder = firstResponder(in: subview) { return responder } }
        return nil
    }
}
#endif
