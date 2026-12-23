/**
 * File: BoundedYAML.swift
 * -----------------------
 * Layer: Core
 * Description: Loads a note's properties with bounded work, whatever their aliases expand to.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import Foundation
import Yams

/// Loads note frontmatter with bounded work. YAML aliases repeat a node wherever they
/// appear, so a few hundred bytes of nested aliases ("billion laughs") expand to millions
/// of values and hang indexing. Composing the node tree shares aliased nodes; counting the
/// expanded tree stops at the budget, and only a document within it becomes values.
enum BoundedYAML {
    /// Without aliases every node takes at least one byte of YAML, so the byte count
    /// bounds a plain document; the allowance leaves room for ordinary alias reuse.
    private static let aliasExpansionAllowance = 10_000

    /// The first document of `yaml` as a tree. The encoding is named because Yams otherwise reads the app's whole environment
    /// for one at each call, which took most of the time of reading a note's properties.
    static func composed(_ yaml: String) throws -> Node? {
        try Yams.compose(yaml: yaml, .default, .default, .utf8)
    }

    /// The document as a tree, for what is read as it is written: as values, Yams reads YAML 1.1, where `No` is false, `0100`
    /// is 64, `12:30` is 750 and `2026-12-22` a point in time.
    static func loadedRoot(_ yaml: String) -> Node? {
        guard !YAMLNesting.exceedsSafeDepth(yaml), !YAMLAliasExpansion.exceedsAnchorCount(yaml), let root = try? composed(yaml),
              !YAMLAliasExpansion.exceedsLimits(root, sourceByteCount: yaml.utf8.count),
              isWithinExpansionBudget(root, yamlByteCount: yaml.utf8.count), hasOnlyScalarKeys(root) else { return nil }
        return root
    }

    /// Whether every key of every mapping in `root` is a scalar. Yams turns a mapping into values only with text keys and
    /// stops the app on any other: `date: {{date:YYYY-MM-DD}}`, an Obsidian template's unquoted placeholder, is a flow
    /// mapping whose key is itself a mapping. Such frontmatter is refused, as invalid YAML is, and the note still reads.
    static func hasOnlyScalarKeys(_ root: Node) -> Bool {
        var pendingNodes = [root]
        while let node = pendingNodes.popLast() {
            switch node {
            case .mapping(let mapping):
                for (key, value) in mapping {
                    guard case .scalar = key else { return false }
                    pendingNodes.append(value)
                }
            case .sequence(let sequence):
                pendingNodes.append(contentsOf: sequence)
            case .scalar, .alias:
                break
            }
        }
        return true
    }

    /// Whether `root`, with every alias expanded, stays within the node budget for YAML of
    /// `yamlByteCount` bytes. Code that converts or serializes a composed node tree checks
    /// this first, because both expand aliases.
    static func isWithinExpansionBudget(_ root: Node, yamlByteCount: Int) -> Bool {
        let maximumNodeCount = yamlByteCount + aliasExpansionAllowance
        // Nodes are counted when found rather than when visited, so the pending list
        // never holds more than the budget either.
        var nodeCount = 1
        var pendingNodes = [root]
        while let node = pendingNodes.popLast() {
            switch node {
            case .mapping(let mapping):
                nodeCount += 2 * mapping.count
                guard nodeCount <= maximumNodeCount else { return false }
                for (key, value) in mapping { pendingNodes.append(key); pendingNodes.append(value) }
            case .sequence(let sequence):
                nodeCount += sequence.count
                guard nodeCount <= maximumNodeCount else { return false }
                pendingNodes.append(contentsOf: sequence)
            case .scalar, .alias:
                break
            }
        }
        return true
    }
}
