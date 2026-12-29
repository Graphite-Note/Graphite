/**
 * File: KeptAnswer.swift
 * ----------------------
 * Layer: UI
 * Description: One answer read from the vault, kept for as long as what it was read for stays the same.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

/// One answer that takes long to read, kept with what it was read for: asked for the same again, it is given without
/// reading. Asked for anything else, it is not given, and the next answer kept takes its place.
struct KeptAnswer<Question: Equatable, Answer> {
    private var kept: (question: Question, answer: Answer)?

    /// The answer to `question`, or nil when none is kept for it.
    func answer(to question: Question) -> Answer? {
        guard let kept, kept.question == question else { return nil }
        return kept.answer
    }

    mutating func keep(_ answer: Answer, for question: Question) {
        kept = (question, answer)
    }

    mutating func forget() {
        kept = nil
    }
}
