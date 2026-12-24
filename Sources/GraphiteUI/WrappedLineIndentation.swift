/**
 * File: WrappedLineIndentation.swift
 * ----------------------------------
 * Layer: UI
 * Description: Sets the lines a list item, quote or indented line of the editor wraps onto under its text, past its marker, and
 *              a line without letters on the vault's side, as TextKit lays each paragraph out.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Obsidian sets the lines a long list item wraps onto under the item's text, and a quote's under the quote's. The room is
/// that of the characters before the text as they are drawn: tabs, a bullet, `12. `, a checkbox whose `-` is hidden.
///
/// The indent is no attribute of the note's text: TextKit asks for each paragraph as it lays it out, so a long note is
/// measured only where it is shown, and styling a note or a typed letter sets nothing more than before. A paragraph is asked
/// for again when its text or its attributes change, which is also how the indent follows a marker that shows or hides.
///
/// TextKit asks where it lays out: for a text view, on the main thread, where the editor gives the text size too.
final class WrappedLineIndentation: NSObject, NSTextContentStorageDelegate {
    /// The size of the note's text, which the room kept for a deep item's words follows.
    private var textSize: CGFloat = 17
    /// The vault's "Right-to-left", which says where a line without a letter starts.
    private var runsFromRightToLeft = false
    /// The widths of the characters before a line's text as drawn: most lines of a note have the same few.
    private var widthsByPrefix: [NSAttributedString: CGFloat] = [:]
    private static let maximumRememberedPrefixes = 500
    /// The widest indent a paragraph asked for since the paragraphs were last all made, and the limit it had then.
    private var widestIndent: CGFloat = 0
    private var limitOfMadeParagraphs = CGFloat.greatestFiniteMagnitude

    /// Takes in the editor's settings; the note is styled again after they change, which has its paragraphs made again.
    func follow(_ configuration: EditorConfiguration) {
        textSize = configuration.textSize
        runsFromRightToLeft = configuration.runsFromRightToLeft
    }

    func textContentStorage(_ textContentStorage: NSTextContentStorage, textParagraphWith range: NSRange) -> NSTextParagraph? {
        guard let textStorage = textContentStorage.textStorage else { return nil }
        let source = textStorage.mutableString
        let prefixLength = Self.prefixLength(ofLine: range, in: source)
        let hasIndent = prefixLength > 0 && prefixLength < range.length
        guard hasIndent || (runsFromRightToLeft && range.length > 0) else { return nil }
        let paragraphStyle = textStorage.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle ?? .default
        // Code in its box, quoted code and hidden lines have a layout of their own.
        guard paragraphStyle.headIndent == 0, paragraphStyle.firstLineHeadIndent == 0, paragraphStyle.maximumLineHeight == 0,
              let indentedStyle = paragraphStyle.mutableCopy() as? NSMutableParagraphStyle else { return nil }
        // Of a line whose direction it finds itself TextKit indents the left side, also when the line runs from the right.
        if paragraphStyle.baseWritingDirection == .natural, startsFromTheRight(range, textStart: range.location + prefixLength, of: source) {
            indentedStyle.baseWritingDirection = .rightToLeft
        } else if !hasIndent {
            return nil
        }
        if hasIndent {
            let prefixWidth = width(ofPrefix: textStorage.attributedSubstring(from: NSRange(location: range.location, length: prefixLength)))
            widestIndent = max(widestIndent, prefixWidth)
            indentedStyle.headIndent = min(prefixWidth, Self.widestIndent(inColumnOfWidth: Self.columnWidth(of: textContentStorage), textSize: textSize))
        }
        let paragraph = NSMutableAttributedString(attributedString: textStorage.attributedSubstring(from: range))
        paragraph.addAttribute(.paragraphStyle, value: indentedStyle, range: NSRange(location: 0, length: paragraph.length))
        return NSTextParagraph(attributedString: paragraph)
    }

    /// Whether the line runs from the right: by its first letter, or by the vault's side for a line without one, but for a
    /// fence of code, whose code runs from the left.
    private func startsFromTheRight(_ line: NSRange, textStart: Int, of source: NSString) -> Bool {
        if let direction = FirstLetterDirection(in: line, of: source) { return direction == .rightToLeft }
        guard runsFromRightToLeft else { return false }
        return textStart >= NSMaxRange(line) || !Self.fenceMarkers.contains(source.character(at: textStart))
    }

    /// The indent of the line that holds `location` with its markers shown, as it is while the caret is on it: pictures are
    /// sized by it, so that none changes its size as the caret comes and goes.
    func indentWithMarkersShown(ofLineAt location: Int, in source: NSString, attributes: [NSAttributedString.Key: Any], columnWidth: CGFloat) -> CGFloat {
        let lineStart = source.lineRange(for: NSRange(location: location, length: 0)).location
        let line = NSRange(location: lineStart, length: location - lineStart)
        let prefix = NSRange(location: lineStart, length: Self.prefixLength(ofLine: line, in: source))
        guard prefix.length > 0 else { return 0 }
        return min(width(ofPrefix: NSAttributedString(string: source.substring(with: prefix), attributes: attributes)),
                   Self.widestIndent(inColumnOfWidth: columnWidth, textSize: textSize))
    }

    private func width(ofPrefix prefix: NSAttributedString) -> CGFloat {
        if let width = widthsByPrefix[prefix] { return width }
        if widthsByPrefix.count >= Self.maximumRememberedPrefixes { widthsByPrefix.removeAll() }
        let width = prefix.size().width
        widthsByPrefix[prefix] = width
        return width
    }

    // MARK: Narrow columns

    /// A line keeps room for a few words, as in the reading view: set in past the column's end, its text was not drawn.
    private static func widestIndent(inColumnOfWidth columnWidth: CGFloat?, textSize: CGFloat) -> CGFloat {
        guard let columnWidth else { return .greatestFiniteMagnitude }
        return max(columnWidth - 8 * textSize, 0)
    }

    /// The width of the text column; nil before the text view has one.
    private static func columnWidth(of textContentStorage: NSTextContentStorage) -> CGFloat? {
        guard let textContainer = textContentStorage.textLayoutManagers.first?.textContainer, textContainer.size.width > 0 else { return nil }
        return textContainer.size.width - 2 * textContainer.lineFragmentPadding
    }

    /// Has the paragraphs made again when the column's new width limits an indent, or no longer limits one: TextKit keeps
    /// them from one width to the next. Called outside its layout.
    func followColumnWidth(of textLayoutManager: NSTextLayoutManager?) {
        guard let textContentStorage = textLayoutManager?.textContentManager as? NSTextContentStorage,
              let textStorage = textContentStorage.textStorage else { return }
        let limit = Self.widestIndent(inColumnOfWidth: Self.columnWidth(of: textContentStorage), textSize: textSize)
        guard limit != limitOfMadeParagraphs else { return }
        let limitsAnIndent = widestIndent > min(limit, limitOfMadeParagraphs)
        limitOfMadeParagraphs = limit
        guard limitsAnIndent else { return }
        widestIndent = 0
        textStorage.beginEditing()
        textStorage.edited(.editedAttributes, range: NSRange(location: 0, length: textStorage.length), changeInLength: 0)
        textStorage.endEditing()
    }

    // MARK: The characters before a line's text

    /// The length of what stands before the text of the line at `lineRange`: its indentation and quote markers, and its list
    /// markers (`- `, `1. ` or `1) `, more than one for `- - x`) with a task's `[ ] `; 0 for most lines.
    static func prefixLength(ofLine lineRange: NSRange, in source: NSString) -> Int {
        let end = NSMaxRange(lineRange)
        var location = lineRange.location
        while location < end, isSpace(source.character(at: location)) || source.character(at: location) == greaterThan { location += 1 }
        while let markerEnd = listMarkerEnd(at: location, before: end, in: source) {
            location = markerEnd
            // A task's checkbox: `[`, one character, `]`, then a space.
            if location + 3 < end, source.character(at: location) == openingBracket, source.character(at: location + 2) == closingBracket,
               isSpace(source.character(at: location + 3)) {
                location = spacesEnd(from: location + 3, before: end, in: source)
                break
            }
        }
        return location - lineRange.location
    }

    /// Where the text after the list marker at `location` starts, past its spaces; nil when there is none.
    private static func listMarkerEnd(at location: Int, before end: Int, in source: NSString) -> Int? {
        guard location < end else { return nil }
        var markerEnd = location
        if bulletMarkers.contains(source.character(at: location)) {
            markerEnd += 1
        } else {
            while markerEnd < end, digits.contains(source.character(at: markerEnd)) { markerEnd += 1 }
            guard markerEnd > location, markerEnd < end, numberDelimiters.contains(source.character(at: markerEnd)) else { return nil }
            markerEnd += 1
        }
        guard markerEnd < end, isSpace(source.character(at: markerEnd)) else { return nil }
        return spacesEnd(from: markerEnd, before: end, in: source)
    }

    private static func spacesEnd(from start: Int, before end: Int, in source: NSString) -> Int {
        var location = start
        while location < end, isSpace(source.character(at: location)) { location += 1 }
        return location
    }

    private static func isSpace(_ unit: unichar) -> Bool { unit == 0x20 || unit == 0x09 }

    private static let greaterThan = UInt16(UInt8(ascii: ">")), openingBracket = UInt16(UInt8(ascii: "[")), closingBracket = UInt16(UInt8(ascii: "]"))
    private static let bulletMarkers = Array("-*+".utf16), numberDelimiters = Array(".)".utf16)
    private static let fenceMarkers = Array("`~".utf16)
    private static let digits: ClosedRange<unichar> = 0x30...0x39
}
