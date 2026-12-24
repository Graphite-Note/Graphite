/**
 * File: MarkdownListRenumbering.swift
 * -----------------------------------
 * Layer: Core
 * Description: Numbered list items counted again after Tab, Shift-Tab, a moved line, a deleted item or pasted lines, as Obsidian's smart lists count them.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 24/12/2026
 */

import Foundation

extension MarkdownEditing {
    /// `edit` with the numbered lists it touched counted again, as one edit, so Undo takes
    /// both back together: Tab on `2.` of `1. 2. 3.` gives a nested `1.` and turns `3.` into
    /// `2.`, Shift-Tab gives it back, and a line moved to the top of a list takes its first
    /// number. Each numbered item touched, and the one after them, takes the number after the
    /// item above it at its level; an item that starts a nested list counts from 1, and one that
    /// started its list before the move keeps its number; the first item of a list takes the
    /// list's smallest number. A list whose first items went starts with the number it had. The
    /// siblings after a renumbered item follow. A list numbered all alike, such as every item `1.`,
    /// is left as written, and so are a list right after the edit that no item preceded, and lines
    /// of code and properties, whose numbers are part of their text.
    /// - Parameter movesItemsWithTheirText: Whether the edited lines are items with the lines of text that belong to them, as
    ///   Tab moves them: a list right below such a line is then nested in the item, not one written after a paragraph.
    static func renumberingLists(after edit: MarkdownTextEdit, in text: NSString, tabSize: Int, movesItemsWithTheirText: Bool = false) -> MarkdownTextEdit {
        guard NSMaxRange(edit.range) <= text.length else { return edit }
        var renumbering = ListRenumbering(text: text, edit: edit, tabSize: tabSize)
        if movesItemsWithTheirText { renumbering.textBeforeMove = text }
        renumbering.run()
        return renumbering.combinedEdit(of: edit, in: text)
    }

    /// Replacing `range` with `replacement`, with the numbered lists it touched counted again,
    /// as Obsidian's smart lists count them after every change: a deleted item's followers
    /// move up a number, and pasted items take the numbers of their place; a list pasted on its
    /// own, with no list right above or below, keeps its numbers. Only an edit that
    /// adds or removes a line break can change a list's numbers; nil for any other, and when
    /// the numbers stay as they are, so the text view makes the plain edit itself.
    public static func renumberingLists(replacing range: NSRange, with replacement: String, in text: NSString, tabSize: Int) -> MarkdownTextEdit? {
        guard NSMaxRange(range) <= text.length else { return nil }
        let changesLines = replacement.contains(where: \.isNewline) || text.substring(with: range).contains(where: \.isNewline)
        guard changesLines else { return nil }
        let plainEdit = MarkdownTextEdit(range: range, replacement: replacement,
                                         selectionAfter: NSRange(location: range.location + replacement.utf16.count, length: 0))
        var renumbering = ListRenumbering(text: text, edit: plainEdit, tabSize: tabSize)
        guard renumbering.touchesAList else { return nil }
        renumbering.run()
        let renumbered = renumbering.combinedEdit(of: plainEdit, in: text)
        return renumbered == plainEdit ? nil : renumbered
    }
}

extension MarkdownEditing {
    /// `renumberingLists(after:in:tabSize:)` for an edit that puts lines beside a list or takes them from it; an edit with
    /// no list around it keeps the numbers of its own lines.
    static func renumberingListsBeside(_ edit: MarkdownTextEdit, in text: NSString, tabSize: Int) -> MarkdownTextEdit {
        var renumbering = ListRenumbering(text: text, edit: edit, tabSize: tabSize)
        guard renumbering.touchesAList else { return edit }
        renumbering.run()
        return renumbering.combinedEdit(of: edit, in: text)
    }

