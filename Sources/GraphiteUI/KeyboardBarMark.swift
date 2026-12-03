/**
 * File: KeyboardBarMark.swift
 * ---------------------------
 * Layer: UI
 * Description: The inline marks the iPhone's Aa panel and edit menu apply and show as applied, and the kinds of block
 *              the keyboard bar's block button names for the cursor's line.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */

import Foundation

/// An inline mark: its name, its symbol and the command that applies or removes it, as the Aa panel and the edit menu's
/// Format offer them.
enum KeyboardBarMark: CaseIterable {
    case bold, italic, strikethrough, code, highlight, inlineMath

    var title: String {
        switch self {
        case .bold: "Bold"
        case .italic: "Italic"
        case .strikethrough: "Strikethrough"
        case .code: "Code"
        case .highlight: "Highlight"
        case .inlineMath: "Math"
        }
    }

    var systemImage: String {
        switch self {
        case .bold: "bold"
        case .italic: "italic"
        case .strikethrough: "strikethrough"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .highlight: "highlighter"
        case .inlineMath: "function"
        }
    }

    var command: EditorCommand {
        switch self {
        case .bold: .bold
        case .italic: .italic
        case .strikethrough: .strikethrough
        case .code: .code
        case .highlight: .highlight
        case .inlineMath: .math
        }
    }
}

/// The block the cursor's line belongs to, which the keyboard bar's block button shows: a paragraph, a heading and its
/// level, one of the three lists, a quote, or a table.
enum KeyboardBarBlockKind: Hashable {
    case paragraph
    case heading(level: Int)
    case bulletedList, numberedList, task, quote, table

    /// What VoiceOver reads as the block button's value.
    var title: String {
        switch self {
        case .paragraph: "Paragraph"
        case .heading(let level): "Heading \(level)"
        case .bulletedList: "Bulleted List"
        case .numberedList: "Numbered List"
        case .task: "Checklist"
        case .quote: "Quote"
        case .table: "Table"
        }
    }

    /// The symbol of the block; nil for a heading, which shows its level in words ("H2").
    var systemImage: String? {
        switch self {
        case .paragraph: "paragraphsign"
        case .heading: nil
        case .bulletedList: "list.bullet"
        case .numberedList: "list.number"
        case .task: "checklist"
        case .quote: "text.quote"
        case .table: "tablecells"
        }
    }

    var headingLevel: Int? {
        if case .heading(let level) = self { return level }
        return nil
    }
}
