/**
 * File: FileUndoWindowHistory.swift
 * ---------------------------------
 * Layer: UI
 * Description: Connects the file list's Undo to the window's undo history on the iPad and the Mac, so that Edit > Undo,
 *              Command-Z and the iPad's three-finger swipe take back the last deletion, move or rename while no note, PDF
 *              or drawing has the keyboard.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 07/12/2026
 */

import SwiftUI

/// Gives the file list's `FileUndoModel` the window's undo manager. A note's text view, a PDF and a drawing keep their own
/// histories and answer first while they have the keyboard; the window's history, which nothing else of Graphite writes to,
/// answers when none does. The Mac has no Undo bar: Edit › Undo is its way back, as in Finder (2026-12-07).
struct FileUndoWindowHistory: ViewModifier {
    let model: FileUndoModel
    let takeBack: @MainActor () async -> Void
    @Environment(\.undoManager) private var undoManager

    func body(content: Content) -> some View {
        content.onChange(of: undoManager.map(ObjectIdentifier.init), initial: true) {
            if SettingsDevice.current.takesBackFileActionsInWindowHistory { model.useWindowHistory(undoManager, takeBack: takeBack) }
        }
        #if canImport(UIKit)
        .background {
            // Command-Z needs a first responder to start from (`FileUndoKeyResponder`).
            if SettingsDevice.current == .pad {
                FileUndoKeyResponder(history: undoManager, offerDeadline: model.offer?.deadline).frame(width: 0, height: 0)
            }
        }
        #endif
    }
}