    /// `text`, which was already changed at `places`, with the numbered lists there counted again, and `selection` where it
    /// then is. Lists elsewhere, also between two places, keep their numbers.
    static func countingLists(at places: [ListCountingPlace], in text: NSString, selection: NSRange, tabSize: Int) -> (text: NSString, selection: NSRange) {
        var countedText = text, selection = selection
        var ranges = places.map(\.range)
        for (index, place) in places.enumerated() {
            let unchanged = MarkdownTextEdit(range: ranges[index], replacement: countedText.substring(with: ranges[index]), selectionAfter: selection)
            var renumbering = ListRenumbering(text: countedText, edit: unchanged, tabSize: tabSize)
            guard renumbering.touchesAList else { continue }
            if place.countsItemBelow { renumbering.takeInItemBelow() }
            renumbering.holdsMovedItems = place.countsItemBelow || place.holdsMovedItems
            renumbering.listStartBefore = place.listStart
            renumbering.otherPlaces = ranges
            renumbering.run()
            countedText = renumbering.working
            selection = NSRange(location: renumbering.selectionStart, length: max(0, renumbering.selectionEnd - renumbering.selectionStart))
            ranges = renumbering.otherPlaces
        }
        return (countedText, selection)
    }

    /// The number that the list of the item below `range` started with, when its first items are in `range`; nil otherwise.
    static func listStart(losingItemsIn range: NSRange, of text: NSString, tabSize: Int) -> Int? {
        ListRenumbering(text: text, edit: MarkdownTextEdit(range: range, replacement: "", selectionAfter: NSRange(location: range.location, length: 0)),
                        tabSize: tabSize).listStartBefore
    }

    /// One edit that turns `text` into `editedText`: the part between what they share at the start, up to `prefixLimit`, and
    /// at the end. It never cuts an emoji in two.
    static func edit(turning text: NSString, into editedText: NSString, prefixLimit: Int, selectionAfter: NSRange) -> MarkdownTextEdit {
        let sharedLength = min(text.length, editedText.length)
        var prefix = 0
        while prefix < min(sharedLength, prefixLimit), text.character(at: prefix) == editedText.character(at: prefix) { prefix += 1 }
        if prefix > 0, UTF16.isLeadSurrogate(text.character(at: prefix - 1)) { prefix -= 1 }
        var suffix = 0
        while suffix < sharedLength - prefix,
              text.character(at: text.length - 1 - suffix) == editedText.character(at: editedText.length - 1 - suffix) { suffix += 1 }
        if suffix > 0, UTF16.isTrailSurrogate(text.character(at: text.length - suffix)) { suffix -= 1 }
        return MarkdownTextEdit(range: NSRange(location: prefix, length: text.length - prefix - suffix),
                                replacement: editedText.substring(with: NSRange(location: prefix, length: editedText.length - prefix - suffix)),
                                selectionAfter: selectionAfter)
    }
}

/// A place of a changed text whose numbered list is to be counted again.
struct ListCountingPlace {
    /// What was written there; empty where text was taken out.
    var range: NSRange
    /// Whether the item below may start its list and then take the list's smallest number: where an item was moved from,
    /// so a list whose first item went further down still starts with that item's number.
    var countsItemBelow = false
    /// The number the list of the item below started with, when its first items were moved from there.
    var listStart: Int?
    /// Whether whole items were put there: right under a line of text Markdown starts a list only at 1, so they do too.
    var holdsMovedItems = false
}

extension MarkdownListSyntax.ListLine {
    var quoteDepth: Int { quotePrefix.filter { character in character == ">" }.count }
}

/// One pass of `MarkdownEditing.renumberingLists(after:in:tabSize:)` over the edited text.
private struct ListRenumbering {
    let working: NSMutableString
    let tabSize: Int
    /// The edited lines, in the working text, which move as numbers change length.
    var regionStart: Int
    var regionEnd: Int
    var selectionStart: Int
    var selectionEnd: Int
    var hasChanged = false
    /// Other places in the text, which move with it.
    var otherPlaces: [NSRange] = []
    /// The text before items moved in or out with their text, which has the same lines; nil for any other edit. Text among
    /// the moved lines belongs to the item above it, also where it is no more indented than a list below it.
    var textBeforeMove: NSString?
    /// Whether the edited lines are items moved there, or the item below the ones moved away, which were in a list.
    var holdsMovedItems = false
    /// The number the list below the edited lines started with before its first items went; nil when it lost none of them.
    var listStartBefore: Int?
    /// The text before the edit, whose lines below it are the same.
    private let textBeforeEdit: NSString
    /// Where the line being counted starts in `textBeforeMove`.
    private var lineStartBeforeMove = 0
    /// Items whose number is known to stay, each by its distance from the text's end, which a change above it leaves as
    /// it is: without them every item of a pasted list read the whole list again.
    private var settledItems: Set<Int> = []
    /// Tells code from list items; started at the first numbered item, as most edits touch none.
    private var codeTracker: CodeFenceTracker?
    /// Where the note's properties end, found with the tracker's start.
    private var propertiesEnd = 0

