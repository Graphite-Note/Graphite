/**
 * File: AskGraphiteSheet.swift
 * ----------------------------
 * Layer: UI
 * Description: The Ask Graphite sheet: a question, its answer from the vault's notes, and the notes the answer is from.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import GraphiteCore
import SwiftUI

struct AskGraphiteSheet: View {
    @Bindable var question: AskGraphite
    let openPassage: @MainActor (NotePassage) -> Void
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section { questionField }
                stage
            }
            .formStyle(.grouped)
            .navigationTitle(CorePlugin.askGraphite.title)
            #if canImport(UIKit)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { question.close() } }
            }
        }
        .sheetMinimumSize(width: 480, height: 420)
        // Asked from the search, the answer is on its way: the keyboard would only cover it.
        .onAppear { isFieldFocused = question.stage == .asking }
    }

    private var questionField: some View {
        HStack(alignment: .firstTextBaseline) {
            // One line that grows with a long question; Return asks.
            TextField("Question", text: $question.typedQuestion, prompt: Text("What do you want to know?"), axis: .vertical)
                .labelsHidden()
                .textFieldStyle(.plain)
                .lineLimit(1...4)
                .focused($isFieldFocused)
                .submitLabel(.search)
                .onSubmit(ask)
                .onChange(of: question.typedQuestion) { _, typed in
                    // A field that grows takes Return as a new line on the iPad and the iPhone.
                    guard typed.contains(where: \.isNewline) else { return }
                    question.typedQuestion = typed.split(whereSeparator: \.isNewline).joined(separator: " ")
                    ask()
                }
            Button("Ask", systemImage: "arrow.up.circle.fill", action: ask)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .imageScale(.large)
                .help("Ask")
                .disabled(!question.canAsk)
                .frame(minWidth: GraphiteChrome.minimumTarget, minHeight: GraphiteChrome.minimumTarget)
        }
    }

    @ViewBuilder private var stage: some View {
        switch question.stage {
        case .asking:
            Section {} footer: { Text(AskGraphiteWording.introduction) }
        case .answering:
            Section {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Reading your notes…").foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        case .answered(let askedQuestion, let answer):
            AskGraphiteAnswer(question: askedQuestion, answer: answer, openPassage: openPassage)
        case .failed(_, let failure):
            Section { Text(AskGraphiteWording.message(for: failure)) }
        }
    }

    private func ask() {
        guard question.canAsk else { return }
        isFieldFocused = false
        question.ask()
    }
}

/// The answer and the passages under it.
struct AskGraphiteAnswer: View {
    let question: String
    let answer: VaultAnswer
    let openPassage: @MainActor (NotePassage) -> Void

    var body: some View {
        if case .answered(let text, _) = answer {
            Section {
                Text(text)
                    .interfaceFont(.title3)
                    .textSelection(.enabled)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        let passages = AskGraphiteWording.passages(of: answer)
        if let explanation = AskGraphiteWording.explanation(of: answer) {
            Section { Text(explanation) }
        }
        if !passages.isEmpty {
            Section(isAnswered ? "From Your Notes" : "Notes") {
                ForEach(passages, id: \.self) { passage in
                    AnswerPassageRow(passage: passage, wantedText: wantedText) { openPassage(passage) }
                }
            }
        }
    }

    private var isAnswered: Bool {
        if case .answered = answer { true } else { false }
    }

    /// What the line shown of each note should share words with.
    private var wantedText: String {
        if case .answered(let text, _) = answer { question + " " + text } else { question }
    }
}

/// A note an answer is from: its name, its place, and the line that says it. Choosing it opens the note there.
struct AnswerPassageRow: View {
    let passage: NotePassage
    let wantedText: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 3) {
                Text(passage.path.stem).interfaceFont(.body).lineLimit(1)
                let place = AskGraphiteWording.place(of: passage)
                if !place.isEmpty { Text(place).interfaceFont(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                Text(passage.readableExcerpt(sharingWordsWith: wantedText)).interfaceFont(.caption).foregroundStyle(.secondary).lineLimit(4)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the note")
    }
}

/// Shows the Ask Graphite sheet over the window.
struct AskGraphitePresentation: ViewModifier {
    let question: AskGraphite
    let accentColor: Color
    let openPassage: @MainActor (NotePassage) -> Void

    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(get: { question.isPresented }, set: { isPresented in if !isPresented { question.close() } })) {
            AskGraphiteSheet(question: question) { passage in
                question.close()
                openPassage(passage)
            }
            .tint(accentColor)
            .closesSheetWithCommandW()
        }
    }
}

/// Offers to ask what was typed in the search, when it reads as a question or a request and not as a word to find.
struct AskSearchedQuestionRow: View {
    /// Fewer words are looked for, not asked.
    static let fewestWords = 4

    let query: String
    let isEnabled: Bool
    let ask: (String) -> Void

    var body: some View {
        if isEnabled, Self.readsAsQuestion(query) {
            Button { ask(query) } label: {
                Label("Ask Graphite", systemImage: CorePlugin.askGraphite.systemImage).lineLimit(1).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .selectionDisabled()
            .help("Answers this from your notes")
        }
    }

    /// Whether `query` ends with a question mark or has several words, and no search operator, quotes or patterns.
    static func readsAsQuestion(_ query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(where: { character in "\":()/[]".contains(character) }), !trimmed.hasPrefix("-") else { return false }
        if trimmed.count > 1, let last = trimmed.last, "?？؟".contains(last) { return true }
        return VaultQuestion.words(in: trimmed).count >= fewestWords
    }
}
