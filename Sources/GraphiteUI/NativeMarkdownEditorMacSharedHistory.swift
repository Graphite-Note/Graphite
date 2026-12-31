/**
 * File: NativeMarkdownEditorMacSharedHistory.swift
 * ------------------------------------------------
 * Layer: UI
 * Description: One history of Undo for a note open in several places on the Mac: each editor takes in the others' steps.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore

extension NativeMarkdownEditor.Coordinator {
    /// Makes the note's history here one with those of its other places.
    func connectHistoryWithOtherPlaces(of textView: NSTextView) {
        session.stepsMadeElsewhere.undoManager = noteUndoManager
        noteUndoManager.stepsMadeElsewhere = session.stepsMadeElsewhere
        session.stepsMadeElsewhere.discardWaitingSteps()
        noteUndoManager.historiesElsewhere = { [weak self] in
            self?.session.siblings.compactMap { sibling in sibling.stepsMadeElsewhere.undoManager as? MacEditorUndoManager } ?? []
        }
        noteUndoManager.takeStepForAnotherPlace = { [weak self, weak textView] change in
            guard let self, let textView else { return false }
            return self.takeStepForAnotherPlace(change, in: textView)
        }
        noteUndoManager.didTakeStep = { [weak self, weak textView] change in
            guard let self else { return }
            // Code an Undo or a Redo changed is not formatted as the cursor leaves it: that would be a new edit, which ends
            // what can be redone, and the next Undo would only take the formatting back.
            self.styling.forgetVisitedCodeBlock()
            guard let textView else { return }
            self.takeInHistoryStepBesidePictures(change, in: textView) { self.publishHistoryStep(change, in: textView) }
        }
    }

    func disconnectHistoryFromOtherPlaces() {
        guard session.stepsMadeElsewhere.undoManager === noteUndoManager else { return }
        session.stepsMadeElsewhere.undoManager = nil
        session.stepsMadeElsewhere.discardWaitingSteps()
    }

    /// Whether the session's text has changed without this editor since it took it in.
    var hasTextFromElsewhere: Bool {
        !session.stepsMadeElsewhere.waitingSteps.isEmpty || !session.text.isExactly(lastSynchronizedText)
    }

    /// Gives the session the text of the editor, which the note's other places take in with the step it belongs to.
    func publishText(_ text: String, madeBy change: NoteStepsMadeElsewhere.Change? = nil) {
        session.stepsMadeElsewhere.changeOfEditor = change ?? .edit(noteUndoManager.currentStep)
        session.text = text
        session.stepsMadeElsewhere.changeOfEditor = nil
    }

    /// Gives the other places an Undo or a Redo once all of it is done, at once: the next one can be theirs. One that changed
    /// no text is a step for them all the same.
    private func publishHistoryStep(_ change: NoteStepsMadeElsewhere.Change, in textView: NSTextView) {
        settleTextChange(in: textView)
        let editVersion = session.editVersion
        publish(textView, madeBy: change)
        guard session.editVersion == editVersion else { return }
        for sibling in session.siblings {
            sibling.takeStep(NoteStepsMadeElsewhere.Step(text: session.text, change: change, actionName: ""))
        }
    }

    /// Shows the text the session got without this editor: each step as one in the history here, and what is left as an edit.
    func showTextFromElsewhere(in textView: NSTextView) {
        keepingCursorBesidePictures(in: textView) { takeInTextFromElsewhere(in: textView) }
    }

    private func takeInTextFromElsewhere(in textView: NSTextView) {
        isTakingInSteps = true
        for step in session.stepsMadeElsewhere.takeWaitingSteps() {
            switch step.change {
            case .edit(let undoStep): makeEdit(of: undoStep, named: step.actionName, to: step.text, in: textView)
            case .undo, .redo: follow(step.change, to: step.text, in: textView)
            }
        }
        isTakingInSteps = false
        replaceText(with: session.text, in: textView)
        session.selection = textView.selectedRange()
        session.undoAvailability.refresh()
    }

    /// Makes a change of another place's step, and one step of all changes that place made in it.
    private func makeEdit(of undoStep: NoteUndoStep, named actionName: String, to newText: String, in textView: NSTextView) {
        let change = showDifference(to: newText, in: textView)
        if let last = noteUndoManager.lastStepMadeElsewhere, last.madeAs === undoStep, last.step === noteUndoManager.currentStep {
            if let change { last.edits.append(change) }
            return
        }
        let edits = EditsMadeElsewhere(change.map { change in [change] } ?? [])
        noteUndoManager.beginStepOfItsOwn()
        register(edits)
        noteUndoManager.setActionName(actionName)
        noteUndoManager.lastStepMadeElsewhere = (madeAs: undoStep, step: noteUndoManager.currentStep, edits: edits)
    }

    private func register(_ edits: EditsMadeElsewhere) {
        noteUndoManager.registerUndo(withTarget: self) { coordinator in coordinator.takeBack(edits) }
    }

    /// Runs in an Undo or a Redo, which goes to the text as for typing (`goToTextPutBack`).
    private func takeBack(_ edits: EditsMadeElsewhere) {
        guard let textView = scrollView?.documentView as? NSTextView else { return }
        let reversedEdits = edits.reversed
        for change in reversedEdits.changes { replaceWithoutRecording(change.range, with: change.replacement, in: textView) }
        register(reversedEdits)
    }

    /// Goes back or forth in the history here as another place did in its own, leaving the cursor and the view alone.
    private func follow(_ change: NoteStepsMadeElsewhere.Change, to newText: String, in textView: NSTextView) {
        guard let textStorage = textView.textStorage else { return }
        // As after an Undo made here: the code is not formatted as the cursor leaves it.
        styling.forgetVisitedCodeBlock()
        let source = NSString(string: textStorage.string)
        let outcome = keepingPlace(in: textView) {
            noteUndoManager.follow(change, wasWithoutChange: source.isEqual(to: newText)) { textStorage.string.isExactly(newText) }
        }
        switch outcome {
        case .arrived: return
        case .differs: makeEdit(of: NoteUndoStep(), named: "", to: newText, in: textView)
        case .ended:
            // A step from before this editor was there: what the history here holds was made on another text. From now on
            // Undo here asks the place that has the step.
            let shownChange = showDifference(to: newText, in: textView)
            noteUndoManager.removeAllActions()
            guard noteUndoManager.isAskingElsewhere, let shownChange else { return }
            noteUndoManager.leavesCursorToEditor = true
            goToTextPutBack(at: NSRange(location: shownChange.range.location, length: shownChange.replacement.utf16.count), in: textView)
        }
    }

    /// Takes a step for a place of the note whose own history does not reach that far back.
    /// - Returns: Whether there was one.
    private func takeStepForAnotherPlace(_ change: NoteStepsMadeElsewhere.Change, in textView: NSTextView) -> Bool {
        guard !textView.hasMarkedText() else { return false }
        // Behind another tab the editor does not follow what changes its text: it would give the note the text of before.
        let isHidden = !session.isEditorAttached
        if isHidden { followCharacterEdits(in: textView) }
        defer { if isHidden { stopObservingCharacterEdits() } }
        if hasTextFromElsewhere { showTextFromElsewhere(in: textView) }
        isTakingInSteps = true
        let isTaken = keepingPlace(in: textView) { noteUndoManager.follow(change, wasWithoutChange: false) { true } } == .arrived
        isTakingInSteps = false
        if isTaken { publishHistoryStep(change, in: textView) }
        return isTaken
    }

    /// Takes steps of the history, which select and show what they change, with the cursor and the text shown left as they are.
    private func keepingPlace(in textView: NSTextView, _ takeSteps: () -> MacEditorUndoManager.FollowOutcome) -> MacEditorUndoManager.FollowOutcome {
        let source = NSString(string: textView.string), selection = textView.selectedRange()
        let viewOrigin = textView.visibleRect.origin, topLineBefore = topLine(of: textView)
        let outcome = takeSteps()
        settleTextChange(in: textView)
        let newSource = textView.string as NSString
        guard let change = TextDifference.changedRanges(from: source, to: newSource) else { return outcome }
        textView.setSelectedRange(TextDifference.selection(selection, from: source, to: newSource, changedAt: change))
        textView.scroll(viewOrigin)
        guard let topLineBefore, change.replacedRange.location < topLineBefore.location else { return outcome }
        putLineBack(at: TextDifference.selection(NSRange(location: topLineBefore.location, length: 0), from: source, to: newSource, changedAt: change).location,
                    distanceBelowTop: topLineBefore.distanceBelowTop, in: textView)
        return outcome
    }

    /// Replaces what differs from `newText` without a step of Undo, and answers with the change.
    private func showDifference(to newText: String, in textView: NSTextView) -> NoteTextChange? {
        guard let textStorage = textView.textStorage else { return nil }
        let source = NSString(string: textStorage.string), newSource = newText as NSString
        guard let change = TextDifference.changedRanges(from: source, to: newSource) else { return nil }
        let replacement = newSource.substring(with: change.replacementRange)
        let selection = TextDifference.selection(textView.selectedRange(), from: source, to: newSource, changedAt: change)
        let keepTopLine = topLineKeeping(in: textView, from: source, to: newSource, changedAt: change)
        replaceWithoutRecording(change.replacedRange, with: replacement, in: textView)
        if NSMaxRange(selection) <= textStorage.length { textView.setSelectedRange(selection) }
        keepTopLine?()
        return NoteTextChange(range: change.replacedRange, replacedText: source.substring(with: change.replacedRange), replacement: replacement)
    }

    /// What is typed here afterwards is a step of its own, never joined with the typing before the change.
    private func replaceWithoutRecording(_ range: NSRange, with replacement: String, in textView: NSTextView) {
        guard let textStorage = textView.textStorage, NSMaxRange(range) <= textStorage.length else { return }
        textView.breakUndoCoalescing()
        noteUndoManager.disableUndoRegistration()
        isApplyingOwnEdit = true
        if textView.shouldChangeText(in: range, replacementString: replacement) {
            textStorage.replaceCharacters(in: range, with: replacement)
            textView.didChangeText()
        }
        isApplyingOwnEdit = false
        noteUndoManager.enableUndoRegistration()
        textView.breakUndoCoalescing()
    }
}
#endif