    init(text: NSString, edit: MarkdownTextEdit, tabSize: Int) {
        working = NSMutableString(string: text)
        working.replaceCharacters(in: edit.range, with: edit.replacement)
        self.tabSize = tabSize
        textBeforeEdit = text
        regionStart = working.lineRange(for: NSRange(location: min(edit.range.location, working.length), length: 0)).location
        regionEnd = edit.range.location + edit.replacement.utf16.count
        selectionStart = edit.selectionAfter.location
        selectionEnd = NSMaxRange(edit.selectionAfter)
        listStartBefore = listStart(losingItemsIn: edit.range)
    }

    /// The first number of the list of the first line with text below `range` of the text before the edit, when that is a
    /// numbered item and the list's first item is in `range`.
    private func listStart(losingItemsIn range: NSRange) -> Int? {
        guard range.length > 0 else { return nil }
        var location = NSMaxRange(range)
        let lastLine = textBeforeEdit.lineRange(for: NSRange(location: location, length: 0))
        if lastLine.location < location { location = NSMaxRange(lastLine) }
        while location < textBeforeEdit.length {
            let lineRange = textBeforeEdit.lineRange(for: NSRange(location: location, length: 0))
            guard let line = MarkdownEditing.lineContents(in: textBeforeEdit, range: lineRange).first?.content,
                  !MarkdownEditing.isBlankLine(line, inQuoteOfDepth: nil) else {
                location = NSMaxRange(lineRange)
                continue
            }
            guard let item = numberedItem(atLineStart: location, in: textBeforeEdit) else { return nil }
            let width = MarkdownEditing.indentationWidth(item.indentation, tabSize: tabSize)
            guard let first = precedingSiblings(before: location, item: item, width: width, in: textBeforeEdit).last,
                  first.lineStart >= range.location else { return nil }
            return first.number
        }
        return nil
    }

    /// Whether the closest line with text above or below the edited lines is part of a list.
    var touchesAList: Bool {
        func isInAList(_ lineRange: NSRange) -> Bool? {
            guard let line = MarkdownEditing.lineContents(in: working, range: lineRange).first?.content,
                  !MarkdownEditing.isBlankLine(line, inQuoteOfDepth: nil) else { return nil }
            // An indented line may continue an item.
            return MarkdownListSyntax.listLine(line)?.isListItem == true || isIndentedText(line)
        }
        var above = regionStart
        while above > 0 {
            let lineRange = working.lineRange(for: NSRange(location: above - 1, length: 0))
            above = lineRange.location
            guard let isListAbove = isInAList(lineRange) else { continue }
            if isListAbove { return true }
            break
        }
        // A line the edit ends inside of is one of the edited lines.
        var below = regionEnd
        if below > regionStart, below < working.length {
            let lastLine = working.lineRange(for: NSRange(location: below, length: 0))
            if lastLine.location < below { below = NSMaxRange(lastLine) }
        }
        while below < working.length {
            let lineRange = working.lineRange(for: NSRange(location: below, length: 0))
            below = NSMaxRange(lineRange)
            if let isListBelow = isInAList(lineRange) { return isListBelow }
        }
        return false
    }

