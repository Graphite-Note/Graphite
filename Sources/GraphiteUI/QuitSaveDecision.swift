/**
 * File: QuitSaveDecision.swift
 * ----------------------------
 * Layer: UI
 * Description: Whether Graphite quits once saving the open documents has ended, and what it says and asks when it does not.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 25/12/2026
 */

import Foundation

/// How saving the open documents ended when the person asked to quit.
enum QuitSaveOutcome {
    case succeeded
    /// A save failed and what it held could not be kept anywhere else.
    case failed(any Error)
    /// The deadline passed while a save was still running.
    case timedOut
    /// Something could not be saved, or a save did not end in time, but all of it is in
    /// drafts outside the vault, which come back when the document opens next.
    case keptInDrafts
}

/// Why Graphite stays open instead of quitting.
enum QuitBlockingReason: Equatable {
    case saveFailed(errorDescription: String)
    case saveTooSlow

    /// What the workspace's alert tells the person, who can then resolve the conflict or
    /// save a copy of the note before quitting again.
    var presentedMessage: String {
        switch self {
        case .saveFailed(let errorDescription):
            return "Graphite did not quit because a note could not be saved, and quitting would lose what you typed. Resolve the conflict or save a copy of the note, then quit again. " + errorDescription
        case .saveTooSlow:
            return "Graphite did not quit because saving your notes is taking longer than expected, "
                + "and quitting now could lose what you typed or pasted. Try quitting again in a moment."
        }
    }
}

extension QuitBlockingReason {
    /// What the alert says when quitting now would lose `losses`, one line each: a save that takes long is one of a note, or
    /// the files of an import.
    func presentedMessage(losing losses: [String]) -> String {
        guard self == .saveTooSlow, !losses.isEmpty else { return presentedMessage }
        return "Graphite did not quit because it has not finished. Quitting now would lose:\n" + QuitAnywayQuestion.list(of: losses)
            + "\n\nTry quitting again in a moment."
    }
}

/// Asked when Graphite could not quit twice in a row: whether to quit all the same, with what goes then.
struct QuitAnywayQuestion: Equatable {
    let title = "Quit Graphite and lose what is not saved?"
    let message: String

    /// The first refusal gives the save, or the person, another moment.
    static func isDue(afterRefusalsInARow refusals: Int) -> Bool { refusals >= 2 }

    /// - Parameter losses: One line each; with none, only that something is still being saved is known.
    init(reason: QuitBlockingReason, losses: [String]) {
        let cause = switch reason {
        case .saveFailed(let errorDescription): "Saving failed again. " + errorDescription
        case .saveTooSlow: "Saving has not ended again. A disk, a server or iCloud Drive may not be answering."
        }
        message = cause + "\n\nQuitting now loses:\n" + Self.list(of: losses.isEmpty ? ["What is still being saved."] : losses)
    }

    fileprivate static func list(of losses: [String]) -> String { losses.map { loss in "• " + loss }.joined(separator: "\n") }
}

/// Whether Graphite quits once saving the open documents has ended. It quits when nothing
/// is left only in memory: every save succeeded, or what could not be saved is in a draft
/// outside the vault. So a note that can never be saved does not keep Graphite open for
/// good, and text that is nowhere else does.
struct QuitSaveDecision: Equatable {
    let allowsTermination: Bool
    let blockingReason: QuitBlockingReason?

    init(outcome: QuitSaveOutcome) {
        switch outcome {
        case .succeeded, .keptInDrafts:
            allowsTermination = true
            blockingReason = nil
        case .failed(let error):
            allowsTermination = false
            blockingReason = .saveFailed(errorDescription: error.localizedDescription)
        case .timedOut:
            allowsTermination = false
            blockingReason = .saveTooSlow
        }
    }
}
