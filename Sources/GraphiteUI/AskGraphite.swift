/**
 * File: AskGraphite.swift
 * -----------------------
 * Layer: UI
 * Description: The question a window asks about its vault's notes, and what became of it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation
import GraphiteCore
import Observation

/// One window's Ask Graphite sheet: one question at a time, answered from the open vault. A new question, closing the sheet
/// and leaving the vault end the one that runs. Nothing is kept of a question once the sheet closes.
@MainActor @Observable
final class AskGraphite {
    enum Failure: Equatable {
        /// The vault's index is still being opened.
        case vaultNotReady
        case notesUnreadable
    }

    enum Stage: Equatable {
        case asking
        case answering(question: String)
        case answered(question: String, VaultAnswer)
        case failed(question: String, Failure)
    }

    private(set) var isPresented = false
    private(set) var stage = Stage.asking
    /// What the sheet's field holds.
    var typedQuestion = ""

    /// The answers of the open vault; nil while its index is not open.
    @ObservationIgnored private let answerer: @MainActor () -> VaultAnswerer?
    @ObservationIgnored private var answering: Task<Void, Never>?

    init(answerer: @escaping @MainActor () -> VaultAnswerer?) {
        self.answerer = answerer
    }

    var canAsk: Bool { !typedQuestion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Opens the sheet with nothing asked.
    func show() {
        isPresented = true
    }

    /// Opens the sheet and asks `question`.
    func show(asking question: String) {
        typedQuestion = question
        isPresented = true
        ask()
    }

    /// Answers the typed question.
    func ask() {
        guard canAsk else { return }
        let question = typedQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        answering?.cancel()
        guard let answerer = answerer() else {
            stage = .failed(question: question, .vaultNotReady)
            return
        }
        stage = .answering(question: question)
        answering = Task { [weak self] in
            let ended: Stage
            do {
                ended = .answered(question: question, try await answerer.answer(question, now: WallClock.currentDate(), calendar: .current))
            } catch {
                ended = .failed(question: question, .notesUnreadable)
            }
            guard !Task.isCancelled else { return }
            self?.stage = ended
        }
    }

    /// Closes the sheet and forgets the question.
    func close() {
        answering?.cancel()
        answering = nil
        isPresented = false
        stage = .asking
        typedQuestion = ""
    }

    /// Waits for the answer being written, for tests.
    var answeringTask: Task<Void, Never>? { answering }
}
