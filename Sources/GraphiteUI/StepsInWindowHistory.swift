/**
 * File: StepsInWindowHistory.swift
 * --------------------------------
 * Layer: UI
 * Description: The steps a base or a note's reading view has in the history of the window that shows it, for Edit › Undo and ⌘Z.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 31/12/2026
 */

import SwiftUI

/// The steps of a document that has no history of its own where the keyboard is. They are in the history of the window while
/// a view there shows the document, and leave it with the last such view: nothing is undone out of sight.
@MainActor
final class StepsInWindowHistory {
    /// One step, told from any other by being itself.
    @MainActor
    final class Step {
        /// What the Edit menu says after "Undo" and "Redo".
        let name: String
        /// Takes the step back, or makes it again for false; answers whether the other can follow.
        fileprivate let take: (_ isUndo: Bool) -> Bool

        init(name: String, take: @escaping (_ isUndo: Bool) -> Bool) {
            self.name = name
            self.take = take
        }
    }

    /// The steps that can be undone, oldest first.
    private(set) var steps: [Step] = []
    /// The steps that can be made again, for as long as the window shows the document.
    private var undoneSteps: [Step] = []
    private weak var windowHistory: UndoManager?
    /// The views that show the document: a base on both sides of a split is one.
    private var viewers: Set<ObjectIdentifier> = []

    func show(in windowHistory: UndoManager, by viewer: AnyObject) {
        viewers.insert(ObjectIdentifier(viewer))
        guard windowHistory !== self.windowHistory else { return }
        leaveWindowHistory()
        self.windowHistory = windowHistory
        for step in steps { put(step, in: windowHistory) }
    }

    func isNoLongerShown(by viewer: AnyObject) {
        guard viewers.remove(ObjectIdentifier(viewer)) != nil, viewers.isEmpty else { return }
        leaveWindowHistory()
    }

    func add(_ step: Step) {
        steps.append(step)
        undoneSteps = [] // A new step ends what can be made again, there too.
        if let windowHistory { put(step, in: windowHistory) }
    }

    func remove(_ step: Step) {
        steps.removeAll { heldStep in heldStep === step }
        windowHistory?.removeAllActions(withTarget: step)
    }

    func removeAll() {
        guard !steps.isEmpty || !undoneSteps.isEmpty else { return }
        for step in steps + undoneSteps { windowHistory?.removeAllActions(withTarget: step) }
        steps = []
        undoneSteps = []
    }

    private func leaveWindowHistory() {
        for step in steps + undoneSteps { windowHistory?.removeAllActions(withTarget: step) }
        undoneSteps = []
        windowHistory = nil
    }

    private func put(_ step: Step, in windowHistory: UndoManager) {
        // The steps of a document shown again come together; in one step of the window all of them were taken back at once.
        windowHistory.beginStepOfItsOwn()
        register(step, in: windowHistory)
    }

    private func register(_ step: Step, in windowHistory: UndoManager) {
        // The history does not keep its targets; the action does.
        windowHistory.registerUndo(withTarget: step) { [weak self, weak windowHistory, step] _ in
            guard let self, let windowHistory else { return }
            let isUndo = windowHistory.isUndoing, canTurn = step.take(isUndo)
            steps.removeAll { heldStep in heldStep === step }
            undoneSteps.removeAll { heldStep in heldStep === step }
            guard canTurn else { return }
            if isUndo { undoneSteps.append(step) } else { steps.append(step) }
            register(step, in: windowHistory)
        }
        windowHistory.setActionName(step.name)
    }
}

/// Gives the steps of the document this view shows to the history of its window while the view is on screen.
struct StepsInWindowHistoryWhileShown: ViewModifier {
    private final class Viewer {}

    let steps: StepsInWindowHistory
    @Environment(\.undoManager) private var undoManager
    @State private var viewer = Viewer()
    @State private var isOnScreen = false

    func body(content: Content) -> some View {
        content
            .onAppear { isOnScreen = true }
            .onDisappear {
                isOnScreen = false
                steps.isNoLongerShown(by: viewer)
            }
            .onChange(of: isOnScreen ? undoManager.map(ObjectIdentifier.init) : nil, initial: true) {
                guard isOnScreen, let windowHistory else { return }
                steps.show(in: windowHistory, by: viewer)
            }
    }

    /// The history of the window, not the one of the note around a base, whose steps are changes of its text.
    private var windowHistory: UndoManager? {
        #if os(macOS)
        undoManager is MacEditorUndoManager ? nil : undoManager
        #else
        guard SettingsDevice.current.takesBackFileActionsInWindowHistory else { return nil }
        guard let noteUndoManager = undoManager as? NoteUndoManager else { return undoManager }
        return noteUndoManager.historyAroundNote?()
        #endif
    }
}
