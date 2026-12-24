/**
 * File: AskGraphiteWording.swift
 * ------------------------------
 * Layer: UI
 * Description: What Ask Graphite says around an answer, in its sheet and through Siri.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import GraphiteCore

enum AskGraphiteWording {
    /// Under the empty field. Adding up and counting are not built: the model reads a few passages and would leave some out.
    static let introduction = "Graphite looks in the notes of this vault and answers on this device. "
        + "It reads a few passages at a time, so it can’t add up or count across many notes."

    /// The line above the passages when no answer is given.
    static func explanation(of answer: VaultAnswer) -> String? {
        switch answer {
        case .answered: nil
        case .unsure: "Graphite is not sure of the answer. This is what your notes say:"
        case .notInNotes(let closest) where closest.isEmpty: "Your notes don’t seem to say. No note has the words of the question."
        case .notInNotes: "Your notes don’t seem to say. These come closest:"
        case .passagesOnly(_, let unavailability): "\(reason(for: unavailability)) These notes come closest:"
        }
    }

    static func reason(for unavailability: AnswerModelUnavailability) -> String {
        switch unavailability {
        case .deviceNotSupported: "This device can’t write answers."
        case .turnedOff: "Answers need Apple Intelligence, which is turned off in Settings."
        case .notReady: "Apple Intelligence is still being prepared on this device."
        case .unknown: "Answers can’t be written right now."
        }
    }

    static func message(for failure: AskGraphite.Failure) -> String {
        switch failure {
        case .vaultNotReady: "Graphite is still opening this vault. Try again in a moment."
        case .notesUnreadable: "Graphite could not read its index of your notes. Try again, or rebuild the index in Settings."
        }
    }

    static func passages(of answer: VaultAnswer) -> [NotePassage] {
        switch answer {
        case .answered(_, let sources): sources
        case .unsure(let passages), .notInNotes(let passages), .passagesOnly(let passages, _): passages
        }
    }

    /// What Siri says: the answer with its note, or the note's own words where Graphite is not sure.
    static func spoken(_ answer: VaultAnswer, to question: String) -> String {
        switch answer {
        case .answered(let text, _): return text
        case .notInNotes: return "Your notes don’t seem to say."
        case .unsure(let passages), .passagesOnly(let passages, _):
            guard let passage = passages.first else { return "Your notes don’t seem to say." }
            return "I’m not sure, but your note \(passage.path.stem) says: “\(passage.readableExcerpt(sharingWordsWith: question))”"
        }
    }

    /// Where a passage stands: its folder, then its headings.
    static func place(of passage: NotePassage) -> String {
        ([passage.path.parent.rawValue].filter { folder in !folder.isEmpty } + passage.headings).joined(separator: " › ")
    }
}
