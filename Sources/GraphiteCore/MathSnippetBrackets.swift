/**
 * File: MathSnippetBrackets.swift
 * -------------------------------
 * Layer: Core
 * Description: The brackets of the formula being edited that an editor colors, and the pair around the cursor.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation

/// A formula's brackets as LaTeX Suite colors them: each pair by how many pairs are around
/// it, and the ones without a partner apart. Ranges are in the formula's UTF-16 units.
public struct MathSnippetBrackets: Equatable, Sendable {
    public struct Bracket: Equatable, Sendable {
        public let range: NSRange
        /// How many pairs are around this one's; nil for a bracket without a partner.
        public let depth: Int?
    }

    public let brackets: [Bracket]
    /// The two brackets of the innermost pair around the cursor, or of the first pair in the selection.
    public let pairAtSelection: [NSRange]

    public init(latex: String, selection: NSRange) {
        let (pairs, unpaired) = LaTeXFormula(latex).brackets()
        brackets = pairs.flatMap { pair in
            [Bracket(range: NSRange(pair.opening), depth: pair.depth), Bracket(range: NSRange(pair.closing), depth: pair.depth)]
        } + unpaired.map { range in Bracket(range: NSRange(range), depth: nil) }
        let end = NSMaxRange(selection)
        let ofSelection = selection.length > 0
            ? pairs.first { pair in pair.opening.lowerBound >= selection.location && pair.closing.upperBound <= end } : nil
        // Pairs come in the order of their opening brackets, so the last one around the cursor is the innermost.
        let pair = ofSelection ?? pairs.last { pair in pair.opening.lowerBound <= end && pair.closing.upperBound >= end }
        pairAtSelection = pair.map { pair in [NSRange(pair.opening), NSRange(pair.closing)] } ?? []
    }
}
