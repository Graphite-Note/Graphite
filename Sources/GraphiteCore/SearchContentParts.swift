/**
 * File: SearchContentParts.swift
 * ------------------------------
 * Layer: Core
 * Description: The lines, blocks, sections and tasks of a note that `line:`, `block:`, `section:` and `task:` look in.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import Foundation

/// The lines, blocks, sections, and tasks `line:`, `block:`, `section:` and `task:` look in.
public enum SearchContentParts {

    public static func parts(of content: String, scope: SearchScope) -> [String] {
        switch scope {
        case .line:
            return lines(of: content)
        case .block:
            return blocks(of: content)
        case .section:
            return sections(of: content)
        case .task, .taskTodo, .taskDone:
            return tasks(of: content, scope: scope)
        default:
            return [content]
        }
    }

    /// The lines of `content`. A Windows line ending (`\r\n`) is one break, not two with an
    /// empty line between them that would split every paragraph of a synced note.
    static func lines(of content: String) -> [String] {
        content.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
    }

    /// Paragraphs and list items, as Obsidian divides a note into blocks.
    static func blocks(of content: String) -> [String] {
        var blocks: [String] = []
        var current: [String] = []
        func finish() { if !current.isEmpty { blocks.append(current.joined(separator: "\n")); current = [] } }
        for line in lines(of: content) {
            let trimmedLine = line.trimmingCharacters(in: .whitespaces)
            if trimmedLine.isEmpty { finish(); continue }
            // A line that begins with a tag goes on with its paragraph.
            if isListItem(trimmedLine) || MarkdownHeadingSyntax.level(of: line) != nil { finish() }
            current.append(line)
        }
        finish()
        return blocks
    }

    /// Text between headings.
    static func sections(of content: String) -> [String] {
        var sections: [String] = []
        var current: [String] = []
        var fences = CodeFenceTracker()
        let textForFences = FormulaFences.hidden(in: ObsidianComments.hidingUnclosedFences(in: content))
        for (line, lineForFences) in zip(lines(of: content), lines(of: textForFences)) {
            let isCode = fences.isCodeLine(untrimmedLine: lineForFences)
            if !isCode, MarkdownHeadingSyntax.level(of: line) != nil, !current.isEmpty {
                sections.append(current.joined(separator: "\n"))
                current = []
            }
            current.append(line)
        }
        if !current.isEmpty { sections.append(current.joined(separator: "\n")) }
        return sections
    }

    static func tasks(of content: String, scope: SearchScope) -> [String] {
        var taskTexts: [String] = []
        var pendingContents: [(text: String, quoteDepth: Int)] = [(ObsidianComments.hidingUnclosedFences(in: content), 0)]
        while let quotedContent = pendingContents.popLast() {
            // The block scanner keeps a task's continuation lines together, and leaves
            // frontmatter, fenced code, indented code and display math out of task lists.
            let source = quotedContent.text as NSString
            let blocks = NoteBlocks.blocks(in: quotedContent.text)
            for (blockIndex, block) in blocks.enumerated() {
                if block.kind == .quote, quotedContent.quoteDepth < SearchQueryParser.maximumNestingDepth {
                    let unquotedText = lines(of: block.text).map { line in
                        let prefixLength = MarkdownListSyntax.listLine(line)?.quotePrefix.utf16.count ?? 0
                        return (line as NSString).substring(from: prefixLength)
                    }.joined(separator: "\n")
                    // Frontmatter exists only at the start of the actual note. A quoted
                    // thematic break must not turn its following tasks into frontmatter.
                    pendingContents.append(("\n" + unquotedText, quotedContent.quoteDepth + 1))
                    continue
                }
                guard block.kind == .listItem,
                      let firstLine = lines(of: block.text).first,
                      let listLine = MarkdownListSyntax.listLine(firstLine), let status = listLine.taskStatus else { continue }
                if scope == .taskTodo && status != " " { continue }
                if scope == .taskDone && status == " " { continue }
                var taskText = (block.text as NSString).substring(from: listLine.prefixLength)
                var taskEnd = NSMaxRange(block.range)
                // CommonMark allows an unindented paragraph to continue a list item
                // lazily. Keep it with its task, but a blank line ends that continuation.
                for continuation in blocks.dropFirst(blockIndex + 1) {
                    guard continuation.kind == .paragraph, continuation.range.location >= taskEnd else { break }
                    let separator = source.substring(with: NSRange(location: taskEnd, length: continuation.range.location - taskEnd))
                    guard separator == "\n" || separator == "\r\n" || separator == "\r" else { break }
                    taskText += separator + continuation.text
                    taskEnd = NSMaxRange(continuation.range)
                }
                taskTexts.append(taskText)
            }
        }
        return taskTexts
    }

    private static func isListItem(_ trimmedLine: String) -> Bool {
        trimmedLine.range(of: "^(?:[-*+]|\\d+[.)])\\s", options: .regularExpression) != nil
    }
}
