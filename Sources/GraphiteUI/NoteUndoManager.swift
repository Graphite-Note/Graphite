/**
 * File: NoteUndoManager.swift
 * ---------------------------
 * Layer: UI
 * Description: Gives the system's Undo and Redo on the iPad and the iPhone the history of the note a text view shows.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if canImport(UIKit)
import UIKit

/// What the keyboard's buttons, the three-finger gestures, ⌘Z and the Edit menu ask in a note's text view. It holds no step
/// itself: they are in the note's one history (`NoteHistory`), which the editor records. UIKit records its own typing in the
/// undo manager of its text view, so registering is off here for good, and what UIKit clears here clears no step of the note.
final class NoteUndoManager: UndoManager {
    /// The history of the note shown; set by the editor.
    var history: (() -> NoteHistory?)?
    /// Takes a step in the note shown; set by the editor.
    var takeStep: ((NoteHistory.Direction) -> Void)?
    /// The history a view around the note has, as of its window, for what is shown in the note and is no part of its text.
    var historyAroundNote: (() -> UndoManager?)?
    /// The Undo or the Redo under way.
    private(set) var stepUnderWay: NoteHistory.Direction?
    private var toldAvailability = (canUndo: false, canRedo: false)

    override init() {
        super.init()
        groupsByEvent = false
        disableUndoRegistration()
    }

    // The steps are grouped by the note's history. UIKit opens and closes groups around its own typing.
    override func beginUndoGrouping() {}
    override func endUndoGrouping() {}

    override var canUndo: Bool { history?()?.canUndo ?? false }
    override var canRedo: Bool { history?()?.canRedo ?? false }
    override var undoCount: Int { history?()?.undoStepCount ?? 0 }
    override var redoCount: Int { history?()?.redoStepCount ?? 0 }
    override var isUndoing: Bool { stepUnderWay == .undo }
    override var isRedoing: Bool { stepUnderWay == .redo }
    override var undoActionName: String { history?()?.actionName(of: .undo) ?? "" }
    override var redoActionName: String { history?()?.actionName(of: .redo) ?? "" }
    override var groupingLevel: Int { history?()?.isStepOpen == true ? 1 : 0 }

    override func undo() { take(.undo) }
    override func undoNestedGroup() { take(.undo) }
    override func redo() { take(.redo) }

    private func take(_ direction: NoteHistory.Direction) {
        guard stepUnderWay == nil, direction == .undo ? canUndo : canRedo else { return }
        NotificationCenter.default.post(name: direction == .undo ? .NSUndoManagerWillUndoChange : .NSUndoManagerWillRedoChange, object: self)
        stepUnderWay = direction
        takeStep?(direction)
        stepUnderWay = nil
        toldAvailability = (canUndo, canRedo)
        NotificationCenter.default.post(name: direction == .undo ? .NSUndoManagerDidUndoChange : .NSUndoManagerDidRedoChange, object: self)
    }

    /// What is put in the note next, as pasted text, is no part of what was typed before it.
    func beginHistoryStep() { history?()?.beginStepOfItsOwn() }

    /// Tells the system's own Undo buttons when there is a step to take, or none any more.
    func historyDidChange() {
        guard toldAvailability != (canUndo, canRedo) else { return }
        toldAvailability = (canUndo, canRedo)
        NotificationCenter.default.post(name: .NSUndoManagerDidCloseUndoGroup, object: self)
    }
}

extension MarkdownTextView {
    /// UIKit clears its own history whenever the text changes without it, and clearing an undo manager turns registering on
    /// again. Called before each change, so that history never holds the letters a second time.
    func keepSystemHistoryEmpty() {
        guard let systemUndoManager, systemUndoManager.isUndoRegistrationEnabled else { return }
        systemUndoManager.levelsOfUndo = 1 // UIKit still opens and closes a group for what is typed, now an empty one.
        systemUndoManager.disableUndoRegistration()
    }
}
#endif
