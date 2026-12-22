/**
 * File: MacTextFieldHistory.swift
 * -------------------------------
 * Layer: UI
 * Description: On the Mac, tells a text field or a text editor's owner about text that Undo or Redo changed, which AppKit
 *              does not.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
#if os(macOS)
import AppKit

/// AppKit says that a text view's text changed when it is typed in, but not when ⌘Z or ⇧⌘Z changes it (measured on macOS
/// 27.2.1, for every text view with TextKit 2, the default). SwiftUI's `TextField` and `TextEditor` and an `NSTextField`'s
/// delegate then keep the text from before the step, and that text is what was saved. The one object of this class, kept
/// by the application's delegate, says it for the text view that has the keyboard.
@MainActor
final class MacTextFieldHistory: NSObject {
    private let windows: () -> [NSWindow]

    init(windows: @escaping () -> [NSWindow] = { NSApplication.shared.windows }) {
        self.windows = windows
        super.init()
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(historyDidStep), name: name, object: nil)
        }
    }

    /// An undo manager may be used, and heard here, away from the main thread; a text view's is not.
    @objc private nonisolated func historyDidStep(_ notification: Notification) {
        guard Thread.isMainThread, let undoManager = notification.object as? UndoManager else { return }
        let undoManagerIdentifier = ObjectIdentifier(undoManager)
        // On the main thread, as checked above.
        MainActor.assumeIsolated { tellOwnerOfText(changedBy: undoManagerIdentifier) }
    }

    private func tellOwnerOfText(changedBy undoManagerIdentifier: ObjectIdentifier) {
        for window in windows() {
            guard let textView = window.firstResponder as? NSTextView, textView.textLayoutManager != nil, !Self.followsItsOwnHistory(textView),
                  let undoManager = textView.undoManager, ObjectIdentifier(undoManager) == undoManagerIdentifier else { continue }
            textView.didChangeText()
        }
    }

    /// The note's editor and a PDF's text box take in Undo and Redo themselves. The emoji field is emptied after each
    /// emoji: one that Undo puts back there is not one chosen again.
    private static func followsItsOwnHistory(_ textView: NSTextView) -> Bool {
        // A field's editor has the field as its delegate, though Swift does not know a field as one.
        let owner = textView.delegate as AnyObject?
        return textView is MarkdownMacTextView || owner is MacPDFTextBoxEditor || owner is CharacterPaletteField
    }
}
#endif
