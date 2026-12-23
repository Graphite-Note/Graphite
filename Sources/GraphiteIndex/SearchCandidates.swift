/**
 * File: SearchCandidates.swift
 * ----------------------------
 * Layer: Index
 * Description: The files that may match a search, read in the order of its results a batch at a time.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

/// The files that may match a search, read in the order of its results a batch at a time.
struct SearchCandidates {
    /// How the files are told from the others.
    private enum Source {
        /// Rows found beforehand by word and by name.
        case rows(SearchRowSet)
        /// A condition SQLite tries on each file, leaving out the files listed already.
        case condition(SearchSQLCondition, excludedPaths: [String])
    }

    private let source: Source
    private let sortOrder: SearchSortOrder
    /// True when every candidate matches; otherwise `SearchMatcher` checks each.
    let areExact: Bool

    /// The candidates for `expression` (every file for nil), without `listedFiles`, which the results show already.
    /// - Parameters:
    ///   - plan: The expression's `SearchRowPlan`, used when `names` was read for it.
    init(for expression: SearchExpression?, plan: (plan: SearchRowPlan, isExact: Bool)?, names: SearchedNames?, sortOrder: SearchSortOrder,
         listedFiles: [SearchedNames.LeadingFile], in database: Database) throws {
        self.sortOrder = sortOrder
        if let names, let plan {
            var rows = try plan.plan.rows(names: names, in: database)
            for file in listedFiles { rows.remove(file.rowIdentifier) }
            // Only names have an index that gives them in order. By another order, SQLite sorts all
            // it finds, so many rows are quicker to find as it reads them.
            if sortOrder.isByName || rows.count <= SearchedNames.maximumListedRows {
                source = .rows(rows)
                areExact = plan.isExact
                return
            }
        }
        let everyFile = SearchSQLCondition(sql: "1", arguments: [], isExact: true)
        let condition = expression.map { expression in SearchSQLCompiler.condition(for: expression) } ?? everyFile
        source = .condition(condition, excludedPaths: listedFiles.map(\.path))
        areExact = condition.isExact
    }

    /// The next `limit` candidates after `position`, with the columns `rowid`, `path`, `title`, `contentIndexed` and `sortValue`.
    func rows(after position: SearchSortPosition?, limit: Int, in database: Database) throws -> [Row] {
        switch source {
        case .condition(let condition, let excludedPaths):
            let exclusion = excludedPaths.isEmpty ? "" : " AND files.path NOT IN (\(databaseQuestionMarks(count: excludedPaths.count)))"
            return try fetchRows(where: "(\(condition.sql))\(exclusion)",
                                 arguments: condition.arguments + excludedPaths.map { path in path as (any DatabaseValueConvertible)? },
                                 after: position, limit: limit, in: database)
        case .rows(let rows):
            let isListed = rows.count <= SearchedNames.maximumListedRows
            let identifiers = isListed ? rows.rowIdentifiers : try firstIdentifiers(of: rows, after: position, limit: limit, in: database)
            guard !identifiers.isEmpty else { return [] }
            return try fetchRows(where: "files.rowid IN (\(databaseQuestionMarks(count: identifiers.count)))",
                                 arguments: identifiers.map { identifier in identifier as (any DatabaseValueConvertible)? },
                                 after: position, limit: limit, in: database)
        }
    }

    private func fetchRows(where condition: String, arguments: [(any DatabaseValueConvertible)?], after position: SearchSortPosition?, limit: Int,
                           in database: Database) throws -> [Row] {
        let start = startCondition(after: position)
        return try Row.fetchAll(database, sql: """
            SELECT files.rowid, files.path, files.title, files.contentIndexed, \(sortOrder.sqlSortValue) AS sortValue FROM files
            WHERE \(condition) AND \(start.sql) ORDER BY \(sortOrder.sqlOrdering) LIMIT ?
            """, arguments: StatementArguments(arguments + start.arguments + [limit]))
    }

    /// The first `limit` of `rows` after `position`, found by reading the index on sorted names until there are enough.
    private func firstIdentifiers(of rows: SearchRowSet, after position: SearchSortPosition?, limit: Int, in database: Database) throws -> [Int64] {
        let start = startCondition(after: position)
        let identifiersInOrder = try Int64.fetchCursor(database, sql: "SELECT files.rowid FROM files WHERE \(start.sql) ORDER BY \(sortOrder.sqlOrdering)",
                                                       arguments: StatementArguments(start.arguments))
        var identifiers: [Int64] = []
        while identifiers.count < limit, let identifier = try identifiersInOrder.next() {
            if rows.contains(identifier) { identifiers.append(identifier) }
        }
        return identifiers
    }

    private func startCondition(after position: SearchSortPosition?) -> (sql: String, arguments: [(any DatabaseValueConvertible)?]) {
        guard let position else { return ("1", []) }
        return (sortOrder.sqlRowsAfterPosition, [position.sortValue, position.sortValue, position.path])
    }
}
