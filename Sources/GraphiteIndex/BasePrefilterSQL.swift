/**
 * File: BasePrefilterSQL.swift
 * ----------------------------
 * Layer: Index
 * Description: Turns the part of a base's filters the index can answer into SQL over its tables.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

/// SQL for a base's pre-filter (`BasePrefilterCondition`), read two ways.
///
/// The superset holds for every file the filter is true for, and nil means every file.
/// The subset holds only for files the filter is true for, and nil means no file is
/// known to; it exists only for exact conditions, which never fail to evaluate. A `not`
/// keeps out only the files its condition's subset holds, so files for which that
/// condition fails or is uncertain always reach the evaluator.
enum BasePrefilterSQL {
    struct Fragment {
        let text: String
        let arguments: StatementArguments
    }

    struct Bounds {
        let superset: Fragment?
        let subset: Fragment?
    }

    static func bounds(of condition: BasePrefilterCondition, in database: Database) throws -> Bounds {
        switch condition {
        case .anyFile:
            return Bounds(superset: nil, subset: nil)
        case .requirement(let requirement, let isExact):
            return Bounds(superset: try VaultIndex.supersetCondition(for: requirement, in: database),
                          subset: isExact ? VaultIndex.subsetCondition(for: requirement) : nil)
        case .propertyText(let requirement):
            return Bounds(superset: try VaultIndex.supersetCondition(for: requirement, in: database), subset: nil)
        case .allOf(let children):
            let childBounds = try children.map { child in try bounds(of: child, in: database) }
            let subsets = childBounds.compactMap(\.subset)
            return Bounds(superset: joined(childBounds.compactMap(\.superset), by: "AND"),
                          subset: !children.isEmpty && subsets.count == children.count ? joined(subsets, by: "AND") : nil)
        case .anyOf(let children):
            let childBounds = try children.map { child in try bounds(of: child, in: database) }
            let supersets = childBounds.compactMap(\.superset)
            let subsets = childBounds.compactMap(\.subset)
            // A child the index cannot narrow lets every file through. Evaluation stops at
            // the first child that fails, so the subset needs every child exact.
            return Bounds(superset: !children.isEmpty && supersets.count == children.count ? joined(supersets, by: "OR") : nil,
                          subset: !children.isEmpty && subsets.count == children.count ? joined(subsets, by: "OR") : nil)
        case .noneOf(let children):
            let childBounds = try children.map { child in try bounds(of: child, in: database) }
            let negatedSubsets = childBounds.compactMap(\.subset).map(negated)
            // Every child exact: a file outside each child's superset fails none of them.
            let isExact = !children.isEmpty && childBounds.allSatisfy { bounds in bounds.subset != nil && bounds.superset != nil }
            return Bounds(superset: joined(negatedSubsets, by: "AND"),
                          subset: isExact ? joined(childBounds.compactMap(\.superset).map(negated), by: "AND") : nil)
        }
    }

    /// Files with one of the names, written in ASCII.
    static func nameCondition(_ names: [String], isWithoutExtension: Bool) -> Fragment? {
        guard !names.isEmpty, VaultIndex.isSafeForCaseInsensitiveSQL(names) else { return nil }
        // A basename is the file name without its last extension.
        let endings = isWithoutExtension ? ["", ".%"] : [""]
        var patterns: [String] = []
        for name in names.map(VaultIndex.likePattern(escaping:)) {
            for ending in endings { patterns += [name + ending, "%/" + name + ending] }
        }
        return pathCondition(matchingAny: patterns)
    }

    /// Files whose path holds one of the texts, written in ASCII.
    static func pathCondition(containingAny texts: [String]) -> Fragment? {
        guard !texts.isEmpty, VaultIndex.isSafeForCaseInsensitiveSQL(texts) else { return nil }
        return pathCondition(matchingAny: texts.map { text in "%" + VaultIndex.likePattern(escaping: text) + "%" })
    }

    private static func pathCondition(matchingAny patterns: [String]) -> Fragment {
        let comparisons = Array(repeating: "path LIKE ? ESCAPE '\\'", count: patterns.count).joined(separator: " OR ")
        return Fragment(text: "(\(comparisons) OR \(VaultIndex.storedTextIsNotASCII("path")))", arguments: StatementArguments(patterns))
    }

    static func timeCondition(_ time: BaseFileTime, from earliest: Double?, through latest: Double?) -> Fragment? {
        // As a record reads it: a file without a creation date has its modification date.
        let column = time == .modified ? "modified" : "COALESCE(created, modified)"
        let bounds = [(sql: "\(column) >= ?", limit: earliest), (sql: "\(column) <= ?", limit: latest)].filter { bound in bound.limit != nil }
        guard !bounds.isEmpty else { return nil }
        return Fragment(text: "(" + bounds.map(\.sql).joined(separator: " AND ") + ")", arguments: StatementArguments(bounds.compactMap(\.limit)))
    }

    private static func joined(_ fragments: [Fragment], by connective: String) -> Fragment? {
        guard fragments.count > 1 else { return fragments.first }
        return Fragment(text: "(" + fragments.map(\.text).joined(separator: " \(connective) ") + ")",
                        arguments: fragments.reduce(into: StatementArguments()) { arguments, fragment in arguments += fragment.arguments })
    }

    private static func negated(_ fragment: Fragment) -> Fragment {
        Fragment(text: "NOT (\(fragment.text))", arguments: fragment.arguments)
    }
}
