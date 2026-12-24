/**
 * File: BlockHandleActions.swift
 * ------------------------------
 * Layer: UI
 * Description: What a block handle's menu offers for each kind of block, and the Markdown edit of each choice, the
 *              same on the Mac and the iPad.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import Foundation
import CoreGraphics
import GraphiteCore

/// An item of a block handle's menu (Docs/Slash-menu-and-block-handles-todo.md, sections 2 and 3).
enum BlockHandleAction: CaseIterable, Equatable {
    case heading1, heading2, heading3, body, quote, callout, task, duplicate, delete

    var title: String {
        switch self {
        case .heading1: "Heading 1"
        case .heading2: "Heading 2"
        case .heading3: "Heading 3"
        case .body: "Body"
        case .quote: "Quote"
        case .callout: "Callout"
        case .task: "Task"
        case .duplicate: "Duplicate"
        case .delete: "Delete"
        }
    }

    var systemImage: String {
        switch self {
        case .heading1, .heading2, .heading3: "number"
        case .body: "text.alignleft"
        case .quote: "text.quote"
        case .callout: "text.bubble"
        case .task: "checklist"
        case .duplicate: "plus.square.on.square"
        case .delete: "trash"
        }
    }

    /// Whether the item turns the block into another kind, listed under "Turn Into".
    var turnsIntoAnotherKind: Bool { self != .duplicate && self != .delete }

    /// The items for a block: a paragraph turns into a heading, a quote, a callout or a task; a
    /// list item into a task, a quote or a callout; a heading takes another level or becomes
    /// body text. Every block can be duplicated and deleted.
    static func actions(for kind: HandleBlock.Kind) -> [BlockHandleAction] {
        let turnInto: [BlockHandleAction]
        switch kind {
        case .paragraph: turnInto = [.heading1, .heading2, .heading3, .quote, .callout, .task]
        case .listItem: turnInto = [.task, .quote, .callout]
        case .heading(let level): turnInto = [.heading1, .heading2, .heading3].filter { action in action.headingLevel != level } + [.body]
        case .quote, .callout, .table, .code, .math, .rule: turnInto = []
        }
        return turnInto + [.duplicate, .delete]
    }

    /// The items for `block` of `text`. A paragraph in a list item turns into no heading: the heading would end the list,
    /// and the items after it would be code.
    static func actions(for block: HandleBlock, in text: NSString?) -> [BlockHandleAction] {
        let actions = actions(for: block.kind)
        guard block.kind == .paragraph, let text, NSMaxRange(block.range) <= text.length,
              BlockHandleEditing.isInListItem(block, in: text) else { return actions }
        return actions.filter { action in action.headingLevel == nil }
    }

    private var headingLevel: Int? {
        switch self {
        case .heading1: 1
        case .heading2: 2
        case .heading3: 3
        case .body, .quote, .callout, .task, .duplicate, .delete: nil
        }
    }

    /// The Markdown edit of the item on `block` of `text`; nil when it changes nothing.
    func edit(for block: HandleBlock, in text: NSString) -> MarkdownTextEdit? {
        let firstLine = NSRange(location: block.range.location, length: 0)
        switch self {
        case .heading1, .heading2, .heading3:
            return MarkdownEditing.settingHeading(level: headingLevel ?? 1, in: text, selection: firstLine)
        case .body: return ParagraphEditing.removingHeadingMarks(in: text, selection: firstLine)
        case .quote: return BlockHandleEditing.turningIntoQuote(block, in: text)
        case .callout: return BlockHandleEditing.turningIntoCallout(block, in: text)
        case .task:
            return MarkdownEditing.togglingTask(in: text, selection: BlockHandleEditing.rangeBeforeIdentifier(of: block, in: text))
                .addingNextOccurrences(in: text)
        case .duplicate: return BlockHandleEditing.duplicating(block, in: text)
        case .delete: return BlockHandleEditing.deleting(block, in: text)
        }
    }
}

/// The block a handle's menu was opened for. Another device, window or side of a split may change the note while the menu
/// is open, so the block is found again before a chosen item edits it.
struct BlockHandleMenuTarget {
    private let block: HandleBlock
    /// The block's text and the text's revision as the menu opened; nil when there was no note to read them from.
    private let opened: (blockText: String, revision: Int)?

    init(block: HandleBlock, noteState: (source: NSString, revision: Int)?) {
        self.block = block
        opened = noteState.flatMap { state in
            NSMaxRange(block.range) <= state.source.length ? (state.source.substring(with: block.range), state.revision) : nil
        }
    }

    /// Where the block is now: the one of its kind with its text nearest to where it was; nil when it was changed itself
    /// or taken out.
    func block(in state: (source: NSString, revision: Int)) -> HandleBlock? {
        guard let opened else { return nil }
        guard state.revision != opened.revision else { return block }
        return BlockHandleEditing.blocks(in: state.source as String)
            .filter { candidate in candidate.kind == block.kind && state.source.substring(with: candidate.range) == opened.blockText }
            .min { leftBlock, rightBlock in
                abs(leftBlock.range.location - block.range.location) < abs(rightBlock.range.location - block.range.location)
            }
    }
}

/// Where a dragged block goes: the place whose line is nearest the pointer's height.
enum BlockHandleDrop {
    /// The destination whose height (the top of its line, or the bottom of the note) is nearest
    /// `pointerHeight`; destinations without a laid-out line are left out.
    static func nearest(_ destinations: [Int], to pointerHeight: CGFloat,
                        heightOf: (Int) -> CGFloat?) -> (destination: Int, height: CGFloat)? {
        destinations.compactMap { destination in heightOf(destination).map { height in (destination: destination, height: height) } }
            .min { leftCandidate, rightCandidate in abs(leftCandidate.height - pointerHeight) < abs(rightCandidate.height - pointerHeight) }
    }
}
