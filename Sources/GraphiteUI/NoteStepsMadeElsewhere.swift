/**
 * File: NoteStepsMadeElsewhere.swift
 * ----------------------------------
 * Layer: UI
 * Description: The steps of Undo a note got in its other places, for the editor of each place to have the same history.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Foundation

/// One step of Undo of a note, told from any other by being itself.
final class NoteUndoStep: Sendable {}

/// What was changed in a note without the editor of this place, step by step, until that editor takes it in. A note is one
/// document with one history, on both sides of a split and in every window, yet each text view keeps its own Undo. So each
/// editor takes the others' steps into its history as they were made there, a word typed as one step, and goes back and
/// forth with them. Before, one letter was one step elsewhere, and what one side undid was an edit on the other, whose next
/// Undo brought it back.
@MainActor
final class NoteStepsMadeElsewhere {
    enum Change {
        /// Text changed, in a step that can go on with the next change.
        case edit(NoteUndoStep)
        case undo
        case redo
    }

    struct Step {
        /// The note's text after the change.
        var text: String
        let change: Change
        /// What the Edit menu calls it.
        let actionName: String
    }

    /// The history of this place's editor, shown or behind another tab; nil without one, when nothing has to be kept.
    weak var undoManager: UndoManager?
    /// What the editor of this place is about to change in the session's text; nil for a change made without it.
    var changeOfEditor: Change?
    /// The change about to be made without the editor and what the Edit menu calls it, as in the reading view; nil for one
    /// that comes from elsewhere.
    var changeWithoutEditor: (change: Change, actionName: String)?
    private(set) var waitingSteps: [Step] = []

    private static let maximumWaitingSteps = 64
    /// The characters the steps kept for an editor behind another tab may hold together.
    private static let maximumWaitingCharacters = 4_000_000

    /// The step behind a new text of this place's session. One made without its editor, such as a tick in the reading view,
    /// also waits for that editor.
    /// - Parameter isShared: Whether the note has another place, which names the step in its Edit menu.
    func takeStep(leadingTo text: String, isShared: Bool) -> Step {
        guard let changeOfEditor else {
            let step = Step(text: text, change: changeWithoutEditor?.change ?? .edit(NoteUndoStep()), actionName: changeWithoutEditor?.actionName ?? "")
            append(step)
            return step
        }
        self.changeOfEditor = nil
        return Step(text: text, change: changeOfEditor, actionName: isShared ? undoManager?.undoActionName ?? "" : "")
    }

    /// Keeps a step for the editor of this place.
    func append(_ step: Step) {
        guard undoManager != nil else { return waitingSteps = [] }
        if case .edit(let undoStep) = step.change, case .edit(let lastUndoStep)? = waitingSteps.last?.change, undoStep === lastUndoStep {
            waitingSteps[waitingSteps.count - 1].text = step.text
        } else if !waitingSteps.isEmpty,
                  waitingSteps.count >= min(Self.maximumWaitingSteps, Self.maximumWaitingCharacters / max(step.text.utf16.count, 1)) {
            // Too much to keep: the editor takes all of it in as one step.
            waitingSteps = [Step(text: step.text, change: .edit(NoteUndoStep()), actionName: "")]
        } else {
            waitingSteps.append(step)
        }
    }

    /// Whether the editor has a step to undo once it has taken in the steps that wait. `hasUndo` is whether it has one now.
    func leavesUndo(_ hasUndo: Bool) -> Bool {
        hasUndo || waitingSteps.reduce(0) { count, step in if case .undo = step.change { count - 1 } else { count + 1 } } > 0
    }

    /// The same for Redo, whose steps end with the next edit.
    func leavesRedo(_ hasRedo: Bool) -> Bool {
        let stepsSinceEdit = waitingSteps.reversed().prefix { step in if case .edit = step.change { false } else { true } }
        let undoneSteps = stepsSinceEdit.reduce(0) { count, step in if case .undo = step.change { count + 1 } else { count - 1 } }
        return undoneSteps > 0 || (hasRedo && stepsSinceEdit.count == waitingSteps.count)
    }

    /// `text`, with what changed from `baseText` to `editedText` made in it as well (`TextDifference.carryingEdit`), past one
    /// waiting step after the other. Two of them, above and below what was being composed here, look like one change of all
    /// between them: the composed word went to the end of that, into the middle of other words.
    func carrying(from baseText: String, to editedText: String, onto text: String) -> String {
        var stepText = baseText, carriedText = editedText
        for laterText in waitingSteps.map(\.text) + [text] where !laterText.isExactly(stepText) {
            carriedText = TextDifference.carryingEdit(from: stepText, to: carriedText, onto: laterText)
            stepText = laterText
        }
        return carriedText
    }

    func takeWaitingSteps() -> [Step] {
        defer { waitingSteps = [] }
        return waitingSteps
    }

    func discardWaitingSteps() {
        guard !waitingSteps.isEmpty else { return }
        waitingSteps = []
    }
}
