/**
 * File: VaultSearch.swift
 * -----------------------
 * Layer: Index
 * Description: Places in the note that matched, in order. Empty when only the name matched.
 *
 * Authors: Bahey Shalash
 * Version: 0.13
 * Date: 22/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

public struct SearchResult: Identifiable, Sendable {
    public let path: VaultPath
    public let title: String
    /// Places in the note that matched, in order. Empty when only the name matched.
    public let matches: [SearchMatch]
    /// Lines that matched, including those beyond `matches`.
    public let matchCount: Int
    /// A file, or a folder that `folder:` found (`VaultIndex.folderResults`), listed above the files.
    public var kind = SearchResultKind.file
    public var id: VaultPath { path }
    /// The first match's text, or nothing.
    public var excerpt: String { matches.first?.excerpt ?? "" }
}

/// What a search result is.
public enum SearchResultKind: Sendable {
    case file, folder
}

/// Obsidian's search sort orders.
public enum SearchSortOrder: String, CaseIterable, Identifiable, Sendable {
    case fileNameAscending, fileNameDescending, modifiedNewestFirst, modifiedOldestFirst, createdNewestFirst, createdOldestFirst

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .fileNameAscending: "File name (A to Z)"
        case .fileNameDescending: "File name (Z to A)"
        case .modifiedNewestFirst: "Modified time (new to old)"
        case .modifiedOldestFirst: "Modified time (old to new)"
        case .createdNewestFirst: "Created time (new to old)"
        case .createdOldestFirst: "Created time (old to new)"
        }
    }

    var sqlOrdering: String {
        switch self {
        case .fileNameAscending: "files.sort_name, files.path"
        case .fileNameDescending: "files.sort_name DESC, files.path DESC"
        case .modifiedNewestFirst: "files.modified DESC, files.path"
        case .modifiedOldestFirst: "files.modified, files.path"
        case .createdNewestFirst: "coalesce(files.created, files.modified) DESC, files.path"
        case .createdOldestFirst: "coalesce(files.created, files.modified), files.path"
        }
    }

    /// Whether the results follow the names, which an index keeps in order.
    var isByName: Bool {
        switch self {
        case .fileNameAscending, .fileNameDescending: true
        case .modifiedNewestFirst, .modifiedOldestFirst, .createdNewestFirst, .createdOldestFirst: false
        }
    }

    /// The value `sqlOrdering` sorts by before the path.
    var sqlSortValue: String {
        switch self {
        case .fileNameAscending, .fileNameDescending: "files.sort_name"
        case .modifiedNewestFirst, .modifiedOldestFirst: "files.modified"
        case .createdNewestFirst, .createdOldestFirst: "coalesce(files.created, files.modified)"
        }
    }

    /// Files after a position in `sqlOrdering`, given its sort value twice, then its path.
    var sqlRowsAfterPosition: String {
        let comparedValue = sqlSortValue
        let (valueComparison, pathComparison) = switch self {
        case .fileNameAscending, .modifiedOldestFirst, .createdOldestFirst: (">", ">")
        case .fileNameDescending: ("<", "<")
        case .modifiedNewestFirst, .createdNewestFirst: ("<", ">")
        }
        return "(\(comparedValue) \(valueComparison) ? OR (\(comparedValue) = ? AND files.path \(pathComparison) ?))"
    }
}

/// Where the next page of a search starts: after the last file checked, found by its
/// place in the sort order rather than by a count of rows, so files added, removed or
/// re-sorted between pages do not make the next page skip or repeat a file.
public struct SearchContinuation: Equatable, Sendable {
    /// The last file checked, or nil when the first page showed only name matches.
    let lastChecked: SearchSortPosition?
}

/// A file's place in a search's sort order: its sort value, then its path.
struct SearchSortPosition: Equatable, Sendable {
    let sortValue: DatabaseValue
    let path: String
}

public struct SearchPage: Sendable {
    public let results: [SearchResult]
    /// Pass to `search` for the following results; nil after the last page. A page is
    /// empty only when it is the last one.
    public let continuation: SearchContinuation?
}

/// A search that cannot run as written.
public enum SearchError: LocalizedError, Equatable {
    case invalidRegularExpression(String)
    case regularExpressionTooSlow

    public var errorDescription: String? {
        switch self {
        case .invalidRegularExpression(let pattern): "/\(pattern)/ is not a valid regular expression."
        case .regularExpressionTooSlow: "A regular expression in this search takes too long to run. Try a simpler pattern."
        }
    }
}

extension VaultIndex {
    /// File-name matches shown before the other results of a plain search.
    static let maximumNameMatches = 20
    /// One database read stops after checking this many candidates one by one (for searches
    /// the index cannot answer by itself, such as `line:`) or after this long, so a slow
    /// search shows what it has and does not hold the database for long.
    static let maximumCheckedCandidatesPerPage = 5_000
    static let maximumCheckingDurationPerPage: Duration = .milliseconds(250)
    private static let checkedCandidateBatchSize = 200
    /// Matching lines shown under each result.
    public static let maximumMatchesPerResult = 5

    /// Files matching `query`, in Obsidian's search syntax, a page at a time.
    ///
    /// The page is read without holding the index actor, in bounded reads that leave the
    /// database to other work between them. Cancelling the calling task stops it with
    /// `CancellationError`: GRDB interrupts SQLite, a running regular expression gives up,
    /// and the candidates are no longer checked after the current note.
    public nonisolated func search(_ query: String, sortOrder: SearchSortOrder = .fileNameAscending, limit: Int = 50, after continuation: SearchContinuation? = nil) async throws -> SearchPage {
        let maximumResults = min(max(limit, 1), 200)
        let expression = SearchQueryParser.parse(query)
        if let expression { try Self.validateRegularExpressions(in: expression) }
        do {
            var page = try await readOnAReader { database in
                try Self.searchPage(for: expression, sortOrder: sortOrder, maximumResults: maximumResults, after: continuation, in: database)
            }
            // Callers read an empty page as "no matches", so a search with candidates left
            // keeps reading. Each read is bounded, so saves and other lookups get the
            // database between reads, and only cancellation stops a search with no results.
            while page.results.isEmpty, let nextContinuation = page.continuation {
                page = try await readOnAReader { database in
                    try Self.searchPage(for: expression, sortOrder: sortOrder, maximumResults: maximumResults, after: nextContinuation, in: database)
                }
            }
            return page
        } catch let error as DatabaseError where error.message == RegularExpressionFunction.timeLimitMessage {
            throw SearchError.regularExpressionTooSlow
        }
    }

    private static func searchPage(for expression: SearchExpression?, sortOrder: SearchSortOrder, maximumResults: Int,
                                   after continuation: SearchContinuation?, in database: Database) throws -> SearchPage {
        // As in Obsidian's quick search, files whose name contains every word lead. No more
        // lead than fit on the first page; the rest appear among the other results.
        let plan = expression.flatMap(SearchRowPlan.plan(for:))
        let names = try SearchedNames(holding: plan?.plan.nameTexts ?? [], in: database)
        let leadingFiles = try SearchedNames.leadingFiles(holdingEvery: leadingNameTexts(of: expression), names: names,
                                                          limit: min(maximumNameMatches, maximumResults), in: database)
        var results: [(rowIdentifier: Int64, path: String, title: String)] = []
        if continuation == nil { results = leadingFiles.map { file in (file.rowIdentifier, file.path, file.title) } }
        let candidates = try SearchCandidates(for: expression, plan: plan, names: names, sortOrder: sortOrder, listedFiles: leadingFiles, in: database)
        var matcher = expression.map(SearchMatcher.init(expression:))
        var lastChecked = continuation?.lastChecked
        var checkedCandidates = 0
        var hasMoreCandidates = true
        let clock = ContinuousClock()
        let startTime = clock.now
        collecting: while results.count < maximumResults {
            try Task.checkCancellation()
            let batchLimit = candidates.areExact ? maximumResults - results.count : checkedCandidateBatchSize
            let rows = try candidates.rows(after: lastChecked, limit: batchLimit, in: database)
            let filesToCheck = candidates.areExact || matcher == nil ? nil : try searchableFiles(forRows: rows, in: database)
            for row in rows {
                lastChecked = SearchSortPosition(sortValue: row["sortValue"], path: row["path"])
                checkedCandidates += 1
                let rowIdentifier: Int64 = row["rowid"]
                var isAccepted = true
                if let filesToCheck {
                    // Checking a long note can take a while, so a stale search stops between notes.
                    try Task.checkCancellation()
                    isAccepted = filesToCheck[rowIdentifier].map { file in matcher?.matches(file) == true } ?? false
                    if matcher?.hasExceededRegularExpressionTimeLimit == true { throw SearchError.regularExpressionTooSlow }
                }
                if isAccepted {
                    results.append((rowIdentifier, row["path"], row["title"]))
                    if results.count == maximumResults { break collecting }
                }
                // A batch of long notes can take seconds to check, so the time limit applies
                // between notes; the next read starts after the last one checked.
                if filesToCheck != nil, clock.now - startTime >= maximumCheckingDurationPerPage { break collecting }
            }
            if rows.count < batchLimit { hasMoreCandidates = false; break }
            if checkedCandidates >= maximumCheckedCandidatesPerPage || clock.now - startTime >= maximumCheckingDurationPerPage { break }
        }
        let matchesByRow = try expression.map { expression in try matches(of: expression, forRows: results.map(\.rowIdentifier), in: database) } ?? [:]
        let searchResults = try results.map { result in
            let matches = matchesByRow[result.rowIdentifier]
            return SearchResult(path: try VaultPath(result.path), title: result.title, matches: matches?.matches ?? [], matchCount: matches?.totalCount ?? 0)
        }
        return SearchPage(results: searchResults, continuation: hasMoreCandidates ? SearchContinuation(lastChecked: lastChecked) : nil)
    }

    /// The folded words a leading file's name must all hold: those of a search made of plain words and phrases.
    private static func leadingNameTexts(of expression: SearchExpression?) -> [String] {
        // A term that could be part of `.md` would list every note by its extension alone.
        guard let terms = expression?.plainTerms, !terms.contains(where: SearchMatcher.mayMatchNoteExtension) else { return [] }
        return terms.map { term in foldedKey(term.text) }
    }

    /// Reports a malformed `/…/` pattern instead of letting it quietly match nothing.
    private static func validateRegularExpressions(in expression: SearchExpression) throws {
        for pattern in regularExpressionPatterns(in: expression) {
            do { _ = try NSRegularExpression(pattern: pattern) } catch { throw SearchError.invalidRegularExpression(pattern) }
        }
    }

    private static func regularExpressionPatterns(in expression: SearchExpression) -> [String] {
        switch expression {
        case .all(let items), .any(let items): items.flatMap(regularExpressionPatterns(in:))
        case .not(let item), .scoped(_, let item): regularExpressionPatterns(in: item)
        case .term(let term): term.kind == .regularExpression ? [term.text] : []
        case .property(_, let value): value.map(regularExpressionPatterns(in:)) ?? []
        }
    }

    static func escapedForLike(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "%", with: "\\%").replacingOccurrences(of: "_", with: "\\_")
    }

    /// Matching lines of each note, found in its indexed text.
    private static func matches(of expression: SearchExpression, forRows rowIdentifiers: [Int64], in database: Database) throws -> [Int64: (matches: [SearchMatch], totalCount: Int)] {
        guard !rowIdentifiers.isEmpty else { return [:] }
        var matchesByRow: [Int64: (matches: [SearchMatch], totalCount: Int)] = [:]
        let rows = try Row.fetchAll(database, sql: "SELECT rowid, body FROM search WHERE rowid IN (\(rowIdentifiers.map { _ in "?" }.joined(separator: ", ")))",
                                    arguments: StatementArguments(rowIdentifiers))
        for row in rows {
            let body: String = row["body"] ?? ""
            guard !body.isEmpty else { continue }
            matchesByRow[row["rowid"]] = SearchExcerpts.matches(of: expression, in: body, limit: maximumMatchesPerResult)
        }
        return matchesByRow
    }

    /// Text, tags, and properties of candidate files, for checking them against a search.
    private static func searchableFiles(forRows rows: [Row], in database: Database) throws -> [Int64: SearchableFile] {
        guard !rows.isEmpty else { return [:] }
        let rowIdentifiers: [Int64] = rows.map { row in row["rowid"] }
        let paths: [String] = rows.map { row in row["path"] }
        let rowPlaceholders = rowIdentifiers.map { _ in "?" }.joined(separator: ", ")
        let pathPlaceholders = paths.map { _ in "?" }.joined(separator: ", ")
        var bodies: [Int64: String] = [:]
        for row in try Row.fetchAll(database, sql: "SELECT rowid, body FROM search WHERE rowid IN (\(rowPlaceholders))", arguments: StatementArguments(rowIdentifiers)) {
            bodies[row["rowid"]] = row["body"]
        }
        var tagsByPath: [String: [String]] = [:]
        for row in try Row.fetchAll(database, sql: "SELECT path, tag FROM tags WHERE path IN (\(pathPlaceholders))", arguments: StatementArguments(paths)) {
            tagsByPath[row["path"], default: []].append(row["tag"])
        }
        var propertiesByPath: [String: [BaseFrontmatterEntry]] = [:]
        let decoder = JSONDecoder()
        for row in try Row.fetchAll(database, sql: "SELECT path, key, node FROM properties WHERE path IN (\(pathPlaceholders)) ORDER BY path, position", arguments: StatementArguments(paths)) {
            let encodedNode: String = row["node"]
            guard let node = try? decoder.decode(BaseFrontmatterNode.self, from: Data(encodedNode.utf8)) else { continue }
            propertiesByPath[row["path"], default: []].append(BaseFrontmatterEntry(key: row["key"], node: node))
        }
        var files: [Int64: SearchableFile] = [:]
        for row in rows {
            let rowIdentifier: Int64 = row["rowid"]
            let pathText: String = row["path"]
            let path = try VaultPath(pathText)
            // A note that was not read (a cloud placeholder or an oversized note) has no
            // known text, like an attachment: its empty indexed body is not its content.
            let isContentIndexed = row["contentIndexed"] as Int == IndexedContentState.indexed.rawValue
            // A PDF's text is that of its text boxes and notes; a canvas is read for its links only.
            let content = isContentIndexed && DocumentKind(path: path) != .canvas ? bodies[rowIdentifier] ?? "" : nil
            files[rowIdentifier] = SearchableFile(path: path, content: content, tags: tagsByPath[pathText] ?? [], properties: propertiesByPath[pathText] ?? [])
        }
        return files
    }
}

/// A SQL condition on the `files` table for part of a search.
struct SearchSQLCondition {
    var sql: String
    var arguments: [(any DatabaseValueConvertible)?]
    /// True when the condition selects exactly the matching files. Otherwise it selects
    /// more, never fewer, and each candidate is checked by `SearchMatcher`.
    var isExact: Bool

    static var everything: SearchSQLCondition { SearchSQLCondition(sql: "1", arguments: [], isExact: false) }
}

/// Turns a search into SQL over the index. The full-text index and `SearchMatcher`
/// read words the same way, so conditions marked exact agree with the matcher. Terms the
/// word index cannot find are looked for as text (`SearchTextTokens.literalFragments`).
enum SearchSQLCompiler {
    enum Target {
        case note, fileName, filePath, folderNames, content, tags
        /// One line, block, section or task of the content (`line:` and the others).
        case contentPart
    }

    static let regularExpressionFunctionName = "graphite_regexp"

    static func condition(for expression: SearchExpression, target: Target = .note) -> SearchSQLCondition {
        switch expression {
        case .all(let items):
            return combined(items.map { item in condition(for: item, target: target) }, with: "AND")
        case .any(let items):
            return combined(items.map { item in condition(for: item, target: target) }, with: "OR")
        case .not(let item):
            let inner = condition(for: item, target: target)
            // The complement of a superset is not a superset: every file is a candidate.
            return inner.isExact ? SearchSQLCondition(sql: "NOT (\(inner.sql))", arguments: inner.arguments, isExact: true) : .everything
        case .term(let term):
            return termCondition(term, target: target)
        case .scoped(let scope, let operand):
            switch scope {
            case .file: return condition(for: operand, target: .fileName)
            case .path: return condition(for: operand, target: .filePath)
            case .folder: return condition(for: operand, target: .folderNames)
            case .content: return condition(for: operand, target: .content)
            case .tag: return condition(for: operand, target: .tags)
            case .ignoreCase: return condition(for: operand, target: target)
            case .matchCase:
                var inner = operand.containsNegation ? .everything : condition(for: operand, target: target)
                inner.isExact = false
                return inner
            case .line, .block, .section, .task, .taskTodo, .taskDone:
                // Whatever words match in one line or task match in the whole content.
                var inner = operand.containsNegation ? .everything : condition(for: operand, target: .contentPart)
                inner.isExact = false
                return inner
            }
        case .property(let name, let value):
            guard name.unicodeScalars.allSatisfy(\.isASCII) else { return .everything }
            return SearchSQLCondition(sql: "files.path IN (SELECT path FROM properties WHERE key = ? COLLATE NOCASE)", arguments: [name], isExact: value == nil)
        }
    }

    private static func combined(_ conditions: [SearchSQLCondition], with joiner: String) -> SearchSQLCondition {
        SearchSQLCondition(sql: conditions.map { condition in "(\(condition.sql))" }.joined(separator: " \(joiner) "),
                           arguments: conditions.flatMap(\.arguments), isExact: conditions.allSatisfy(\.isExact))
    }

    /// What FTS5 looks for to find a word or phrase, or nil for a term without words.
    static func fullTextPhrase(for term: SearchTerm) -> String? {
        let words = SearchTextTokens(term.text).tokens.map { token in (term.text as NSString).substring(with: token.range) }
        guard !words.isEmpty else { return nil }
        // The words go to FTS5 as written: its `unicode61` tokenizer folds them exactly as
        // it folded the notes, which Foundation's folding does not (it turns "ß" into "ss").
        return "\"" + words.joined(separator: " ") + "\"" + (term.kind == .word ? "*" : "")
    }

    private static func termCondition(_ term: SearchTerm, target: Target) -> SearchSQLCondition {
        if term.kind == .regularExpression {
            let pattern = RegularExpressionFunction.argument(pattern: term.text, isCaseSensitive: false)
            let function = regularExpressionFunctionName
            // Attachments and unread notes are indexed with an empty body, which is not their
            // text, and a canvas has no searchable text (`PreparedFile.searchableText`): a pattern
            // that matches empty text must not find them, as the matcher gives them no content.
            let contentCondition = "files.contentIndexed = 1 AND files.basename NOT LIKE '%.canvas' "
                + "AND files.rowid IN (SELECT rowid FROM search WHERE \(function)(?, body))"
            switch target {
            case .contentPart:
                // `^` and `$` stand at the ends of the part there, and a task's text starts within its
                // line, so a pattern cannot narrow the notes: the matcher tries it on each part.
                // Reading them so takes 1.4 times what the pattern over each whole note takes.
                return SearchSQLCondition(sql: "files.contentIndexed = 1 AND files.basename NOT LIKE '%.canvas'", arguments: [], isExact: false)
            case .note:
                return SearchSQLCondition(sql: "\(function)(?, files.basename) OR \(function)(?, files.path) OR (\(contentCondition))",
                                          arguments: [pattern, pattern, pattern], isExact: true)
            case .content:
                return SearchSQLCondition(sql: contentCondition, arguments: [pattern], isExact: true)
            case .fileName:
                return SearchSQLCondition(sql: "\(function)(?, files.basename)", arguments: [pattern], isExact: true)
            case .filePath:
                return SearchSQLCondition(sql: "\(function)(?, files.path)", arguments: [pattern], isExact: true)
            case .folderNames:
                return FolderNameFunction.condition(for: term)
            case .tags:
                return SearchSQLCondition(sql: "files.path IN (SELECT path FROM tags WHERE \(function)(?, tag))", arguments: [pattern], isExact: true)
            }
        }
        let isASCII = term.text.unicodeScalars.allSatisfy(\.isASCII)
        switch target {
        case .note, .content, .contentPart:
            // Whitespace alone asks for nothing (see `SearchMatcher`).
            guard !term.text.allSatisfy(\.isWhitespace) else { return SearchSQLCondition(sql: "1", arguments: [], isExact: true) }
            let namePattern = "%" + VaultIndex.escapedForLike(VaultIndex.foldedKey(term.text)) + "%"
            let nameCondition = "files.folded_name LIKE ? ESCAPE '\\'"
            // Names and the path column hold `.md`, which plain search does not look in, so
            // the matcher decides terms that could reach into it.
            let isExactForNote = !SearchMatcher.mayMatchNoteExtension(term)
            let fragments = SearchTextTokens.literalFragments(of: term.text)
            if !fragments.isEmpty {
                // `unicode61` reads a run of Chinese or Thai as one word, so a word inside it
                // is not the start of any indexed word, and symbols make no words at all.
                // Every note the matcher accepts contains each fragment as written, so these
                // conditions select more notes, never fewer, and the matcher decides.
                let fragmentArguments = fragments.map { fragment in fragment as (any DatabaseValueConvertible)? }
                let bodyCondition = fragments.map { _ in "instr(body, ?) > 0" }.joined(separator: " AND ")
                let contentCondition = "files.rowid IN (SELECT rowid FROM search WHERE \(bodyCondition))"
                if target != .note { return SearchSQLCondition(sql: contentCondition, arguments: fragmentArguments, isExact: false) }
                let pathCondition = fragments.map { _ in "instr(files.path, ?) > 0" }.joined(separator: " AND ")
                return SearchSQLCondition(sql: "\(contentCondition) OR \(nameCondition) OR (\(pathCondition))",
                                          arguments: fragmentArguments + [namePattern] + fragmentArguments, isExact: false)
            }
            // A term of variation selectors alone has nothing to look for either.
            guard let phrase = fullTextPhrase(for: term) else { return SearchSQLCondition(sql: "1", arguments: [], isExact: true) }
            let wordCondition = ScriptsWrittenTogetherSearch.condition(phrase: phrase, onlyInBody: target != .note)
            if target != .note { return wordCondition }
            return SearchSQLCondition(sql: "\(wordCondition.sql) OR \(nameCondition)", arguments: wordCondition.arguments + [namePattern],
                                      isExact: isExactForNote)
        case .fileName, .filePath:
            // The folded columns ignore case for every letter, as the matcher does; LIKE on
            // the names as written would ignore it for ASCII letters only.
            let column = target == .fileName ? "files.folded_name" : "files.folded_path"
            return SearchSQLCondition(sql: "\(column) LIKE ? ESCAPE '\\'", arguments: ["%" + VaultIndex.escapedForLike(VaultIndex.foldedKey(term.text)) + "%"], isExact: true)
        case .folderNames:
            return FolderNameFunction.condition(for: term)
        case .tags:
            let tag = term.text.hasPrefix("#") ? String(term.text.dropFirst()) : term.text
            guard isASCII else { return .everything }
            return SearchSQLCondition(sql: "files.path IN (SELECT path FROM tags WHERE tag = ? COLLATE NOCASE OR tag LIKE ? ESCAPE '\\')",
                                      arguments: [tag, VaultIndex.escapedForLike(tag) + "/%"], isExact: true)
        }
    }
}

/// `graphite_regexp(pattern, text)` for SQLite: whether an ICU regular expression, as
/// Obsidian's `/…/` search, finds a match in the text.
enum RegularExpressionFunction {
    /// A pattern with nested repetition, such as `(a+)+$`, can take minutes on one line.
    /// SQLite cannot interrupt a function while it runs, so the function stops itself.
    static let maximumMatchDuration = TimeLimitedRegularExpression.maximumMatchDuration
    static let timeLimitMessage = "graphite_regexp: the regular expression took too long"
    static let invalidPatternMessage = "graphite_regexp: invalid regular expression"

    /// Case sensitivity travels with the pattern, so one function serves both.
    static func argument(pattern: String, isCaseSensitive: Bool) -> String {
        (isCaseSensitive ? "c:" : "i:") + pattern
    }

    static let function = DatabaseFunction(SearchSQLCompiler.regularExpressionFunctionName, argumentCount: 2, pure: true) { values in
        guard let argument = String.fromDatabaseValue(values[0]), let text = String.fromDatabaseValue(values[1]) else { return false }
        guard let regularExpression = cache.regularExpression(for: argument) else {
            throw DatabaseError(resultCode: .SQLITE_ERROR, message: invalidPatternMessage)
        }
        return try containsMatch(regularExpression, in: text)
    }

    /// Whether `text` has a match, giving up after `maximumMatchDuration` with an error, or
    /// early when the searching task is cancelled (GRDB then fails the statement).
    static func containsMatch(_ regularExpression: NSRegularExpression, in text: String) throws -> Bool {
        do {
            return try TimeLimitedRegularExpression.firstMatch(of: regularExpression, in: text, maximumDuration: maximumMatchDuration) != nil
        } catch TimeLimitedRegularExpression.Interruption.timeLimitExceeded {
            throw DatabaseError(resultCode: .SQLITE_ERROR, message: timeLimitMessage)
        } catch {
            return false
        }
    }

    static let cache = RegularExpressionCache()
}

/// Compiled patterns shared by every database connection.
/// `NSCache` is thread-safe and `NSRegularExpression` is immutable, so the cache can be
/// used from SQLite's threads without further locking.
final class RegularExpressionCache: @unchecked Sendable {
    private let compiled = NSCache<NSString, NSRegularExpression>()

    init() { compiled.countLimit = 64 }

    /// Nil for a malformed pattern; `VaultIndex.search` reports those before any SQL runs.
    func regularExpression(for argument: String) -> NSRegularExpression? {
        if let cached = compiled.object(forKey: argument as NSString) { return cached }
        let isCaseSensitive = argument.hasPrefix("c:")
        let options = SearchRegularExpressions.options(isCaseSensitive: isCaseSensitive)
        // The person's own pattern: a malformed one matches nothing.
        guard let regularExpression = try? NSRegularExpression(pattern: String(argument.dropFirst(2)), options: options) else { return nil } // Told of before.
        compiled.setObject(regularExpression, forKey: argument as NSString)
        return regularExpression
    }
}

/// A file the quick switcher offers, ranked by `FuzzyMatcher`.
public struct QuickSwitcherMatch: Identifiable, Sendable {
    public let path: VaultPath
    /// The alias that matched, when the file was found through one.
    public let alias: String?
    public let score: Double
    /// Where the match ranks before its score counts: 0 for the query in a row in a note, 1 in a
    /// row in another file, 2 in pieces in a note, 3 in pieces in another file. Several words may
    /// also be found only with the names of the folders the note or other file is in: 4 and 5 when
    /// each word begins one there, 8 and 9 otherwise, on both sides of names that hold the words'
    /// letters only scattered inside other words, 6 and 7.
    public var tier = 0
    /// Matched characters in the text that matched: the alias, the path (for a query with
    /// `/`), or otherwise the name without `.md`, which holds only some of the words when the folders hold the others.
    public let matchedRanges: [Range<Int>]
    public var id: String { path.rawValue + "|" + (alias ?? "") }
}

extension VaultIndex {
    /// Candidates read from the index per query before ranking.
    static let maximumQuickSwitcherCandidates = 3_000
    /// Candidates ranked between checks for cancellation.
    private static let cancellationCheckInterval = 256

    /// The SQL condition (starting with " AND ") keeping files with one of `fileExtensions`, and its arguments; none when
    /// there is no limit on extensions.
    private static func fileExtensionCondition(for fileExtensions: Set<String>?) -> (sql: String, arguments: [String]) {
        guard let fileExtensions else { return ("", []) }
        let sortedExtensions = fileExtensions.sorted()
        let conditions = sortedExtensions.map { _ in "folded_path LIKE ? ESCAPE '\\'" }.joined(separator: " OR ")
        return (" AND (" + conditions + ")", sortedExtensions.map { fileExtension in "%." + escapedForLike(foldedKey(fileExtension)) })
    }

    /// Files whose name, path, or alias contains the query's characters in order, best first.
    /// - Parameter onlyFileExtensions: Lowercase extensions (without the dot) the files must have, applied before the
    ///   candidates are ranked, so a kind of file that other files outrank is not cut off by `limit`. Aliases belong to
    ///   notes only, so none is looked at when this is given.
    public nonisolated func quickSwitcherMatches(for query: String, limit: Int = 60,
                                                 onlyFileExtensions: Set<String>? = nil) async throws -> [QuickSwitcherMatch] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespaces)
        guard !trimmedQuery.isEmpty, limit > 0, onlyFileExtensions?.isEmpty != true else { return [] }
        let matchesPath = trimmedQuery.contains("/")
        let candidatePattern = FuzzyCandidatePattern(query: trimmedQuery)
        let preparedQuery = FuzzyMatcher.PreparedQuery(trimmedQuery)
        return try await readOnAReader { database in
            let rows = matchesPath
                ? try Self.quickSwitcherPathRows(where: candidatePattern, order: Self.quickSwitcherClosenessOrder(of: trimmedQuery, on: "folded_path"),
                                                 onlyFileExtensions: onlyFileExtensions, in: database)
                : try QuickSwitcherNames(query: trimmedQuery, candidatePattern: candidatePattern, fileExtensions: onlyFileExtensions)
                    .rows(limit: Self.maximumQuickSwitcherCandidates, in: database)
            // Stored paths and names are already normalized, so candidates are ranked by
            // their text, and only those shown become `VaultPath`s.
            var candidates: [SwitcherCandidate] = []
            // The words of a query with a `/` are not told apart: folders and spaces both part them.
            let wordCount = matchesPath ? 1 : trimmedQuery.split(whereSeparator: \.isWhitespace).count
            for (rowPosition, row) in rows.enumerated() {
                // Ranking thousands of candidates takes a while, so a query replaced by the next keystroke stops early.
                if rowPosition.isMultiple(of: Self.cancellationCheckInterval) { try Task.checkCancellation() }
                let pathText: String = row["path"]
                let text = matchesPath ? Self.switcherPathText(pathText) : Self.switcherName(fileName: row["basename"])
                guard let match = FuzzyMatcher.match(preparedQuery, in: text) else { continue }
                candidates.append(SwitcherCandidate(pathText: pathText, name: text, wordCount: wordCount, match: match))
            }
            if !matchesPath, onlyFileExtensions == nil {
                candidates += try Self.candidatesByAlias(for: preparedQuery, wordCount: wordCount, candidatePattern: candidatePattern, in: database)
            }
            if wordCount > 1, candidates.count(where: { candidate in candidate.tier < SwitcherCandidate.firstTierOfScatteredLetters }) < limit {
                candidates += try Self.candidatesNamedWithTheirFolders(for: trimmedQuery, wordCount: wordCount, onlyFileExtensions: onlyFileExtensions,
                                                                       besides: candidates, in: database)
            }
            // A name that holds the letters scattered may be found with its folders as well: the better of the two is shown.
            var shownPaths: Set<String> = []
            return try candidates.sorted(by: SwitcherCandidate.isRankedBefore)
                .filter { candidate in candidate.alias != nil || shownPaths.insert(candidate.pathText).inserted }
                .prefix(limit).map { candidate in try candidate.quickSwitcherMatch }
        }
    }

    private static func candidatesByAlias(for query: FuzzyMatcher.PreparedQuery, wordCount: Int, candidatePattern: FuzzyCandidatePattern,
                                          in database: Database) throws -> [SwitcherCandidate] {
        let rows = try Row.fetchAll(database, sql: "SELECT path, alias FROM aliases WHERE \(candidatePattern.sql(on: "alias")) LIMIT ?",
                                    arguments: StatementArguments(candidatePattern.arguments.map { argument in argument as any DatabaseValueConvertible }
                                        + [maximumQuickSwitcherCandidates]))
        var candidates: [SwitcherCandidate] = []
        for (rowPosition, row) in rows.enumerated() {
            if rowPosition.isMultiple(of: cancellationCheckInterval) { try Task.checkCancellation() }
            let alias: String = row["alias"]
            guard let match = FuzzyMatcher.match(query, in: alias) else { continue }
            // An alias ranks just below the same match on a name.
            candidates.append(SwitcherCandidate(pathText: row["path"], name: alias, isAlias: true, wordCount: wordCount, match: match, scorePenalty: 0.5))
        }
        return candidates
    }

    /// The files whose path holds the query's words in order, each word in one piece, as Obsidian finds "physics lecture 1"
    /// in `Physics/Lecture 1`. Asked only for several words that few names hold, so a name's first letters cost nothing more.
    private static func candidatesNamedWithTheirFolders(for query: String, wordCount: Int, onlyFileExtensions: Set<String>?,
                                                        besides candidates: [SwitcherCandidate], in database: Database) throws -> [SwitcherCandidate] {
        let preparedQuery = FuzzyMatcher.PreparedQuery(query)
        let foundPaths = Set(candidates.filter { candidate in candidate.tier < SwitcherCandidate.firstTierOfScatteredLetters }.map(\.pathText))
        let rows = try quickSwitcherPathRows(where: FuzzyCandidatePattern(wordsOf: query), order: nil, onlyFileExtensions: onlyFileExtensions, in: database)
        var foundCandidates: [SwitcherCandidate] = []
        for (rowPosition, row) in rows.enumerated() {
            if rowPosition.isMultiple(of: cancellationCheckInterval) { try Task.checkCancellation() }
            let pathText: String = row["path"]
            guard !foundPaths.contains(pathText), let match = FuzzyMatcher.match(preparedQuery, in: switcherPathText(pathText)),
                  match.matchedRanges.count <= wordCount else { continue }
            foundCandidates.append(SwitcherCandidate(pathText: pathText, pathMatch: match))
        }
        return foundCandidates
    }

    /// The files whose path fits `pattern`, with the columns `path` and `basename`: those first by `order`, then the shorter
    /// paths. As with names, how well the path matches and how little else it holds decide which of too many are kept.
    private static func quickSwitcherPathRows(where pattern: FuzzyCandidatePattern, order: (sql: String, arguments: [String])?,
                                              onlyFileExtensions: Set<String>?, in database: Database) throws -> [Row] {
        let extensionCondition = fileExtensionCondition(for: onlyFileExtensions)
        // `files_folded_path` has nothing but the paths, and only the files kept are looked up in the table.
        return try Row.fetchAll(database, sql: """
            SELECT files.path, files.basename FROM (
                SELECT rowid AS rowIdentifier FROM files WHERE \(pattern.sql(on: "folded_path"))\(extensionCondition.sql)
                ORDER BY \(order.map { order in order.sql + ", " } ?? "")length(folded_path), folded_path LIMIT ?
            ) CROSS JOIN files ON files.rowid = rowIdentifier
            """, arguments: StatementArguments(pattern.arguments + extensionCondition.arguments + (order?.arguments ?? [])) + [maximumQuickSwitcherCandidates])
    }

    /// A file found for the quick switcher, before it is ranked.
    private struct SwitcherCandidate {
        let pathText: String
        let alias: String?
        let score: Double
        let matchedRanges: [Range<Int>]
        let tier: Int

        static let firstTierOfScatteredLetters = 6

        /// - Parameter name: The name or alias that matched. Several words typed that it holds only as letters inside other
        ///   words, as Knitting tweed keepsakes holds `kit week`, rank it after the files that have those words in their path.
        init(pathText: String, name: String, isAlias: Bool = false, wordCount: Int, match: FuzzyMatcher.Match, scorePenalty: Double = 0) {
            self.pathText = pathText
            alias = isAlias ? name : nil
            score = match.score - scorePenalty
            matchedRanges = match.matchedRanges
            let isScattered = wordCount > 1 && match.matchedRanges.count > wordCount && !VaultIndex.beginWords(match.matchedRanges, in: name)
            tier = isScattered ? Self.firstTierOfScatteredLetters + VaultIndex.switcherTier(pathText: pathText, matchedRangeCount: 1)
                : VaultIndex.switcherTier(pathText: pathText, matchedRangeCount: match.matchedRanges.count)
        }

        /// A file whose name holds the query only together with its folders, with the letters matched in its name marked.
        init(pathText: String, pathMatch: FuzzyMatcher.Match) {
            self.pathText = pathText
            alias = nil
            score = pathMatch.score
            let nameStart = pathText.utf16.lastIndex(of: 0x2F).map { slash in pathText.utf16.distance(from: pathText.startIndex, to: slash) + 1 } ?? 0
            matchedRanges = pathMatch.matchedRanges.filter { range in range.upperBound > nameStart }
                .map { range in max(range.lowerBound - nameStart, 0)..<(range.upperBound - nameStart) }
            tier = (VaultIndex.beginWords(pathMatch.matchedRanges, in: pathText) ? 4 : 8) + VaultIndex.switcherTier(pathText: pathText, matchedRangeCount: 1)
        }

        static func isRankedBefore(_ leftCandidate: SwitcherCandidate, _ rightCandidate: SwitcherCandidate) -> Bool {
            if leftCandidate.tier != rightCandidate.tier { return leftCandidate.tier < rightCandidate.tier }
            if leftCandidate.score != rightCandidate.score { return leftCandidate.score > rightCandidate.score }
            return leftCandidate.pathText < rightCandidate.pathText
        }

        var quickSwitcherMatch: QuickSwitcherMatch {
            get throws {
                QuickSwitcherMatch(path: try VaultPath(pathText), alias: alias, score: score, tier: tier, matchedRanges: matchedRanges)
            }
        }
    }

    /// Where a match ranks before its score counts: the query written in a row in a note, then in a
    /// row in another file (an image, a PDF), then scattered over a note's name, last scattered over
    /// another file's. A picture whose name only holds the query's letters apart does not lead the notes.
    private static func switcherTier(pathText: String, matchedRangeCount: Int) -> Int {
        let kind = isPlainlyMarkdown(pathText) ? .markdown : DocumentKind(fileExtension: (pathText as NSString).pathExtension)
        let isNote = kind == .markdown || kind == .canvas || kind == .base
        return (matchedRangeCount > 1 ? 2 : 0) + (isNote ? 0 : 1)
    }

    /// Whether each of `ranges` (UTF-16) begins a word of `text`: after a space or a sign, at a capital after a small letter,
    /// where digits begin, or anywhere in a script written without spaces.
    private static func beginWords(_ ranges: [Range<Int>], in text: String) -> Bool {
        let source = text as NSString
        return ranges.allSatisfy { range in
            guard range.lowerBound > 0, range.lowerBound < source.length,
                  let previous = Unicode.Scalar(source.character(at: range.lowerBound - 1)),
                  let first = Unicode.Scalar(source.character(at: range.lowerBound)) else { return true }
            let letters = CharacterSet.letters, digits = CharacterSet.decimalDigits
            if SearchTextTokens.isMatchedInsideWords(previous) || SearchTextTokens.isMatchedInsideWords(first) { return true }
            if digits.contains(first) { return !digits.contains(previous) }
            return !letters.contains(previous) || (CharacterSet.uppercaseLetters.contains(first) && CharacterSet.lowercaseLetters.contains(previous))
        }
    }

    /// An SQL order putting the name equal to the query first, with or without `.md`, then those
    /// starting with it, then those holding it, then the rest. LIKE folds ASCII letters; a name
    /// with other letters written differently falls to its length among the rest.
    private static func quickSwitcherClosenessOrder(of query: String, on column: String) -> (sql: String, arguments: [String]) {
        let escapedQuery = escapedForLike(foldedKey(query))
        let sql = "CASE WHEN \(column) LIKE ? ESCAPE '\\' OR \(column) LIKE ? ESCAPE '\\' THEN 0 "
            + "WHEN \(column) LIKE ? ESCAPE '\\' THEN 1 WHEN \(column) LIKE ? ESCAPE '\\' THEN 2 ELSE 3 END"
        return (sql, [escapedQuery, escapedQuery + ".%", escapedQuery + "%", "%" + escapedQuery + "%"])
    }

    /// A note's name without `.md`, or another file's full name, as the switcher shows it.
    public static func switcherName(_ path: VaultPath) -> String {
        switcherName(fileName: path.name)
    }

    static func switcherName(fileName: String) -> String {
        withoutMarkdownExtension(fileName)
    }

    public static func switcherPathText(_ pathText: String) -> String {
        withoutMarkdownExtension(pathText)
    }

    private static func withoutMarkdownExtension(_ text: String) -> String {
        if isPlainlyMarkdown(text) { return String(text.utf8.dropLast(3)) ?? text }
        return DocumentKind(fileExtension: (text as NSString).pathExtension) == .markdown ? (text as NSString).deletingPathExtension : text
    }

    /// Whether the text ends in `.md` after a name, as nearly every note's does. Its bytes tell without asking Foundation
    /// for the extension, which takes longer than ranking the name.
    private static func isPlainlyMarkdown(_ text: String) -> Bool {
        let ending = text.utf8.suffix(4)
        return ending.count == 4 && ending.first != UInt8(ascii: "/") && ending.dropFirst().elementsEqual(".md".utf8)
    }
}

/// A SQL condition keeping every name `FuzzyMatcher` can accept for a query: the query's
/// folded characters in order. LIKE ignores case for ASCII letters only, so on its own
/// `élan` would miss `Élan vital`, and so would `elan`, although `FuzzyMatcher` accepts
/// both. LIKE decides names written in ASCII exactly, and quickly; names with other
/// characters are checked with a slower GLOB pattern that writes each query character as
/// the set of characters whose folded form contains it.
struct FuzzyCandidatePattern {
    let arguments: [String]

    init(query: String) {
        let queryCharacters = Self.folded(query).filter { character in !character.isWhitespace }
        self.init(piecesInOrder: queryCharacters.map { character in String(character) }, of: query)
    }

    /// Keeps the text that holds each word of `query` in one piece, and any text outside ASCII that holds its letters.
    init(wordsOf query: String) {
        self.init(piecesInOrder: Self.folded(query).split(whereSeparator: \.isWhitespace).map(String.init), of: query)
    }

    private init(piecesInOrder pieces: [String], of query: String) {
        arguments = ["%" + pieces.map(VaultIndex.escapedForLike).joined(separator: "%") + "%", Self.glob(for: query)]
    }

    /// The condition on `column`, taking `arguments` in order. Text has a character outside
    /// ASCII when it has more bytes (a BLOB's length) than characters (a TEXT's length).
    func sql(on column: String) -> String {
        "(\(column) LIKE ? ESCAPE '\\' OR (length(CAST(\(column) AS BLOB)) > length(\(column)) AND \(column) GLOB ?))"
    }

    static func glob(for query: String) -> String {
        let queryCharacters = Array(folded(query).filter { character in !character.isWhitespace })
        var characterClasses: [String] = []
        for (queryIndex, queryCharacter) in queryCharacters.enumerated() {
            // `FuzzyMatcher` lets one name character stand for several query characters (`ﬁ`
            // for `fi`, `ß` for `ss`), but a GLOB set matches one. A query character that may
            // come from the same name character as the one before it is left out, which only
            // widens the pattern.
            if queryIndex > 0, Self.mayComeFromOneCharacter(queryCharacters[queryIndex - 1], then: queryCharacter) { continue }
            characterClasses.append(characterClass(for: queryCharacter))
        }
        return "*" + characterClasses.joined(separator: "*") + "*"
    }

    /// `FuzzyMatcher`'s folding. The two must stay the same, or the pattern drops names
    /// the matcher would accept.
    static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
    }

    /// Characters whose folded form contains a given character, other than itself: `É`, `è`
    /// and `E` for `e`, `ß` and `ſ` for `s`, `ﬁ` for both `f` and `i`. `FuzzyMatcher`
    /// compares a name's characters by every character of their folded form. Scripts with
    /// case or accents lie in these ranges; for any other character, its case forms are
    /// added directly.
    private static let foldingVariants: [Character: [Unicode.Scalar]] = foldingTables.variants

    /// Pairs of characters that appear in this order in the folded form of one character,
    /// such as `f` then `i` for `ﬁ`, each pair written as a two-character string.
    private static let orderedPairsInOneFoldedCharacter: Set<String> = foldingTables.orderedPairs

    private static let foldingTables: (variants: [Character: [Unicode.Scalar]], orderedPairs: Set<String>) = {
        var variants: [Character: [Unicode.Scalar]] = [:]
        var orderedPairs: Set<String> = []
        let foldableRanges: [ClosedRange<UInt32>] = [0x0041...0x33FF, 0xA640...0xABFF, 0xFB00...0xFFEF, 0x10400...0x104FF]
        for range in foldableRanges {
            for value in range {
                guard let scalar = Unicode.Scalar(value) else { continue }
                let character = Character(scalar)
                let foldedCharacters = Array(folded(String(character)))
                guard !foldedCharacters.isEmpty, foldedCharacters != [character] else { continue }
                var seenCharacters: Set<Character> = []
                for foldedCharacter in foldedCharacters where foldedCharacter != character && seenCharacters.insert(foldedCharacter).inserted {
                    variants[foldedCharacter, default: []].append(scalar)
                }
                for firstIndex in foldedCharacters.indices {
                    for secondIndex in foldedCharacters.indices where secondIndex > firstIndex {
                        orderedPairs.insert(String([foldedCharacters[firstIndex], foldedCharacters[secondIndex]]))
                    }
                }
            }
        }
        return (variants, orderedPairs)
    }()

    /// Whether `firstCharacter` then `secondCharacter` may both come from one name character's folded form.
    private static func mayComeFromOneCharacter(_ firstCharacter: Character, then secondCharacter: Character) -> Bool {
        orderedPairsInOneFoldedCharacter.contains(String([firstCharacter, secondCharacter]))
    }

    /// One pattern position matching any character whose folded form contains `queryCharacter`. A GLOB
    /// set matches one Unicode scalar; the rest of a longer character falls to the `*` after it.
    private static func characterClass(for queryCharacter: Character) -> String {
        var members: Set<Unicode.Scalar> = []
        members.formUnion(queryCharacter.unicodeScalars.prefix(1))
        members.formUnion(foldingVariants[queryCharacter] ?? [])
        members.formUnion(String(queryCharacter).uppercased().unicodeScalars.prefix(1))
        guard members.count > 1 else {
            let text = members.first.map(String.init) ?? ""
            // `*`, `?` and `[` are GLOB syntax; inside a set they stand for themselves.
            return ["*", "?", "["].contains(text) ? "[" + text + "]" : text
        }
        // SQLite reads a whole set for every character it compares, so runs of consecutive
        // characters, common among accented letters, are written as ranges.
        let syntaxCharacters: [Unicode.Scalar] = ["]", "-", "^"]
        var set = members.contains("]") ? "]" : ""
        var runs: [ClosedRange<UInt32>] = []
        for value in members.filter({ scalar in !syntaxCharacters.contains(scalar) }).map(\.value).sorted() {
            if let lastRun = runs.last, lastRun.upperBound + 1 == value { runs[runs.count - 1] = lastRun.lowerBound...value } else { runs.append(value...value) }
        }
        for run in runs {
            guard let lowerBound = Unicode.Scalar(run.lowerBound), let upperBound = Unicode.Scalar(run.upperBound) else { continue }
            set += run.count > 2 ? "\(lowerBound)-\(upperBound)" : String(String.UnicodeScalarView(run.compactMap(Unicode.Scalar.init)))
        }
        // In a set, `]` is literal only first, `-` only last, and `^` anywhere but first.
        if members.contains("^") { set += "^" }
        if members.contains("-") { set += "-" }
        return "[" + set + "]"
    }
}

/// A tag and how many files use it.
public struct TagCount: Hashable, Sendable {
    public let tag: String
    public let fileCount: Int
}

extension VaultIndex {
    /// Tags containing `query` (all tags when it is empty), most used first; a tag written
    /// with different capitals counts once, as Obsidian counts it.
    public nonisolated func tags(matching query: String, limit: Int = 30) async throws -> [TagCount] {
        guard limit > 0 else { return [] }
        let foldedQuery = query.lowercased()
        // LIKE ignores case for ASCII letters only, so any other character of the query
        // matches any text here, and the comparison below decides.
        let pattern = "%" + query.map { character in character.isASCII ? Self.escapedForLike(String(character)) : "%" }.joined() + "%"
        return try await readOnAReader { database in
            // SQLite groups spellings that differ in ASCII capitals; other capitals, such
            // as `#Été` and `#été`, are grouped here.
            let rows = try Row.fetchAll(database, sql: "SELECT tag, COUNT(DISTINCT path) AS fileCount FROM tags WHERE tag LIKE ? ESCAPE '\\' GROUP BY tag COLLATE NOCASE",
                                        arguments: [pattern])
            var spellingsByKey: [String: [TagCount]] = [:]
            for row in rows {
                let tag: String = row["tag"]
                let key = tag.lowercased()
                guard foldedQuery.isEmpty || key.contains(foldedQuery) else { continue }
                spellingsByKey[key, default: []].append(TagCount(tag: tag, fileCount: row["fileCount"]))
            }
            var counts: [TagCount] = []
            for spellings in spellingsByKey.values {
                // The most used spelling names the tag.
                guard let mostUsed = spellings.max(by: { leftSpelling, rightSpelling in leftSpelling.fileCount < rightSpelling.fileCount }) else { continue }
                guard spellings.count > 1 else { counts.append(mostUsed); continue }
                // One file may use several spellings, so their counts cannot be added.
                let placeholders = spellings.map { _ in "?" }.joined(separator: ", ")
                let fileCount = try Int.fetchOne(database, sql: "SELECT COUNT(DISTINCT path) FROM tags WHERE tag COLLATE NOCASE IN (\(placeholders))",
                                                 arguments: StatementArguments(spellings.map(\.tag))) ?? mostUsed.fileCount
                counts.append(TagCount(tag: mostUsed.tag, fileCount: fileCount))
            }
            return Array(counts.sorted { leftCount, rightCount in
                if leftCount.fileCount != rightCount.fileCount { return leftCount.fileCount > rightCount.fileCount }
                let comparison = leftCount.tag.caseInsensitiveCompare(rightCount.tag)
                return comparison == .orderedSame ? leftCount.tag < rightCount.tag : comparison == .orderedAscending
            }.prefix(limit))
        }
    }

    /// The tags of `counts` (read with an empty query, most used first) whose name contains `query` ignoring capitals, in
    /// the same order, at most `limit`: what `tags(matching:limit:)` answers for `query`, without reading the index again
    /// at each keystroke. Spellings are grouped by their lowercased name either way, so filtering the whole list keeps
    /// the query's groups, counts and order.
    public nonisolated static func tags(_ counts: [TagCount], matching query: String, limit: Int) -> [TagCount] {
        guard limit > 0 else { return [] }
        let foldedQuery = query.lowercased()
        guard !foldedQuery.isEmpty else { return Array(counts.prefix(limit)) }
        return Array(counts.lazy.filter { count in count.tag.lowercased().contains(foldedQuery) }.prefix(limit))
    }

    /// At most this many tags are kept for suggestions read once and filtered as the person types.
    public static let maximumTagsKeptForSuggestions = 20_000

    /// Notes with a property named `key`, ignoring capitals.
    public func paths(withPropertyKey key: String) throws -> [VaultPath] {
        try readThroughTheWriter { database in
            try Self.paths(withPropertyKeysSpelled: Self.spellings(ofPropertyKey: key, in: database), in: database)
                .compactMap { rawPath in try? VaultPath(rawPath) }
        }
    }

    nonisolated static func paths(withPropertyKeysSpelled spellings: [String], in database: Database) throws -> [String] {
        let placeholders = spellings.map { _ in "?" }.joined(separator: ", ")
        return try String.fetchAll(database, sql: "SELECT DISTINCT path FROM properties WHERE key COLLATE NOCASE IN (\(placeholders)) ORDER BY path",
                                   arguments: StatementArguments(spellings))
    }

    /// `key` in each way the vault writes it. SQLite ignores the capitals of ASCII letters by itself, so only a name with
    /// other letters, such as `Étude`, is looked for among the names in use.
    nonisolated static func spellings(ofPropertyKey key: String, in database: Database) throws -> [String] {
        guard !key.unicodeScalars.allSatisfy(\.isASCII) else { return [key] }
        let foldedKey = key.lowercased()
        let names = try String.fetchAll(database, sql: "SELECT key FROM properties GROUP BY key COLLATE NOCASE")
        // `é` in one character or in two is equal in Swift, not in SQLite: such a name is kept beside `key`.
        return [key] + names.filter { name in name.lowercased() == foldedKey }
    }
}
