/**
 * File: NoteHistory.swift
 * -----------------------
 * Layer: UI
 * Description: The one history of Undo and Redo of an open note on the iPad and the iPhone, whichever of its places changed it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import Foundation

/// The steps of Undo and Redo of one note. All its places, both sides of a split and every window, share one history, as they
/// share one text: each change of the text is in it once, in the order made, so any place can take back any step. UIKit's own
/// history is one for each text view, forgets everything when the text changes without it, and keeps to itself which letters
/// it takes together, so two of them could not be kept alike.
///
/// Memory is bounded (`Limits`), and the history goes with the last session of the note.
@MainActor
final class NoteHistory {
    enum Direction { case undo, redo }

    struct Limits {
        var stepCount: Int
        /// The UTF-16 units the texts of all steps may hold together. The newest step is always kept.
        var characterCount: Int
    }

    static let standardLimits = Limits(stepCount: 1_000, characterCount: 4_000_000)

    /// How an editor changed the text.
    struct Edit {
        enum Kind {
            case typing
            /// The first letters of a word an input method composes, and what it goes on to and ends as.
            case beginningOfComposition, composition
            case command

            /// What the system calls such steps in its own text views.
            fileprivate var actionName: String { self == .command ? "Replace" : "Typing" }
        }

        /// The place of the note it was made in: typing of two places is never one step.
        let place: ObjectIdentifier
        let kind: Kind
        /// The selection before the change, which Undo gives back, and after it, which Redo does.
        let selectionBefore: NSRange
        let selectionAfter: NSRange
    }

    struct Step {
        fileprivate(set) var changes: [NoteTextChange]
        /// What the Edit menu says after "Undo" and "Redo".
        let actionName: String
        /// Nil for a change made beside the note's text, as in its properties or its file: the cursor stays on its character.
        let selectionBefore: NSRange?
        fileprivate(set) var selectionAfter: NSRange?
        fileprivate let place: ObjectIdentifier?
        fileprivate var characterCount = 0

        /// The changes that take the step, in the order to make them in.
        func changes(taking direction: Direction) -> [NoteTextChange] {
            direction == .undo ? changes.reversed().map(\.reversed) : changes
        }

        /// Letters typed and deleted again leave nothing to take back.
        fileprivate var isWithoutChange: Bool { changes.isEmpty }
    }

    private let limits: Limits
    /// Oldest first.
    private var undoSteps: [Step] = []
    /// The one to make again first is the last.
    private var redoSteps: [Step] = []
    private var characterCount = 0
    /// Whether the newest step was changed in this turn of the run loop: what else the same place changes in it is one step
    /// with it, as in any undo manager.
    private(set) var isStepOpen = false
    /// Whether the newest step is a run of typing, which goes on for as long as the next letter is typed or deleted at its end.
    private var isTypingOpen = false
    /// Set while the changes of a step are made in the note, which are not to be recorded.
    private(set) var isTakingStep = false

    init(limits: Limits = NoteHistory.standardLimits) {
        self.limits = limits
    }

    var canUndo: Bool { undoSteps.contains { step in !step.isWithoutChange } }
    var canRedo: Bool { !redoSteps.isEmpty }
    var undoStepCount: Int { undoSteps.count { step in !step.isWithoutChange } }
    var redoStepCount: Int { redoSteps.count }

    func actionName(of direction: Direction) -> String {
        (direction == .undo ? undoSteps.last { step in !step.isWithoutChange } : redoSteps.last)?.actionName ?? ""
    }

    // MARK: Recording

    /// Takes in a change of the note's text. `edit` is nil for one no editor made, which is a step of its own.
    func record(_ change: NoteTextChange, madeBy edit: Edit?, named actionName: String = "") {
        guard !isTakingStep else { return }
        forgetRedoSteps()
        // A word put in the place of another without selecting it, as by the autocorrection, can be taken back by itself.
        let isCorrection = edit?.kind == .typing && edit?.selectionBefore.length == 0 && !change.isInsertionOrDeletion
        let kind = isCorrection ? .command : edit?.kind
        if let edit, let kind, let last = undoSteps.last, isOneStep(last, with: kind, madeBy: edit) {
            add(change, toNewestStepEndingAt: edit.selectionAfter)
        } else {
            forgetNewestStepIfWithoutChange()
            undoSteps.append(Step(changes: [], actionName: kind?.actionName ?? actionName, selectionBefore: edit?.selectionBefore,
                                  selectionAfter: edit?.selectionAfter, place: edit?.place))
            add(change, toNewestStepEndingAt: edit?.selectionAfter)
        }
        isTypingOpen = edit != nil && kind != .command
        keepStepOpenForThisTurn()
        forgetOldestSteps()
    }

    private func isOneStep(_ last: Step, with kind: Edit.Kind, madeBy edit: Edit) -> Bool {
        guard last.place == edit.place else { return false }
        if isStepOpen { return true }
        guard isTypingOpen else { return false }
        return switch kind {
        case .typing: last.selectionAfter == edit.selectionBefore
        case .composition: true
        case .beginningOfComposition, .command: false
        }
    }

    private func add(_ change: NoteTextChange, toNewestStepEndingAt selection: NSRange?) {
        let index = undoSteps.count - 1
        if let lastChange = undoSteps[index].changes.last, let bothChanges = lastChange.followed(by: change) {
            undoSteps[index].changes.removeLast()
            if !bothChanges.isWithoutEffect { undoSteps[index].changes.append(bothChanges) }
        } else {
            undoSteps[index].changes.append(change)
        }
        undoSteps[index].selectionAfter = selection
        let newCount = undoSteps[index].changes.reduce(0) { count, change in count + change.characterCount }
        characterCount += newCount - undoSteps[index].characterCount
        undoSteps[index].characterCount = newCount
    }

    /// The cursor a command leaves once its text is in the note, where Redo puts it.
    func newestStepEnded(at selection: NSRange, in place: ObjectIdentifier) {
        guard isStepOpen, undoSteps.last?.place == place else { return }
        undoSteps[undoSteps.count - 1].selectionAfter = selection
    }

    /// Ends the newest step: what follows is one of its own, also in the same turn.
    func beginStepOfItsOwn() {
        isStepOpen = false
        isTypingOpen = false
    }

    private func keepStepOpenForThisTurn() {
        guard !isStepOpen else { return }
        isStepOpen = true
        DispatchQueue.main.async { [weak self] in self?.isStepOpen = false }
    }

    // MARK: Taking steps

    /// Hands the next step to `makeChanges`, which makes its changes in the note and answers whether they led to the text they
    /// were made for. If not, the steps are of another text, and all of them go rather than garble the note.
    @discardableResult
    func take(_ direction: Direction, _ makeChanges: (Step) -> Bool) -> Bool {
        guard !isTakingStep else { return false }
        beginStepOfItsOwn()
        forgetNewestStepIfWithoutChange()
        guard let step = direction == .undo ? undoSteps.popLast() : redoSteps.popLast() else { return false }
        isTakingStep = true
        let isTaken = makeChanges(step)
        isTakingStep = false
        guard isTaken else {
            removeAll()
            return false
        }
        if direction == .undo { redoSteps.append(step) } else { undoSteps.append(step) }
        return true
    }

    /// Goes along with an Undo or a Redo that changed the note without an editor, as of a tick in the reading view. A step that is
    /// not the next one here is recorded as any other change.
    func follow(_ direction: Direction, madeOf change: NoteTextChange, named actionName: String) {
        forgetNewestStepIfWithoutChange()
        let next = direction == .undo ? undoSteps.last : redoSteps.last
        guard next?.changes(taking: direction) == [change] else { return record(change, madeBy: nil, named: actionName) }
        take(direction) { _ in true }
    }

    // MARK: Forgetting

    func removeAll() {
        undoSteps = []
        redoSteps = []
        characterCount = 0
        beginStepOfItsOwn()
    }

    private func forgetRedoSteps() {
        guard !redoSteps.isEmpty else { return }
        characterCount -= redoSteps.reduce(0) { count, step in count + step.characterCount }
        redoSteps = []
    }

    private func forgetNewestStepIfWithoutChange() {
        if undoSteps.last?.isWithoutChange == true { undoSteps.removeLast() }
    }

    private func forgetOldestSteps() {
        var forgottenCount = 0
        while undoSteps.count - forgottenCount > 1,
              undoSteps.count - forgottenCount > limits.stepCount || characterCount > limits.characterCount {
            characterCount -= undoSteps[forgottenCount].characterCount
            forgottenCount += 1
        }
        undoSteps.removeFirst(forgottenCount)
    }
}
