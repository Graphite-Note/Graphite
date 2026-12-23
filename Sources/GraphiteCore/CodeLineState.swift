/**
 * File: CodeLineState.swift
 * -------------------------
 * Layer: Core
 * Description: What a line of code ends inside, a comment, a string, a tag or the text of a script, so the colors of the
 *              next line can be found without reading the block again.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

/// The construct a line of code ends inside, which the next line continues: a block
/// comment, a string that spans lines, or a markup tag whose attributes go on.
public enum CodeLineState: Hashable, Sendable {
    case normal
    case blockComment(ruleIndex: Int, depth: Int)
    case string(ruleIndex: Int)
    case markupTag
    /// In the opening tag of a script or a style sheet, `<script src=`.
    case rawTextTag(MarkupRawText)
    /// In the text of a script or a style sheet, which holds no tags: `i<n` in it opens none.
    case rawText(MarkupRawText)

    /// The state as one integer, to keep beside a line of text; see `init(storedValue:)`.
    public var storedValue: Int {
        switch self {
        case .normal: 0
        case .markupTag: 1
        case .rawTextTag(let element): 1 | ((1 + 2 * element.rawValue) << 2)
        case .rawText(let element): 1 | ((2 + 2 * element.rawValue) << 2)
        case .string(let ruleIndex): 2 | (ruleIndex << 2)
        case .blockComment(let ruleIndex, let depth): 3 | (ruleIndex << 2) | (depth << 10)
        }
    }

    public init?(storedValue: Int) {
        guard storedValue >= 0 else { return nil }
        let ruleIndex = (storedValue >> 2) & 0xFF
        switch storedValue & 3 {
        case 0: self = .normal
        case 1:
            guard ruleIndex > 0 else { self = .markupTag; return }
            guard let element = MarkupRawText(rawValue: (ruleIndex - 1) / 2) else { return nil }
            self = ruleIndex % 2 == 1 ? .rawTextTag(element) : .rawText(element)
        case 2: self = .string(ruleIndex: ruleIndex)
        default: self = .blockComment(ruleIndex: ruleIndex, depth: storedValue >> 10)
        }
    }
}

/// The markup elements whose text is not markup, up to their closing tag.
public enum MarkupRawText: Int, CaseIterable, Sendable {
    case script, style

    /// The element's name in lowercase.
    var name: String {
        switch self {
        case .script: "script"
        case .style: "style"
        }
    }
}
