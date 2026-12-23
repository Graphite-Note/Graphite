/**
 * File: SearchRowPlan.swift
 * -------------------------
 * Layer: Index
 * Description: Which lookups by word and by name answer a search, and the files they find together.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

/// A search made only of lookups the index answers by itself: words in the full-text index and
/// text in file names. Each lookup gives a set of rows, and the sets are joined in memory, so the
/// names are read once however many parts of the search look in them, and never the whole table.
///
/// It finds what `SearchSQLCompiler`'s condition for the same expression finds, and is exact where
/// that condition is.
indirect enum SearchRowPlan: Equatable {
    /// Rows the full-text tables find for a `MATCH` query.
    case words(String)
    /// Rows whose folded name contains this folded text.
    case names(String)
    case any([SearchRowPlan])
    case all([SearchRowPlan])
    case not(SearchRowPlan)

    /// Names are read once for all the texts looked for in them. Each text adds to that reading,
    /// so past this many a search goes through SQL, which stops at the first text a name lacks.
    static let maximumNameTexts = 4

    /// The lookups that answer `expression`, or nil when some part of it needs another kind (a tag,
    /// a path, a property, a regular expression, text without word breaks) or every file.
    static func plan(for expression: SearchExpression) -> (plan: SearchRowPlan, isExact: Bool)? {
        guard let plan = plan(for: expression, target: .note), plan.plan.nameTexts.count <= maximumNameTexts else { return nil }
        return plan
    }

    private static func plan(for expression: SearchExpression, target: SearchSQLCompiler.Target) -> (plan: SearchRowPlan, isExact: Bool)? {
        switch expression {
        case .all(let items):
            guard let parts = parts(for: items, target: target) else { return nil }
            return (.all(parts.plans), parts.areExact)
        case .any(let items):
            guard let parts = parts(for: items, target: target) else { return nil }
            return (.any(parts.plans), parts.areExact)
        case .not(let item):
            // The complement of more than the matching files would leave some of them out.
            guard let part = plan(for: item, target: target), part.isExact else { return nil }
            return (.not(part.plan), true)
        case .term(let term):
            return plan(for: term, target: target)
        case .scoped(let scope, let operand):
            guard let operandTarget = Self.target(of: scope, within: target) else { return nil }
            // Capitals, and which line a word is in, are for the matcher to decide.
            let isDecidedByTheMatcher = operandTarget == .contentPart || scope == .matchCase
            if isDecidedByTheMatcher, operand.containsNegation { return nil }
            guard let part = plan(for: operand, target: operandTarget) else { return nil }
            return (part.plan, part.isExact && !isDecidedByTheMatcher)
        case .property:
            return nil
        }
    }

    private static func parts(for items: [SearchExpression], target: SearchSQLCompiler.Target) -> (plans: [SearchRowPlan], areExact: Bool)? {
        var plans: [SearchRowPlan] = []
        var areExact = true
        for item in items {
            guard let part = plan(for: item, target: target) else { return nil }
            plans.append(part.plan)
            areExact = areExact && part.isExact
        }
        return plans.isEmpty ? nil : (plans, areExact)
    }

    /// What an operator's operand is looked for in, or nil for an operator that no lookup answers.
    private static func target(of scope: SearchScope, within target: SearchSQLCompiler.Target) -> SearchSQLCompiler.Target? {
        switch scope {
        case .file: .fileName
        case .content: .content
        case .ignoreCase, .matchCase: target
        case .line, .block, .section, .task, .taskTodo, .taskDone: .contentPart
        case .path, .folder, .tag: nil
        }
    }

    private static func plan(for term: SearchTerm, target: SearchSQLCompiler.Target) -> (plan: SearchRowPlan, isExact: Bool)? {
        guard term.kind != .regularExpression else { return nil }
        let nameText = VaultIndex.foldedKey(term.text)
        switch target {
        case .fileName:
            return (.names(nameText), true)
        case .note, .content, .contentPart:
            guard SearchTextTokens.literalFragments(of: term.text).isEmpty, let phrase = SearchSQLCompiler.fullTextPhrase(for: term) else { return nil }
            guard target == .note else { return (.words("body : " + phrase), true) }
            return (.any([.words(phrase), .names(nameText)]), !SearchMatcher.mayMatchNoteExtension(term))
        case .filePath, .folderNames, .tags:
            return nil
        }
    }

    /// The texts looked for in names, each once.
    var nameTexts: Set<String> {
        switch self {
        case .words: []
        case .names(let text): [text]
        case .any(let plans), .all(let plans): plans.reduce(into: []) { texts, plan in texts.formUnion(plan.nameTexts) }
        case .not(let plan): plan.nameTexts
        }
    }

    /// The rows the plan finds, given `names` read for its `nameTexts`.
    func rows(names: SearchedNames, in database: Database) throws -> SearchRowSet {
        switch self {
        case .words(let query):
            var rows = names.emptySet
            let identifiers = try Int64.fetchCursor(database, sql: ScriptsWrittenTogetherSearch.rowsOfWords, arguments: [query, query])
            while let identifier = try identifiers.next() { rows.insert(identifier) }
            return rows
        case .names(let text):
            return names.rows(holding: text)
        case .any(let plans):
            return try plans.reduce(into: names.emptySet) { rows, plan in rows.formUnion(try plan.rows(names: names, in: database)) }
        case .all(let plans):
            guard let firstPlan = plans.first else { return names.emptySet }
            return try plans.dropFirst().reduce(into: firstPlan.rows(names: names, in: database)) { rows, plan in
                rows.formIntersection(try plan.rows(names: names, in: database))
            }
        case .not(let plan):
            var rows = names.emptySet
            let identifiers = try Int64.fetchCursor(database, sql: "SELECT rowid FROM files")
            while let identifier = try identifiers.next() { rows.insert(identifier) }
            rows.subtract(try plan.rows(names: names, in: database))
            return rows
        }
    }
}