    /// Counts the first line with text after the edited ones as one of them.
    mutating func takeInItemBelow() {
        var location = regionEnd
        if location > regionStart, location < working.length {
            let lastLine = working.lineRange(for: NSRange(location: location, length: 0))
            // The edit ends inside of a line, which is one of the edited lines.
            if lastLine.location < location { location = NSMaxRange(lastLine) }
        }
        while location < working.length {
            let lineRange = working.lineRange(for: NSRange(location: location, length: 0))
            location = NSMaxRange(lineRange)
            let line = MarkdownEditing.lineContents(in: working, range: lineRange).first?.content ?? ""
            guard MarkdownEditing.isBlankLine(line, inQuoteOfDepth: nil) else {
                regionEnd = location
                return
            }
        }
    }

    /// The most lines of text looked through for the item below them, so Return in long indented code stays quick.
    private static let maximumFurtherLines = 100

    /// Renumbers the items of the edited lines and the first item after them.
    mutating func run() {
        var location = regionStart
        lineStartBeforeMove = regionStart
        var furtherLineCount = 0
        while location < working.length {
            let line = MarkdownEditing.lineContents(in: working, range: working.lineRange(for: NSRange(location: location, length: 0))).first?.content ?? ""
            let isNumberedItem = numberedItem(atLineStart: location) != nil
            if codeTracker == nil, isNumberedItem { startTrackingCode(before: location) }
            let isCode = location < propertiesEnd || codeTracker?.isCodeLine(quotedLine: line) == true
            // The first line with text after the edit may have lost or gained an item above; it is the last one read, but for
            // more lines of an item, below which the next item stands.
            let isAfterEdit = location >= regionEnd && !MarkdownEditing.isBlankLine(line, inQuoteOfDepth: nil)
            if isNumberedItem, !isCode, !settledItems.contains(working.length - location) { renumberItem(atLineStart: location, isAfterEdit: isAfterEdit) }
            if isAfterEdit {
                furtherLineCount += 1
                if furtherLineCount > Self.maximumFurtherLines || !isIndentedText(line) { break }
            }
            location = NSMaxRange(working.lineRange(for: NSRange(location: location, length: 0)))
            if let textBeforeMove, lineStartBeforeMove < textBeforeMove.length {
                lineStartBeforeMove = NSMaxRange(textBeforeMove.lineRange(for: NSRange(location: lineStartBeforeMove, length: 0)))
            }
        }
    }

    /// Whether the line is indented text, no list item: another line of the item above it, or code.
    private func isIndentedText(_ line: String) -> Bool {
        let parsed = MarkdownListSyntax.listLine(line)
        return parsed?.isListItem != true && leadingWidth(of: line, after: parsed?.quotePrefix ?? "") > 0
    }

    /// Reads the lines from the properties' end to `lineStart` for the fences they open.
    private mutating func startTrackingCode(before lineStart: Int) {
        propertiesEnd = FrontmatterLocator.length(in: working)
        codeTracker = FormulaFences.codeTracker(atEndOf: working.substring(to: lineStart), from: propertiesEnd)
    }

    /// The numbered item at `lineStart` takes its number, and its following siblings theirs.
    private mutating func renumberItem(atLineStart lineStart: Int, isAfterEdit: Bool) {
        guard let item = numberedItem(atLineStart: lineStart),
              let expected = expectedNumber(of: item, atLineStart: lineStart, isAfterEdit: isAfterEdit) else { return }
        setNumber(expected, of: item, atLineStart: lineStart)
        var countedItems: [Int] = []
        defer { settledItems.formUnion(countedItems.map { countedItem in working.length - countedItem }) }
        var previousNumber = expected
        var location = NSMaxRange(working.lineRange(for: NSRange(location: lineStart, length: 0)))
        let width = MarkdownEditing.indentationWidth(item.indentation, tabSize: tabSize)
        while location < working.length {
            let lineRange = working.lineRange(for: NSRange(location: location, length: 0))
            guard let line = MarkdownEditing.lineContents(in: working, range: lineRange).first?.content else { break }
            location = NSMaxRange(lineRange)
            let place = placeInList(of: line, besideItem: item, width: width)
            if case .insideAnItem = place { continue }
            guard case .sibling(let sibling, _) = place else { break }
            setNumber(previousNumber + 1, of: sibling, atLineStart: lineRange.location)
            countedItems.append(lineRange.location)
            location = NSMaxRange(working.lineRange(for: NSRange(location: lineRange.location, length: 0)))
            previousNumber += 1
        }
    }

