/**
 * File: BaseFilterExpressionField.swift
 * -------------------------------------
 * Layer: UI
 * Description: A typed filter expression of the view editor: its sample as the field's placeholder, and while typing,
 *              the base's property names, then the values the vault's notes give the compared property, to complete it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

import SwiftUI
import GraphiteCore

/// What the end of a typed filter expression can be completed with: a property's name, or a value of the property it
/// compares with `==` or `!=`.
enum BaseFilterExpressionCompletion: Equatable {
    case propertyName(typedPrefix: String)
    case value(propertyName: String, typedPrefix: String)

    /// At most this many suggestions show under the field.
    static let maximumSuggestionCount = 8

    // Regex is not Sendable, so each pattern is a literal made where it is used rather than a stored static.

    /// `course == "Sig`: the value of a comparison whose quote is still open.
    private static var openValue: Regex<(Substring, Substring, Substring)> { /([A-Za-z_][\w.\-]*)\s*(?:==|!=)\s*"([^"]*)$/ }
    /// `course == `: a comparison with no value yet.
    private static var missingValue: Regex<(Substring, Substring)> { /([A-Za-z_][\w.\-]*)\s*(?:==|!=)\s*$/ }
    /// `cou`: a name being typed, at the start or after a space, a bracket or an operator.
    private static var nameBeingTyped: Regex<(Substring, Substring)> { /(?:^|[\s(!&|,])([A-Za-z_][\w\-]*)$/ }

    /// Nil when the text ends with nothing to complete, such as a closed quote.
    static func completion(for text: String) -> BaseFilterExpressionCompletion? {
        if let match = text.firstMatch(of: openValue) {
            return .value(propertyName: notePropertyName(String(match.1)), typedPrefix: String(match.2))
        }
        if let match = text.firstMatch(of: missingValue) { return .value(propertyName: notePropertyName(String(match.1)), typedPrefix: "") }
        if let match = text.firstMatch(of: nameBeingTyped) { return .propertyName(typedPrefix: String(match.1)) }
        return nil
    }

    /// `note.status` and `status` name the same note property; the vault's values are kept by the bare name.
    private static func notePropertyName(_ reference: String) -> String {
        reference.hasPrefix("note.") ? String(reference.dropFirst("note.".count)) : reference
    }

    /// The candidates that fit what was typed: names starting with it, values containing it, the exact one left out.
    func suggestions(from candidates: [String]) -> [String] {
        let typedPrefix: String
        let fits: (String) -> Bool
        switch self {
        case .propertyName(let prefix):
            typedPrefix = prefix
            fits = { candidate in candidate.range(of: prefix, options: [.caseInsensitive, .anchored]) != nil }
        case .value(_, let prefix):
            typedPrefix = prefix
            fits = { candidate in prefix.isEmpty || candidate.localizedCaseInsensitiveContains(prefix) }
        }
        return Array(candidates.filter { candidate in candidate != typedPrefix && fits(candidate) }.prefix(Self.maximumSuggestionCount))
    }

    /// The text with its end completed by `suggestion`: a name as typed, a value quoted and its quote closed.
    func applying(_ suggestion: String, to text: String) -> String {
        switch self {
        case .propertyName(let typedPrefix):
            return String(text.dropLast(typedPrefix.count)) + suggestion
        case .value(_, let typedPrefix):
            let beforeValue = String(text.dropLast(typedPrefix.count))
            let opened = beforeValue.hasSuffix("\"") ? beforeValue : beforeValue.replacing(/\s+$/, with: "") + " \""
            let escaped = suggestion.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"")
            return opened + escaped + "\""
        }
    }
}

/// One typed filter of the view editor, with its sample as a placeholder and suggestions under it while typing.
struct BaseFilterExpressionField: View {
    @Binding var text: String
    /// The property names the base's notes use.
    let propertyNames: [String]
    /// The values the vault's notes give a property, most used first; nil offers names only.
    let values: ((String) async -> [String])?
    @State private var valueCandidates: [String] = []

    var body: some View {
        let completion = BaseFilterExpressionCompletion.completion(for: text)
        VStack(alignment: .leading, spacing: 6) {
            TextField("Filter", text: $text, prompt: Text(verbatim: "status == \"done\""))
                .labelsHidden()
                .multilineTextAlignment(.leading)
                .font(.body.monospaced())
                .literalTextEntry()
            if let completion {
                let suggestions = completion.suggestions(from: candidates(for: completion))
                if !suggestions.isEmpty { suggestionRow(suggestions, completion: completion) }
            }
        }
        .task(id: completion.flatMap(\.comparedPropertyName)) {
            guard let propertyName = completion.flatMap(\.comparedPropertyName), let values else {
                valueCandidates = []
                return
            }
            valueCandidates = await values(propertyName)
        }
    }

    private func candidates(for completion: BaseFilterExpressionCompletion) -> [String] {
        switch completion {
        case .propertyName: propertyNames
        case .value: valueCandidates
        }
    }

    private func suggestionRow(_ suggestions: [String], completion: BaseFilterExpressionCompletion) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(suggestions, id: \.self) { suggestion in
                    Button(suggestion) { text = completion.applying(completion.insertedText(for: suggestion), to: text) }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                }
            }
        }
        .accessibilityLabel("Suggestions")
    }
}

extension BaseFilterExpressionCompletion {
    /// The property whose values complete the text, when a value is being typed.
    var comparedPropertyName: String? {
        if case .value(let propertyName, _) = self { return propertyName }
        return nil
    }

    /// What a chosen suggestion writes: a name as the expression refers to it (`note["due date"]` for one with a space).
    func insertedText(for suggestion: String) -> String {
        switch self {
        case .propertyName: BaseFilterCondition.reference(to: .note(suggestion))
        case .value: suggestion
        }
    }
}
