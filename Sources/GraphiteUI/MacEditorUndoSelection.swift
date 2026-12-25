/**
 * File: MacEditorUndoSelection.swift
 * ----------------------------------
 * Layer: UI
 * Description: Undo and Redo of an editing command on the Mac give back the selection the note had before and after it, and any
 *              other Undo and Redo go to what they changed.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */

#if os(macOS)
import AppKit

/// The selections around one command's edit. By itself AppKit leaves the cursor at the end of the text an Undo or a Redo
/// put back: for an edit that reaches further than the place it was made at (Return in a numbered list also counts the
/// items below, a footnote's definition stands at the note's end) that was far away, with the view scrolled there.
@MainActor
final class MacEditorUndoSelection {
    private enum Moment { case beforeEdit, afterEdit }

    private weak var textView: NSTextView?
    private weak var undoManager: MacEditorUndoManager?
    private let selectionBefore: [NSValue]
    private var selectionAfter: [NSValue] = []
    /// Whether the edit was made where the cursor was. The cursor of an edit made elsewhere, as with a block's handle, is
    /// put back without scrolling away from what changed.
    private let wasMadeAtCursor: Bool
    /// Where the view was scrolled to as the Undo or Redo under way began.
    private var scrollPlace: NSPoint?

    private init(textView: NSTextView, undoManager: MacEditorUndoManager, editedRange: NSRange) {
        self.textView = textView
        self.undoManager = undoManager
        selectionBefore = textView.selectedRanges
        let cursor = textView.selectedRange()
        wasMadeAtCursor = cursor.location <= NSMaxRange(editedRange) && NSMaxRange(cursor) >= editedRange.location
    }

    /// Runs `change`, which edits the text through `textView` and selects what the command leaves selected, as one step of
    /// Undo with the selections around it. `change` answers false when the edit was refused: nothing is recorded then.
    static func recording(in textView: NSTextView, undoManager: MacEditorUndoManager, editedRange: NSRange, _ change: () -> Bool) {
        let undoSelection = MacEditorUndoSelection(textView: textView, undoManager: undoManager, editedRange: editedRange)
        textView.breakUndoCoalescing()
        // Undo runs a step's actions last to first and Redo first to last, so the one recorded before the text's own runs
        // after it in an Undo, and the one recorded after it runs after it in a Redo.
        undoSelection.register(.beforeEdit)
        guard change() else { return undoManager.removeAllActions(withTarget: undoSelection) }
        undoSelection.selectionAfter = textView.selectedRanges
        undoSelection.register(.afterEdit)
    }

    private func register(_ moment: Moment) {
        // The manager does not keep its targets; the action does.
        undoManager?.registerUndo(withTarget: self) { [self] _ in reach(moment) }
    }

    /// One of the two actions of the step: the first to run notes the view's place, the last puts the selection back.
    private func reach(_ moment: Moment) {
        let isLastAction = undoManager?.isUndoing == (moment == .beforeEdit)
        if isLastAction { select(moment == .beforeEdit ? selectionBefore : selectionAfter) } else { scrollPlace = textView?.visibleRect.origin }
        register(moment)
    }

    private func select(_ selection: [NSValue]) {
        guard undoManager?.isFollowing != true, let textView, let textLength = textView.textStorage?.length, !selection.isEmpty,
              selection.allSatisfy({ range in NSMaxRange(range.rangeValue) <= textLength }) else { return }
        undoManager?.leavesCursorToEditor = false
        textView.selectedRanges = selection
        guard wasMadeAtCursor else { return }
        // AppKit has scrolled to the end of the text it changed.
        if let scrollPlace { textView.scroll(scrollPlace) }
        textView.scrollRangeToVisible(textView.selectedRange())
    }
}

/// A note's own history on the Mac, which tells whether the cursor is still to be taken to what an Undo or a Redo changed,
/// and goes on in the note's other places where it has no step itself (`NoteStepsMadeElsewhere`).
final class MacEditorUndoManager: UndoManager {
    /// From an Undo or a Redo that put no selection back itself until the editor has taken in its text.
    var leavesCursorToEditor = false
    /// Called after each Undo and Redo asked for here; set by the editor.
    var didTakeStep: ((NoteStepsMadeElsewhere.Change) -> Void)?
    /// The step being made, or the last one: a new one with each group of actions, which typing goes on filling.
    private(set) var currentStep = NoteUndoStep()
    /// The step last taken in from another place, the step it is here, and its edits, which that place can add to.
    var lastStepMadeElsewhere: (madeAs: NoteUndoStep, step: NoteUndoStep, edits: EditsMadeElsewhere)?
    /// The histories of the note's other places.
    var historiesElsewhere: (() -> [MacEditorUndoManager])?
    /// Takes a step here for another place and answers whether there was one; set by the editor.
    var takeStepForAnotherPlace: ((NoteStepsMadeElsewhere.Change) -> Bool)?
    /// The steps of other places this editor, behind another tab, has not taken in yet.
    weak var stepsMadeElsewhere: NoteStepsMadeElsewhere?
    /// Set while an Undo or a Redo runs: only all of it is a text the note had.
    private(set) var isTakingStep = false
    /// Set while the history goes where another place went, which leaves the cursor and the view here alone.
    private(set) var isFollowing = false
    /// Set while another place takes the step for this one.
    private(set) var isAskingElsewhere = false