    /// What a line is to a list, for an item of the list.
    private enum PlaceInList {
        /// A blank line, a further line or a nested item of an item of the list.
        case insideAnItem
        case sibling(MarkdownListSyntax.ListLine, number: Int)
        /// An item less indented, which holds the list.
        case holdingItem
        /// Text, or a list of another kind, after which the list is over.
        case outside
    }

    private func placeInList(of line: String, besideItem item: MarkdownListSyntax.ListLine, width: Int) -> PlaceInList {
        if MarkdownEditing.isBlankLine(line, inQuoteOfDepth: item.quoteDepth) { return .insideAnItem }
        let parsed = MarkdownListSyntax.listLine(line)
        guard (parsed?.quotePrefix ?? "") == item.quotePrefix else {
            return MarkdownEditing.isInItem(line, indentedBy: width, quotePrefix: item.quotePrefix, tabSize: tabSize) ? .insideAnItem : .outside
        }
        guard let parsed, parsed.isListItem else { return leadingWidth(of: line, after: item.quotePrefix) > width ? .insideAnItem : .outside }
        let lineWidth = MarkdownEditing.indentationWidth(parsed.indentation, tabSize: tabSize)
        guard lineWidth == width else { return lineWidth > width ? .insideAnItem : .holdingItem }
        guard let number = parsed.orderedNumber, parsed.marker.last == item.marker.last else { return .outside }
        return .sibling(parsed, number: number)
    }

    /// The number the item should have; nil to leave the item and its list as written.
    private mutating func expectedNumber(of item: MarkdownListSyntax.ListLine, atLineStart lineStart: Int, isAfterEdit: Bool) -> Int? {
        guard let current = item.orderedNumber else { return nil }
        // It is the number of the first item left, not of a list nested in it.
        let listStartBefore = listStartBefore
        defer { self.listStartBefore = nil }
        let width = MarkdownEditing.indentationWidth(item.indentation, tabSize: tabSize)
        if let above = MarkdownEditing.orderedNumber(ofItemAbove: lineStart, quotePrefix: item.quotePrefix, indentationWidth: width,
                                                     in: working, tabSize: tabSize) {
            // `1. 1. 1.` is numbered alike on purpose; `1. 1. 2.`, after Shift-Tab, is not.
            let following = followingSiblings(after: lineStart, item: item, width: width)
            let levelNumbers = precedingSiblings(before: lineStart, item: item, width: width, in: working).map(\.number) + [current] + following.map(\.number)
            let isNumberedAlike = levelNumbers.count >= 3 && Set(levelNumbers).count == 1
            guard isNumberedAlike else { return above + 1 }
            settledItems.formUnion(following.map { sibling in working.length - sibling.lineStart })
            return nil
        }
        if textBeforeMove == nil, let listStartBefore {
            let start = isRightUnderText(item, atLineStart: lineStart, width: width) ? 1 : listStartBefore
            let following = followingSiblings(after: lineStart, item: item, width: width)
            guard start == current, isAfterEdit || Set(following.map(\.number)) == [current] else { return start }
            settledItems.formUnion(following.map { sibling in working.length - sibling.lineStart })
            return nil
        }
        if hasParentItem(above: lineStart, item: item, width: width) { return firstNumberOfNestedList(from: current, isAfterEdit: isAfterEdit) }
        // Markdown starts a list right under a line of text only at 1; any other number there goes on with that text.
        if current != 1, holdsMovedItems || (isAfterEdit && hadNumberedItemAbove(item, atLineStart: lineStart, width: width)),
           isRightUnderText(item, atLineStart: lineStart, width: width) { return 1 }
        // The list below the edited lines starts here, as it did before.
        if isAfterEdit { return nil }
        let numbers = [current] + followingSiblings(after: lineStart, item: item, width: width).map(\.number)
        guard numbers.count > 1, Set(numbers).count > 1 else { return nil }
        return numbers.min()
    }

