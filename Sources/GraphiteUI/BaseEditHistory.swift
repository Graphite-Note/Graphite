/**
 * File: BaseEditHistory.swift
 * ---------------------------
 * Layer: UI
 * Description: The edits a base made to its own file and to its notes, newest last, so Undo can put each file back as
 *              it was before the edit.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import Foundation
import Observation
import GraphiteCore

/// One edit a base saved: the file's text before it and the revision the edit saved. Undo writes the text back only
/// while the file is still at that revision, so an edit made in another app since is never undone.
struct BaseEditStep: Sendable {
    enum File: Hashable, Sendable {
        /// The `.base` file's own text: a filter, a column, a sort.
        case definition
        /// A note a cell edit, a card move or New's values changed.
        case note(VaultPath)
    }

    fileprivate(set) var file: File
    let previousText: String
    let savedRevision: FileRevision
    /// The step in the window's history.
    var stepInWindow: StepsInWindowHistory.Step?

    /// What Edit › Undo says after "Undo".
    fileprivate var historyName: String {
        switch file {
        case .definition: "Change Base"
        case .note(let path): "Change “\(path.stem)”"
        }
    }
}

/// The base's undo steps. Kept with the base's model, so it lasts while the base is open, and bounded: a long session
/// of edits keeps the newest steps and at most `maximumHeldBytes` of earlier text.
@MainActor @Observable
final class BaseEditHistory {
    static let maximumStepCount = 30
    static let maximumHeldBytes = 4 * 1_048_576

    private(set) var steps: [BaseEditStep] = []
    /// The steps in the history of the window that shows the base, where Edit › Undo and ⌘Z find them.
    @ObservationIgnored let windowSteps = StepsInWindowHistory()
    /// Takes the newest step back, as the base's Undo does; set by the view that shows the base.
    @ObservationIgnored var takeBackNewest: (() -> Void)?

    var canUndo: Bool { !steps.isEmpty }

    func record(_ step: BaseEditStep) {
        // A note too large to keep would push out every other step; it is simply not undoable.
        guard step.previousText.utf8.count <= Self.maximumHeldBytes else { return }
        let stepInWindow = StepsInWindowHistory.Step(name: step.historyName) { [weak self] _ in
            // After the window's Undo, which closes its group before the file changes. There is no Redo, as with the button.
            Task { @MainActor in self?.takeBackNewest?() }
            return false
        }
        var step = step
        step.stepInWindow = stepInWindow
        steps.append(step)
        windowSteps.add(stepInWindow)
        var heldBytes = steps.reduce(0) { total, heldStep in total + heldStep.previousText.utf8.count }
        while steps.count > Self.maximumStepCount || heldBytes > Self.maximumHeldBytes {
            let oldestStep = steps.removeFirst()
            if let stepInWindow = oldestStep.stepInWindow { windowSteps.remove(stepInWindow) }
            heldBytes -= oldestStep.previousText.utf8.count
        }
    }

    /// The steps of a moved or renamed note, or of those in a moved folder, are undone where the note is now.
    func followMove(from oldPath: VaultPath, to newPath: VaultPath) {
        for position in steps.indices {
            guard case .note(let notePath) = steps[position].file, notePath.isInside(oldPath),
                  let movedPath = try? notePath.replacingPrefix(oldPath, with: newPath) else { continue } // Cannot be named there: Undo says so.
            steps[position].file = .note(movedPath)
        }
    }

    /// Removes and returns the newest step.
    func takeNewest() -> BaseEditStep? {
        guard let step = steps.popLast() else { return nil }
        if let stepInWindow = step.stepInWindow { windowSteps.remove(stepInWindow) }
        return step
    }
}