    enum FollowOutcome { case arrived, differs, ended }

    override var canUndo: Bool { super.canUndo || historyElsewhere(with: .undo) != nil }
    override var canRedo: Bool { super.canRedo || historyElsewhere(with: .redo) != nil }
    override var undoActionName: String { super.canUndo ? super.undoActionName : historyElsewhere(with: .undo)?.ownUndoActionName ?? "" }
    override var redoActionName: String { super.canRedo ? super.redoActionName : historyElsewhere(with: .redo)?.ownRedoActionName ?? "" }
    /// The names a history answers another place with, never asked on: two editors behind other tabs, each with steps still to
    /// take in, asked each other without end.
    private var ownUndoActionName: String { super.canUndo ? super.undoActionName : "" }
    private var ownRedoActionName: String { super.canRedo ? super.redoActionName : "" }

    /// The history of another place that has the step this one has not.
    private func historyElsewhere(with change: NoteStepsMadeElsewhere.Change) -> MacEditorUndoManager? {
        historiesElsewhere?().first { history in history.hasOwnStep(change) }
    }

    private func hasOwnStep(_ change: NoteStepsMadeElsewhere.Change) -> Bool {
        if case .redo = change { return stepsMadeElsewhere?.leavesRedo(super.canRedo) ?? super.canRedo }
        return stepsMadeElsewhere?.leavesUndo(super.canUndo) ?? super.canUndo
    }

    override func beginUndoGrouping() {
        if groupingLevel == 0 { currentStep = NoteUndoStep() }
        super.beginUndoGrouping()
    }

    override func undo() {
        if super.canUndo { take(.undo) { super.undo() } } else { askElsewhere(for: .undo) }
    }

    override func redo() {
        if super.canRedo { take(.redo) { super.redo() } } else { askElsewhere(for: .redo) }
    }

    private func take(_ change: NoteStepsMadeElsewhere.Change, takeStep: () -> Void) {
        leavesCursorToEditor = true
        isTakingStep = true
        takeStep()
        isTakingStep = false
        didTakeStep?(change)
    }

    /// The step was made before this editor was there: a place that has it takes it, and this one follows.
    private func askElsewhere(for change: NoteStepsMadeElsewhere.Change) {
        isAskingElsewhere = true
        defer { isAskingElsewhere = false }
        _ = historiesElsewhere?().contains { history in history.hasOwnStep(change) && history.takeStepForAnotherPlace?(change) == true }
    }

    /// Takes the step another place took. Where the two histories came apart, by a step that changed nothing in one of them,
    /// the text tells which step it was; without one that leads to the text, the history is left as it was.
    /// - Parameter wasWithoutChange: The step changed no text there, so this history may not have it.
    func follow(_ change: NoteStepsMadeElsewhere.Change, wasWithoutChange: Bool, until hasArrived: () -> Bool) -> FollowOutcome {
        var isUndo = false
        if case .undo = change { isUndo = true }
        isFollowing = true
        defer { isFollowing = false }
        guard isUndo ? super.canUndo : super.canRedo else { return wasWithoutChange ? .arrived : .ended }
        var stepsTaken = 0
        let maximumSteps = wasWithoutChange ? 1 : 4
        while stepsTaken < maximumSteps, isUndo ? super.canUndo : super.canRedo {
            if isUndo { super.undo() } else { super.redo() }
            stepsTaken += 1
            if hasArrived() { return .arrived }
        }
        for _ in 0..<stepsTaken { if isUndo { super.redo() } else { super.undo() } }
        return wasWithoutChange ? .arrived : .differs
    }
}

extension NativeMarkdownEditor.Coordinator {
    /// Takes the cursor to the text an Undo or a Redo changed, as Obsidian does. AppKit leaves it where the person had
    /// clicked since: the text changed out of sight, and nothing seemed to happen. A drawn table is only scrolled to, as
    /// the cursor in it would show its source. A folded section it lies in opens.
    func goToTextPutBack(at editedRange: NSRange, in textView: NSTextView) {
        guard noteUndoManager.leavesCursorToEditor else { return }
        noteUndoManager.leavesCursorToEditor = false
        let selection = textView.selectedRange(), end = NSMaxRange(editedRange)
        guard textView.window?.firstResponder === textView, end <= (textView.textStorage?.length ?? 0) else { return }
        unfoldSections(hiding: end, in: textView)
        guard selection.location > end || NSMaxRange(selection) < editedRange.location else { return textView.scrollRangeToVisible(selection) }
        let isInDrawnTable = concealedEntries(in: textView).contains { entry in
            entry.block.kind == .table && entry.range.location <= end && end <= NSMaxRange(entry.range)
        }
        if !isInDrawnTable {
            styling.forgetVisitedCodeBlock()
            textView.setSelectedRange(NSRange(location: end, length: 0))
        }
        textView.scrollRangeToVisible(NSRange(location: end, length: 0))
    }
}
#endif