    /// The number for the item that starts a nested list, now `current`; nil to leave it and the items after it. A list
    /// that starts at 5 still does when it moves whole, or when its first item moved out from above the others.
    private func firstNumberOfNestedList(from current: Int, isAfterEdit: Bool) -> Int? {
        var first = 1
        if let textBeforeMove, let itemBefore = numberedItem(atLineStart: lineStartBeforeMove, in: textBeforeMove) {
            let width = MarkdownEditing.indentationWidth(itemBefore.indentation, tabSize: tabSize)
            guard let firstBefore = precedingSiblings(before: lineStartBeforeMove, item: itemBefore, width: width, in: textBeforeMove).last?.number
            else { return nil }
            if isAfterEdit { first = firstBefore }
        }
        return isAfterEdit && first == current ? nil : first
    }

    /// Whether the item, which stands below the edited lines, had one above it in its list before the edit.
    private func hadNumberedItemAbove(_ item: MarkdownListSyntax.ListLine, atLineStart lineStart: Int, width: Int) -> Bool {
        // Only text above the item has changed, so it stands as far from the end as before.
        let lineStartBefore = textBeforeEdit.length - (working.length - lineStart)
        return lineStartBefore >= 0 && !precedingSiblings(before: lineStartBefore, item: item, width: width, in: textBeforeEdit).isEmpty
    }

    /// Whether the line right above the item is text the item's line would go on with if it started no list.
    private func isRightUnderText(_ item: MarkdownListSyntax.ListLine, atLineStart lineStart: Int, width: Int) -> Bool {
        guard lineStart > 0, let lineAbove = MarkdownEditing.lineContents(in: working, range: working.lineRange(for: NSRange(location: lineStart - 1, length: 0))).first?.content,
              (MarkdownListSyntax.listLine(lineAbove)?.quotePrefix ?? "") == item.quotePrefix else { return false }
        return leadingWidth(of: lineAbove, after: item.quotePrefix) <= width
            && MarkdownHeadingSyntax.isParagraphText(lineAbove.dropFirst(item.quotePrefix.count).trimmingCharacters(in: .whitespaces))
    }

    /// Whether a list item less indented than `width` holds the item: it then starts a nested list.
    private func hasParentItem(above lineStart: Int, item: MarkdownListSyntax.ListLine, width: Int) -> Bool {
        var location = lineStart
        while location > 0 {
            let lineRange = working.lineRange(for: NSRange(location: location - 1, length: 0))
            location = lineRange.location
            guard let line = MarkdownEditing.lineContents(in: working, range: lineRange).first?.content else { return false }
            switch placeInList(of: line, besideItem: item, width: width) {
            case .insideAnItem: continue
            case .holdingItem: return true
            case .sibling: return false
            case .outside:
                let isMovedText = textBeforeMove != nil && location >= regionStart && location < regionEnd
                    && isIndentedText(line) && (MarkdownListSyntax.listLine(line)?.quotePrefix ?? "") == item.quotePrefix
                guard isMovedText else { return false }
            }
        }
        return false
    }

    /// The items before the one at `lineStart` of `text` at its level, the nearest first, up to the list's start or the
    /// item holding them.
    private func precedingSiblings(before lineStart: Int, item: MarkdownListSyntax.ListLine, width: Int, in text: NSString) -> [(number: Int, lineStart: Int)] {
        var siblings: [(number: Int, lineStart: Int)] = []
        var location = lineStart
        while location > 0 {
            let lineRange = text.lineRange(for: NSRange(location: location - 1, length: 0))
            location = lineRange.location
            guard let line = MarkdownEditing.lineContents(in: text, range: lineRange).first?.content else { break }
            let place = placeInList(of: line, besideItem: item, width: width)
            if case .insideAnItem = place { continue }
            guard case .sibling(_, let number) = place else { break }
            siblings.append((number, lineRange.location))
        }
        return siblings
    }

