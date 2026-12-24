/**
 * File: BaseRecordReuse.swift
 * ---------------------------
 * Layer: Index
 * Description: Records a base query loaded, so the next query reads again only the files that changed.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 22/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

/// Records a base query loaded, each with the index row it was read from, so the next
/// query over the same index reads again only the files that changed. Of a file the base's
/// filters left out only that row is kept: until it changes, no query needs its record.
///
/// Invariant: `update` rewrites a file's properties, tags and links together with its
/// `files` row, and every change to a file changes its size, modification date, creation
/// date or content state. An unchanged row therefore means an unchanged record.
public struct LoadedBaseRecords: Sendable {
    fileprivate struct RowRevision: Hashable, Sendable {
        let size: Int
        let modifiedInterval: Double
        let createdInterval: Double?
        /// The stored number (`IndexedContentState`), not whether there is one: a note that arrives from the
        /// cloud keeps its size and dates, and only this says that its properties are known now.
        let contentState: Int

        init(of fileRow: VaultIndex.IndexedFileRow, in row: Row) {
            size = fileRow.size
            modifiedInterval = fileRow.modifiedInterval
            createdInterval = fileRow.createdInterval
            contentState = row["contentIndexed"]
        }
    }

    fileprivate struct RevisionedRecord: Sendable {
        let revision: RowRevision
        let record: BaseFileRecord
    }

    fileprivate var recordsByPath: [String: RevisionedRecord]
    /// The index rows of the files the filters left out, under `leftOutConditions`.
    fileprivate var leftOutRevisions: [String: RowRevision] = [:]
    fileprivate var leftOutConditions: BaseFilterConditions?
    /// What the records hold; a query that keeps something else reads them again.
    public let contents: BaseRecordContents
    /// Records the query that produced this read from the database rather than reused.
    let rereadRecordCount: Int
    /// Records held for the next query.
    public var recordCount: Int { recordsByPath.count }
    /// Files of which only the index row is held, since the filters left them out.
    public var leftOutCount: Int { leftOutRevisions.count }
    /// Nothing is known of an earlier query.
    public var isEmpty: Bool { recordsByPath.isEmpty && leftOutRevisions.isEmpty }

    /// The record a query went through for this file; nil when it did not go through it.
    public func record(at path: VaultPath) -> BaseFileRecord? {
        recordsByPath[path.rawValue]?.record
    }

    /// Whether the filters left this file out by what is in it.
    public func leftOut(_ path: VaultPath) -> Bool {
        leftOutRevisions[path.rawValue] != nil
    }

    /// What is known of files left out, when it holds for a query under these conditions.
    fileprivate func leftOut(under conditions: BaseFilterConditions?) -> (conditions: BaseFilterConditions?, revisions: [String: RowRevision]) {
        guard let conditions, let leftOutConditions, leftOutConditions.stillHold(under: conditions) else { return (nil, [:]) }
        return (leftOutConditions, leftOutRevisions)
    }

    /// The same records without those of the files the filters left out, which the next query passes over.
    public func lettingGo(of filesLeftOut: BaseFilesLeftOut?) -> LoadedBaseRecords {
        guard let filesLeftOut else { return self }
        var remaining = self
        // A run that had few files to look at may not have read `this`, which those left out before were judged by.
        if let conditions = leftOutConditions?.joined(with: filesLeftOut.conditions) {
            remaining.leftOutConditions = conditions
        } else {
            remaining.leftOutRevisions = [:]
            remaining.leftOutConditions = filesLeftOut.conditions
        }
        for path in filesLeftOut.paths {
            guard let revision = remaining.recordsByPath.removeValue(forKey: path.rawValue)?.revision else { continue }
            remaining.leftOutRevisions[path.rawValue] = revision
        }
        return remaining
    }

    /// Nothing loaded yet: the next query reads every record.
    public init() {
        recordsByPath = [:]
        rereadRecordCount = 0
        contents = .everything
    }

    fileprivate init(recordsByPath: [String: RevisionedRecord], rereadRecordCount: Int, contents: BaseRecordContents) {
        self.recordsByPath = recordsByPath
        self.rereadRecordCount = rereadRecordCount
        self.contents = contents
    }
}

extension VaultIndex {
    /// The same batch as `baseRecords(matching:contents:)`, reusing the records in
    /// `previousRecords` whose files have not changed in the index since.
    /// - Parameter conditions: What the query's filters decide by. Files `previousRecords` knows to be left out under
    ///   the same conditions are named in the batch and not loaded; nil loads every file.
    /// - Returns: The batch, and the loaded records to pass to the next query.
    /// On a reader, outside the actor (`baseRecords(matching:contents:)`).
    public nonisolated func baseRecords(matching prefilter: BaseRecordPrefilter, contents: BaseRecordContents = .everything,
                                        reusing previousRecords: LoadedBaseRecords,
                                        conditions: BaseFilterConditions? = nil) async throws -> (batch: BaseRecordBatch, loadedRecords: LoadedBaseRecords) {
        let reusableRecords = previousRecords.contents == contents ? previousRecords.recordsByPath : [:]
        let known = previousRecords.leftOut(under: conditions)
        return try await readOnAReader { database in
            let (whereClause, arguments) = try Self.sqlCondition(for: prefilter, in: database)
            let rows = try Row.fetchAll(database, sql: "SELECT path, size, modified, created, contentIndexed FROM files WHERE \(whereClause) ORDER BY path",
                                        arguments: arguments)
            var orderedPaths: [String] = []
            orderedPaths.reserveCapacity(rows.count)
            var revisionsByPath: [String: LoadedBaseRecords.RowRevision] = [:]
            revisionsByPath.reserveCapacity(rows.count)
            var changedRows: [IndexedFileRow] = []
            var leftOutRevisions: [String: LoadedBaseRecords.RowRevision] = [:]
            for row in rows {
                let fileRow = IndexedFileRow(row)
                let revision = LoadedBaseRecords.RowRevision(of: fileRow, in: row)
                if known.revisions[fileRow.path] == revision {
                    leftOutRevisions[fileRow.path] = revision
                    continue
                }
                orderedPaths.append(fileRow.path)
                revisionsByPath[fileRow.path] = revision
                if reusableRecords[fileRow.path]?.revision != revision { changedRows.append(fileRow) }
            }
            var recordsByPath: [String: LoadedBaseRecords.RevisionedRecord] = [:]
            recordsByPath.reserveCapacity(orderedPaths.count)
            for record in try Self.records(for: changedRows, contents: contents, in: database) {
                guard let revision = revisionsByPath[record.path.rawValue] else { continue }
                recordsByPath[record.path.rawValue] = LoadedBaseRecords.RevisionedRecord(revision: revision, record: record)
            }
            var records: [BaseFileRecord] = []
            records.reserveCapacity(orderedPaths.count)
            for pathText in orderedPaths {
                if let reread = recordsByPath[pathText] {
                    records.append(reread.record)
                } else if let reused = reusableRecords[pathText], reused.revision == revisionsByPath[pathText] {
                    recordsByPath[pathText] = reused
                    records.append(reused.record)
                }
            }
            var loadedRecords = LoadedBaseRecords(recordsByPath: recordsByPath, rereadRecordCount: changedRows.count, contents: contents)
            loadedRecords.leftOutRevisions = leftOutRevisions
            loadedRecords.leftOutConditions = known.conditions
            return (BaseRecordBatch(records: records, pathsLeftOut: Array(leftOutRevisions.keys)), loadedRecords)
        }
    }
}