    /// The items after the one at `lineStart` at its level, up to the list's end.
    private func followingSiblings(after lineStart: Int, item: MarkdownListSyntax.ListLine, width: Int) -> [(number: Int, lineStart: Int)] {
        var siblings: [(number: Int, lineStart: Int)] = []
        var location = NSMaxRange(working.lineRange(for: NSRange(location: lineStart, length: 0)))
        while location < working.length {
            let lineRange = working.lineRange(for: NSRange(location: location, length: 0))
            guard let line = MarkdownEditing.lineContents(in: working, range: lineRange).first?.content else { break }
            location = NSMaxRange(lineRange)
            let place = placeInList(of: line, besideItem: item, width: width)
            if case .insideAnItem = place { continue }
            guard case .sibling(_, let number) = place else { break }
            siblings.append((number, lineRange.location))
        }
        return siblings
    }

    private func numberedItem(atLineStart lineStart: Int) -> MarkdownListSyntax.ListLine? { numberedItem(atLineStart: lineStart, in: working) }

    private func numberedItem(atLineStart lineStart: Int, in text: NSString) -> MarkdownListSyntax.ListLine? {
        let lineRange = text.lineRange(for: NSRange(location: lineStart, length: 0))
        guard let line = MarkdownEditing.lineContents(in: text, range: lineRange).first?.content,
              let parsed = MarkdownListSyntax.listLine(line), parsed.isListItem, parsed.orderedNumber != nil else { return nil }
        return parsed
    }

    private func leadingWidth(of line: String, after quotePrefix: String) -> Int {
        let afterQuote = line.hasPrefix(quotePrefix) ? String(line.dropFirst(quotePrefix.count)) : line
        return MarkdownEditing.indentationWidth(String(afterQuote.prefix { character in character == " " || character == "\t" }), tabSize: tabSize)
    }

    /// Writes `number` into the item's marker, moving the selection and the edited lines'
    /// end with the text when the number's length changes.
    private mutating func setNumber(_ number: Int, of item: MarkdownListSyntax.ListLine, atLineStart lineStart: Int) {
        // Past nine digits a number is no list marker, and the line would be no item any more.
        guard number != item.orderedNumber, number <= 999_999_999, let delimiter = item.marker.last else { return }
        let markerRange = NSRange(location: lineStart + (item.quotePrefix + item.indentation).utf16.count, length: item.marker.utf16.count)
        let marker = String(number) + String(delimiter)
        let lengthChange = marker.utf16.count - markerRange.length
        if lengthChange > 0,
           let (places, columns) = ListItemLinesLeftOut.placesToIndent(ofItem: item, atLineStart: lineStart, byNewMarker: marker, in: working) {
            for place in places.reversed() {
                working.insert(String(repeating: " ", count: columns), at: place)
                movePlaces { movedPlace in movedPlace >= place ? movedPlace + columns : movedPlace }
            }
        }
        working.replaceCharacters(in: markerRange, with: marker)
        // A place inside the old number stays inside the new one: moved by the whole change it left the text of a note
        // that starts with the item.
        movePlaces { place in
            place >= NSMaxRange(markerRange) ? place + lengthChange : min(place, markerRange.location + marker.utf16.count)
        }
        hasChanged = true
    }

    /// Moves what is remembered of the text along with a change of it.
    private mutating func movePlaces(_ moved: (Int) -> Int) {
        selectionStart = moved(selectionStart)
        selectionEnd = moved(selectionEnd)
        regionEnd = moved(regionEnd)
        otherPlaces = otherPlaces.map { place in
            let start = moved(place.location)
            return NSRange(location: start, length: max(0, moved(NSMaxRange(place)) - start))
        }
    }

    /// One edit from the original text to the renumbered one: the part between what they
    /// share at the start and at the end.
    func combinedEdit(of edit: MarkdownTextEdit, in text: NSString) -> MarkdownTextEdit {
        guard hasChanged else { return edit }
        return MarkdownEditing.edit(turning: text, into: working, prefixLimit: regionStart,
                                    selectionAfter: NSRange(location: selectionStart, length: max(0, selectionEnd - selectionStart)))
    }
}
