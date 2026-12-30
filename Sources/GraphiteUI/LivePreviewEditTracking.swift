/**
 * File: LivePreviewEditTracking.swift
 * -----------------------------------
 * Layer: UI
 * Description: What Live Preview must restyle and scan again after an edit, and moving blocks past it.
 *
 * Authors: Bahey Shalash, felixchvl
 * Version: 0.27
 * Date: 30/12/2026
 */

import Foundation
import GraphiteCore

/// A change to a note's characters as `NSTextStorage` reports it once the change is
/// processed: `editedRange` holds the new text, in the text after the change.
struct CharacterEdit: Equatable {
    var editedRange: NSRange
    var changeInLength: Int

    /// The range the edit replaced, in the text before it.
    var replacedRange: NSRange {
        NSRange(location: editedRange.location, length: max(0, editedRange.length - changeInLength))
    }

    /// Whether the edit can have put another table where `table` was, or have moved it by more than its own change in length:
    /// it reaches past one of the table's ends, or put a blank line in it, as a second table put above it does, which is
    /// reported from the first character in which the two differ.
    func canMoveOtherTables(to table: NSRange, in source: NSString) -> Bool {
        let replacedRange = replacedRange
        guard replacedRange.location < NSMaxRange(table),
              NSMaxRange(replacedRange) > table.location || replacedRange.location == table.location else { return false }
        if replacedRange.location < table.location || NSMaxRange(replacedRange) > NSMaxRange(table) { return true }
        guard editedRange.length > 1, NSMaxRange(editedRange) <= source.length else { return false }
        return source.range(of: "\\n[ \\t]*\\r?\\n", options: .regularExpression, range: editedRange).location != NSNotFound
    }

    /// One edit covering this edit and a later one. Text outside the combined edited range
    /// is the same as the text outside its replaced range before both edits.
    /// The same edit without the characters it left as they were. The text storage can report
    /// a whole line as edited when one character was typed (the line's attributes were set in
    /// the same edit); blocks and folds move across the narrow edit instead of being found again.
    func narrowed(before sourceBeforeEdit: NSString, after source: NSString) -> CharacterEdit {
        var replaced = replacedRange, inserted = editedRange
        guard NSMaxRange(replaced) <= sourceBeforeEdit.length, NSMaxRange(inserted) <= source.length else { return self }
        while replaced.length > 0, inserted.length > 0, sourceBeforeEdit.character(at: replaced.location) == source.character(at: inserted.location) {
            replaced.location += 1; replaced.length -= 1; inserted.location += 1; inserted.length -= 1
        }
        while replaced.length > 0, inserted.length > 0,
              sourceBeforeEdit.character(at: NSMaxRange(replaced) - 1) == source.character(at: NSMaxRange(inserted) - 1) {
            replaced.length -= 1; inserted.length -= 1
        }
        return CharacterEdit(editedRange: inserted, changeInLength: changeInLength)
    }

    func followed(by laterEdit: CharacterEdit) -> CharacterEdit {
        let movedRange = TextRangeMapping.coveringRange(editedRange, through: laterEdit)
        return CharacterEdit(editedRange: NSUnionRange(movedRange, laterEdit.editedRange), changeInLength: changeInLength + laterEdit.changeInLength)
    }
}

/// Where ranges computed for earlier text lie after an edit.
enum TextRangeMapping {
    /// For ranges whose styling must follow the text, such as rendered blocks and revealed
    /// lines: unchanged before the edit, shifted after it, and widened to cover the new text
    /// when the edit touches them, so restyling the range also restyles what changed.
    static func coveringRange(_ range: NSRange, through edit: CharacterEdit) -> NSRange {
        let replacedRange = edit.replacedRange
        if NSMaxRange(range) <= replacedRange.location { return range }
        if range.location >= NSMaxRange(replacedRange) { return range.shifted(by: edit.changeInLength) }
        let location = min(range.location, edit.editedRange.location)
        let end = max(NSMaxRange(range) + edit.changeInLength, NSMaxRange(edit.editedRange))
        return NSRange(location: location, length: end - location)
    }

    /// For where something asked for earlier should still be inserted, such as a pasted
    /// image that finished saving. Text typed at the same place stays after it, as if the
    /// insertion had been immediate; a selection the edit changed collapses to after the
    /// new text, so a second dropped item lands after the first instead of inside it.
    static func insertionTarget(_ range: NSRange, through edit: CharacterEdit) -> NSRange {
        let replacedRange = edit.replacedRange
        let isTypingAtSameLocation = range.length == 0 && replacedRange.length == 0 && replacedRange.location == range.location
        if NSMaxRange(replacedRange) <= range.location && !isTypingAtSameLocation { return range.shifted(by: edit.changeInLength) }
        if NSMaxRange(range) <= replacedRange.location { return range }
        return NSRange(location: NSMaxRange(edit.editedRange), length: 0)
    }

    /// For a range an edit was computed to replace, such as a completion's query: nil when
    /// the later edit changed text inside it, because replacing it now would overwrite what
    /// was typed there.
    static func replacedRange(_ range: NSRange, through edit: CharacterEdit) -> NSRange? {
        let replacedRange = edit.replacedRange
        if NSMaxRange(range) <= replacedRange.location { return range }
        if NSMaxRange(replacedRange) <= range.location { return range.shifted(by: edit.changeInLength) }
        return nil
    }
}

/// The note's recent character edits, numbered, so a range captured before asynchronous
/// work (saving an attachment, finding a completion's edits) can be moved past the edits
/// made while that work ran.
struct CharacterEditHistory {
    /// Increases with every character edit.
    private(set) var revision = 0
    private var recentEdits: [CharacterEdit] = []
    /// Edits kept for mapping; a range older than this many edits is no longer mapped.
    static let rememberedEditCount = 512

    mutating func record(_ edit: CharacterEdit) {
        revision += 1
        recentEdits.append(edit)
        // Trimmed in batches, so recording stays constant time on average.
        if recentEdits.count > 2 * Self.rememberedEditCount { recentEdits.removeFirst(recentEdits.count - Self.rememberedEditCount) }
    }

    /// The edits made after `earlierRevision`, oldest first; nil when some are forgotten.
    private func edits(since earlierRevision: Int) -> ArraySlice<CharacterEdit>? {
        let editCount = revision - earlierRevision
        guard editCount >= 0, editCount <= recentEdits.count else { return nil }
        return recentEdits.suffix(editCount)
    }

    /// Where an insertion requested at `earlierRevision` goes now; nil when it cannot be told.
    func insertionTarget(_ range: NSRange, requestedAt earlierRevision: Int) -> NSRange? {
        edits(since: earlierRevision)?.reduce(range) { movedRange, edit in TextRangeMapping.insertionTarget(movedRange, through: edit) }
    }

    /// Where a range to replace, computed at `earlierRevision`, is now; nil when later edits
    /// changed text inside it or when it cannot be told.
    func replacedRange(_ range: NSRange, computedAt earlierRevision: Int) -> NSRange? {
        guard let laterEdits = edits(since: earlierRevision) else { return nil }
        var movedRange = range
        for edit in laterEdits {
            guard let nextRange = TextRangeMapping.replacedRange(movedRange, through: edit) else { return nil }
            movedRange = nextRange
        }
        return movedRange
    }
}

/// Where pasted or dropped content should go: the range chosen when it arrived, and the
/// text revision of that moment.
struct InsertionRequest: Equatable {
    let range: NSRange
    let revision: Int

    /// The same request with its place kept below the note's properties, where the block for it is prepared
    /// (`MarkdownSession.insertBlock`). Files let go on the title asked for the note's start, no block answered
    /// their requests, and each went above the one before.
    func belowProperties(of source: NSString) -> InsertionRequest {
        let start = max(range.location, FrontmatterLocator.length(in: source))
        guard start != range.location else { return self }
        return InsertionRequest(range: NSRange(location: start, length: max(NSMaxRange(range) - start, 0)), revision: revision)
    }
}

/// Pastes and drops whose content is still loading or saving, oldest first. The pane
/// prepares each insertion for the range it was given; the insertion goes where its
/// request points now, and the other items of the same paste or drop follow it in order.
struct PendingInsertionRequests {
    struct PendingRequest {
        /// The range and revision the paste or drop asked for; the prepared insertion
        /// carries this range.
        let requested: InsertionRequest
        /// Where the item goes, measured at the revision it holds.
        fileprivate(set) var target: InsertionRequest

        /// Where the item goes in the text now; nil when it cannot be told.
        func currentTarget(in history: CharacterEditHistory) -> NSRange? {
            history.insertionTarget(target.range, requestedAt: target.revision)
        }
    }

    private var requests: [PendingRequest] = []
    /// A save that failed never inserts; its request is dropped with the oldest ones.
    static let maximumCount = 32

    var count: Int { requests.count }

    mutating func remember(_ request: InsertionRequest) {
        requests.append(PendingRequest(requested: request, target: request))
        if requests.count > Self.maximumCount { requests.removeFirst() }
    }

    /// Takes out the oldest request an insertion prepared for `preparedRange` answers.
    /// The pane can move a range past the note's changes itself before it inserts
    /// (`WorkspaceModel.insertionRange`); given `history`, a request whose place now is
    /// `preparedRange` answers too, so it does not wait on to capture a later insertion.
    mutating func take(preparedFor preparedRange: NSRange, in history: CharacterEditHistory? = nil) -> PendingRequest? {
        let requestIndex = requests.firstIndex { pendingRequest in pendingRequest.requested.range == preparedRange }
            ?? history.flatMap { history in requests.firstIndex { pendingRequest in pendingRequest.currentTarget(in: history) == preparedRange } }
        guard let requestIndex else { return nil }
        return requests.remove(at: requestIndex)
    }

    /// Places the items still waiting from the same paste or drop as `insertedRequest`
    /// right after its inserted text, which ends at `insertedEnd` at `revision`. Without
    /// this, an item dropped at a point would go before the one inserted there first.
    mutating func placeRemainingItems(of insertedRequest: PendingRequest, after insertedEnd: Int, at revision: Int) {
        for requestIndex in requests.indices where requests[requestIndex].requested == insertedRequest.requested {
            requests[requestIndex].target = InsertionRequest(range: NSRange(location: insertedEnd, length: 0), revision: revision)
        }
    }
}

/// A block insertion, such as an embed, prepared for one place and made at another
/// because the note changed while its content loaded or saved.
enum MovedBlockInsertion {
    /// The text and range for putting `preparedText`'s block at `movedRange` of `source`,
    /// with the line breaks that place needs. As when it was prepared, the frontmatter is
    /// never split.
    static func insertion(of preparedText: String, movedTo movedRange: NSRange, in source: NSString) -> (text: String, range: NSRange) {
        let location = max(min(movedRange.location, source.length), FrontmatterLocator.length(in: source))
        let endLocation = max(min(NSMaxRange(movedRange), source.length), location)
        let range = NSRange(location: location, length: endLocation - location)
        let block = preparedText.trimmingCharacters(in: .newlines)
        return (MarkdownBlockInsertion.text(inserting: block, into: source, replacing: range), range)
    }
}

/// Identifies a rendered block across edits elsewhere in the note: its kind, its source,
/// and which occurrence of that source it is. The hash is computed once, because layout
/// passes and scrolling look keys up for every block, and a block's source can be long.
struct LivePreviewBlockKey: Hashable {
    private let identity: String
    private let precomputedHash: Int

    private init(identity: String) {
        self.identity = identity
        precomputedHash = identity.hashValue
    }

    static func == (leftKey: LivePreviewBlockKey, rightKey: LivePreviewBlockKey) -> Bool {
        leftKey.precomputedHash == rightKey.precomputedHash && leftKey.identity == rightKey.identity
    }

    func hash(into hasher: inout Hasher) { hasher.combine(precomputedHash) }

    /// Keys for blocks in note order.
    static func keys(for blocks: [LivePreviewBlock]) -> [LivePreviewBlockKey] {
        var occurrences: [String: Int] = [:]
        return blocks.map { block in
            // The lines as the note has them: a view kept for a table whose comment changed would write the old comment back.
            // The macros of the formulas before it are drawn in it, and change its height.
            let macrosIdentity = block.formulaMacrosSignature.isEmpty ? "" : block.formulaMacrosSignature + "|"
            let baseIdentity = kindName(of: block.kind) + "|" + macrosIdentity + block.sourceLines
            let occurrence = occurrences[baseIdentity, default: 0]
            occurrences[baseIdentity] = occurrence + 1
            return LivePreviewBlockKey(identity: baseIdentity + "|" + String(occurrence))
        }
    }

    /// A name per kind. An embed's and a base's details are in the block's source already.
    private static func kindName(of kind: LivePreviewBlock.Kind) -> String {
        switch kind {
        case .frontmatter: "frontmatter"
        case .table: "table"
        case .mathBlock: "math"
        case .embed: "embed"
        case .imageLine: "image-line"
        case .baseDefinition: "base"
        case .horizontalRule: "rule"
        case .callout: "callout"
        case .pluginCodeBlock(let language): "plugin-" + language
        case .mermaidDiagram: "mermaid"
        case .webFrame: "web-frame"
        case .htmlTable: "html-table"
        }
    }
}

/// A rendered block where it is now. `block.range` is where the scanner found it: edits
/// that cannot change the note's blocks move `range` instead of scanning the note again.
struct LivePreviewBlockEntry {
    let block: LivePreviewBlock
    var range: NSRange
    let key: LivePreviewBlockKey
}

/// What Live Preview must restyle once an edit is settled.
enum LivePreviewRestylePlan: Equatable {
    /// The edit may change how every later line is styled, such as an opened code fence.
    case everything
    /// Line ranges to restyle, each extended to the rendered blocks it touches.
    case ranges([NSRange])
}

/// Live Preview's knowledge of the text it styled, kept in step with every character edit
/// whichever path made it: typing, undo and redo, find and replace, insertions by Graphite,
/// or a new text. UIKit reports selection changes against the new text before it reports
/// the text change itself, so everything here says whether it still describes older text.
@MainActor
final class LivePreviewTextState {
    /// The text the blocks were found in, as an immutable snapshot.
    private(set) var source: NSString = ""
    private(set) var blockEntries: [LivePreviewBlockEntry] = []
    /// Set from a character edit until the blocks are found again for the new text.
    private(set) var cachesDescribeOldText = false
    private(set) var history = CharacterEditHistory()
    /// Edits the styling has not caught up with, from the last restyle on.
    private var unstyledEdit: UnstyledEdit?
    /// Edits since the blocks were last found, and the text they were found in.
    private(set) var editSinceBlockScan: (edit: CharacterEdit, sourceBeforeEdit: NSString)?
    /// Whether `blockEntries` came from a scan, so they can be moved instead of found again.
    private var hasFoundBlocks = false
    /// Changes whenever the text or the blocks are taken in, for what is worked out from them.
    private(set) var revision = 0
    /// What the note's formulas define for those after them.
    private(set) var formulaDefinitions = LivePreviewFormulaDefinitions()

    /// Whether an edit is waiting to be restyled.
    var hasUnstyledEdit: Bool { unstyledEdit != nil }
    /// Where the edits waiting to be restyled changed the text, once it is taken in. The text storage can report more: in a
    /// long note an Undo as the whole paragraph, whose words are the same but for the ones typed.
    var rangeOfUnstyledEdit: NSRange? {
        unstyledEdit.map { edit in edit.combinedEdit.narrowed(before: edit.sourceBeforeEdit, after: source).editedRange }
    }

    /// Records a character edit reported by the text storage. `revealedRange` is the range
    /// the current styling shows as source. Returns true for the first edit since the
    /// caches last described the text.
    @discardableResult
    func recordCharacterEdit(_ edit: CharacterEdit, revealedRange: NSRange?) -> Bool {
        history.record(edit)
        if var pendingEdit = unstyledEdit {
            pendingEdit.record(edit)
            unstyledEdit = pendingEdit
        } else {
            unstyledEdit = UnstyledEdit(edit: edit, sourceBeforeEdit: source, revealedRange: revealedRange,
                                        blockRanges: blockEntries.map(\.range))
        }
        if let previousEdit = editSinceBlockScan {
            editSinceBlockScan = (previousEdit.edit.followed(by: edit), previousEdit.sourceBeforeEdit)
        } else {
            editSinceBlockScan = (edit, source)
        }
        let isFirstEdit = !cachesDescribeOldText
        cachesDescribeOldText = true
        return isFirstEdit
    }

    /// Takes in the current text. Blocks move with an edit that cannot change them, and
    /// are found again otherwise. `findsBlocks` is false outside Live Preview;
    /// `forcesBlockScan` is for a change in which blocks are rendered. Fenced blocks in
    /// `pluginCodeBlockLanguages` are drawn by community plugins.
    func update(source newSource: NSString, findsBlocks: Bool, forcesBlockScan: Bool = false, pluginCodeBlockLanguages: Set<String> = [],
                isRendered: (LivePreviewBlock) -> Bool) {
        defer {
            source = newSource
            cachesDescribeOldText = false
            editSinceBlockScan = nil
            hasFoundBlocks = findsBlocks
            revision += 1
        }
        guard findsBlocks else {
            blockEntries = []
            formulaDefinitions = LivePreviewFormulaDefinitions()
            return
        }
        let narrowedEdit = hasFoundBlocks ? editSinceBlockScan.map { edit, sourceBeforeEdit in
            edit.narrowed(before: sourceBeforeEdit, after: newSource)
        } : nil
        var foundBlocksAgain = true
        // Before the blocks take their macros: these move with the text first.
        func followDefinitions() {
            formulaDefinitions.follow(narrowedEdit, sourceBeforeEdit: editSinceBlockScan?.sourceBeforeEdit ?? source, source: newSource,
                                      foundBlocksAgain: foundBlocksAgain)
        }
        if !forcesBlockScan, let editSinceBlockScan, let edit = narrowedEdit {
            if let movedEntries = LivePreviewBlockShifting.entries(blockEntries, across: edit, sourceBeforeEdit: editSinceBlockScan.sourceBeforeEdit, source: newSource)
                ?? LivePreviewBlockShifting.entriesFindingEditedCalloutAgain(blockEntries, across: edit, sourceBeforeEdit: editSinceBlockScan.sourceBeforeEdit,
                                                                            source: newSource, isRendered: isRendered) {
                foundBlocksAgain = false
                followDefinitions()
                blockEntries = formulaDefinitions.known.isEmpty ? movedEntries : takingFormulaMacros(movedEntries, onLinesOf: edit, in: newSource)
                return
            }
        }
        followDefinitions()
        let blocks = LivePreviewBlockScanner.blocks(in: newSource, pluginCodeBlockLanguages: pluginCodeBlockLanguages).filter(isRendered)
            .map { block in formulaDefinitions.block(block, at: block.range.location) }
        blockEntries = zip(blocks, LivePreviewBlockKey.keys(for: blocks)).map { block, key in
            LivePreviewBlockEntry(block: block, range: block.range, key: key)
        }
    }

    /// The entries, with the macros of the block the edit was in, which was found again without them.
    private func takingFormulaMacros(_ entries: [LivePreviewBlockEntry], onLinesOf edit: CharacterEdit, in newSource: NSString) -> [LivePreviewBlockEntry] {
        let editedLines = newSource.lineRange(for: edit.editedRange)
        guard let entryIndex = entries.firstIndex(where: { entry in NSIntersectionRange(entry.range, editedLines).length > 0 }) else { return entries }
        var blocks = entries.map(\.block)
        blocks[entryIndex] = formulaDefinitions.block(blocks[entryIndex], at: entries[entryIndex].range.location)
        return Self.entries(entries, showing: blocks)
    }

    private static func entries(_ entries: [LivePreviewBlockEntry], showing blocks: [LivePreviewBlock]) -> [LivePreviewBlockEntry] {
        zip(entries, zip(blocks, LivePreviewBlockKey.keys(for: blocks))).map { entry, blockAndKey in
            LivePreviewBlockEntry(block: blockAndKey.0, range: entry.range, key: blockAndKey.1)
        }
    }

    /// Reads what the note's formulas define, and gives the lines whose formulas are drawn otherwise since: their blocks have
    /// new keys, and views of their own.
    func readFormulaDefinitions() -> [NSRange] {
        let lines = formulaDefinitions.read(source)
        guard !lines.isEmpty else { return [] }
        blockEntries = Self.entries(blockEntries, showing: blockEntries.map { entry in formulaDefinitions.block(entry.block, at: entry.range.location) })
        revision += 1
        return lines
    }

    /// Consumes the waiting edit and says what to restyle for it, given the lines revealed now.
    func takeRestylePlan(revealedRange: NSRange?) -> LivePreviewRestylePlan? {
        guard let pendingEdit = unstyledEdit, !cachesDescribeOldText else { return nil }
        unstyledEdit = nil
        return pendingEdit.restylePlan(source: source, revealedRange: revealedRange, blockRanges: blockEntries.map(\.range))
    }

    /// Forgets the waiting edit after the whole note was restyled.
    func discardUnstyledEdit() {
        unstyledEdit = nil
    }
}

/// Character edits the styling has not caught up with yet, and what the styled text
/// looked like before them.
struct UnstyledEdit {
    private(set) var combinedEdit: CharacterEdit
    /// The text the current styling was made for.
    let sourceBeforeEdit: NSString
    /// The lines whose markup showed, moved through the edits.
    private(set) var revealedRangeBeforeEdit: NSRange?
    /// The rendered blocks' ranges before the edits, moved through them.
    private(set) var blockRangesBeforeEdit: [NSRange]

    init(edit: CharacterEdit, sourceBeforeEdit: NSString, revealedRange: NSRange?, blockRanges: [NSRange]) {
        combinedEdit = edit
        self.sourceBeforeEdit = sourceBeforeEdit
        revealedRangeBeforeEdit = revealedRange.map { range in TextRangeMapping.coveringRange(range, through: edit) }
        blockRangesBeforeEdit = blockRanges.map { range in TextRangeMapping.coveringRange(range, through: edit) }
    }

    mutating func record(_ edit: CharacterEdit) {
        combinedEdit = combinedEdit.followed(by: edit)
        revealedRangeBeforeEdit = revealedRangeBeforeEdit.map { range in TextRangeMapping.coveringRange(range, through: edit) }
        blockRangesBeforeEdit = blockRangesBeforeEdit.map { range in TextRangeMapping.coveringRange(range, through: edit) }
    }

    /// What to restyle in `source`, the text after the edits. The edited lines, the lines
    /// revealed before and now, and every block before or after the edit that touches
    /// them: a block can grow over the edited line (a callout taking in a new `>` line) or
    /// stop covering lines it concealed.
    func restylePlan(source: NSString, revealedRange: NSRange?, blockRanges: [NSRange]) -> LivePreviewRestylePlan {
        let replacedRange = combinedEdit.replacedRange
        guard sourceBeforeEdit.length + combinedEdit.changeInLength == source.length,
              NSMaxRange(combinedEdit.editedRange) <= source.length, NSMaxRange(replacedRange) <= sourceBeforeEdit.length else { return .everything }
        let editedLines = source.lineRange(for: combinedEdit.editedRange)
        if canChangeLinesBelow(in: source) { return .everything }
        let candidateBlocks = blockRangesBeforeEdit + blockRanges
        // `---` right after a blank line is a rule, and after text it underlines a heading,
        // so the block right after the edited lines can appear or disappear too.
        var editedRange = editedLines
        for blockRange in candidateBlocks where blockRange.location == NSMaxRange(editedLines) {
            editedRange = NSUnionRange(editedRange, blockRange)
        }
        var ranges = [Self.extended(editedRange, toBlocks: candidateBlocks)]
        // A block far from the edit can appear or disappear, as a table does when a `%%` above it
        // opens or closes a comment: its source shows or hides with it.
        if blockRangesBeforeEdit != blockRanges {
            let restyledRange = ranges[0]
            let changedBlockRanges = Set(blockRangesBeforeEdit).symmetricDifference(blockRanges)
                .filter { blockRange in NSIntersectionRange(blockRange, restyledRange) != blockRange }
            ranges += changedBlockRanges.sorted { firstRange, secondRange in firstRange.location < secondRange.location }
        }
        // An element at the start of the line after the revealed lines shows too while the
        // selection ends there, so when the edit moved the revealed lines, as an undo far
        // from the cursor does, the line after each is restyled with them.
        let didMoveRevealedLines = revealedRangeBeforeEdit != revealedRange
        for revealed in [revealedRangeBeforeEdit, revealedRange].compactMap({ range in range }) {
            let restyledRange = didMoveRevealedLines ? RevealedMarkupChange.includingFollowingLine(revealed, in: source) : revealed
            let extendedRange = Self.extended(restyledRange, toBlocks: candidateBlocks)
            if !ranges.contains(where: { range in NSIntersectionRange(range, extendedRange) == extendedRange }) { ranges.append(extendedRange) }
        }
        // Not `NSIntersectionRange`: for the empty line at the note's end it answers the note's start, and the line above, a
        // heading until the `=` under it was deleted, stayed one.
        return .ranges(ranges.map { range in
            let location = min(range.location, source.length)
            return NSRange(location: location, length: min(range.length, source.length - location))
        })
    }

    /// `range` grown to every block it touches, and to the blocks those touch in turn.
    static func extended(_ range: NSRange, toBlocks blockRanges: [NSRange]) -> NSRange {
        var extendedRange = range
        var didGrow = true
        while didGrow {
            didGrow = false
            for blockRange in blockRanges where touches(blockRange, extendedRange) && NSUnionRange(blockRange, extendedRange) != extendedRange {
                extendedRange = NSUnionRange(extendedRange, blockRange)
                didGrow = true
            }
        }
        return extendedRange
    }

    private static func touches(_ firstRange: NSRange, _ secondRange: NSRange) -> Bool {
        NSIntersectionRange(firstRange, secondRange).length > 0 || NSLocationInRange(firstRange.location, secondRange) || NSLocationInRange(secondRange.location, firstRange)
    }

    /// Whether a line in `lineRange` opens or closes code or frontmatter, which changes how
    /// every later line is styled; frontmatter also closes at `...`. Display math is
    /// compared before and after the edit (`displayMathEffects`), since a line that merely
    /// holds `$$` changes nothing while what it does stays the same.
    static func containsLineAffectingFollowingLines(_ text: NSString, in lineRange: NSRange) -> Bool {
        var lineStart = lineRange.location
        while lineStart < NSMaxRange(lineRange) {
            let currentLine = text.lineRange(for: NSRange(location: lineStart, length: 0))
            if MarkdownStyleScanner.lineAffectsFollowingLinesApartFromMath(text.substring(with: currentLine)) { return true }
            lineStart = NSMaxRange(currentLine)
        }
        return false
    }

    /// What each line in `lineRange` that holds `$$` does to display math, in order.
    static func displayMathEffects(_ text: NSString, in lineRange: NSRange) -> [DisplayMathLineEffect] {
        var effects: [DisplayMathLineEffect] = []
        var lineStart = lineRange.location
        while lineStart < NSMaxRange(lineRange) {
            let currentLine = text.lineRange(for: NSRange(location: lineStart, length: 0))
            if let effect = MarkdownStyleScanner.displayMathEffect(ofLine: text.substring(with: currentLine)) { effects.append(effect) }
            lineStart = NSMaxRange(currentLine)
        }
        return effects
    }
}

/// Moves rendered blocks past an edit that cannot change them, so typing an ordinary
/// paragraph does not scan the whole note for blocks again.
enum LivePreviewBlockShifting {
    /// The entries moved past `edit`, or nil when the note must be scanned again. That is
    /// when the edit adds or removes a line break, when the edited line is inside a block,
    /// when the line starts or started with block syntax, when it is or was blank
    /// (a blank line before `---` makes it a rule), or when what the line can do to the
    /// lines around it changed (`LineRole`).
    static func entries(_ entries: [LivePreviewBlockEntry], across edit: CharacterEdit, sourceBeforeEdit: NSString, source: NSString) -> [LivePreviewBlockEntry]? {
        let replacedRange = edit.replacedRange
        guard sourceBeforeEdit.length + edit.changeInLength == source.length,
              NSMaxRange(replacedRange) <= sourceBeforeEdit.length, NSMaxRange(edit.editedRange) <= source.length,
              !containsLineBreak(sourceBeforeEdit, in: replacedRange), !containsLineBreak(source, in: edit.editedRange) else { return nil }
        let lineBeforeEdit = sourceBeforeEdit.lineRange(for: replacedRange)
        let lineAfterEdit = source.lineRange(for: edit.editedRange)
        guard !entries.contains(where: { entry in NSIntersectionRange(entry.range, lineBeforeEdit).length > 0 }),
              isOrdinaryLine(sourceBeforeEdit, lineRange: lineBeforeEdit),
              isOrdinaryLine(source, lineRange: lineAfterEdit),
              let roleBeforeEdit = LineRole(ofLine: sourceBeforeEdit.substring(with: lineBeforeEdit)),
              roleBeforeEdit == LineRole(ofLine: source.substring(with: lineAfterEdit)) else { return nil }
        return entries.map { entry in
            guard entry.range.location >= NSMaxRange(lineBeforeEdit) else { return entry }
            var movedEntry = entry
            movedEntry.range = entry.range.shifted(by: edit.changeInLength)
            return movedEntry
        }
    }

    /// The entries after an edit inside one line of a callout's body or of a display math
    /// block, with the block found again in its own lines only; nil when the note must be
    /// scanned again.
    ///
    /// Typing in a callout or formula scanned the whole note on every keystroke, which in a
    /// long note cost more than the rest of the keystroke. A body line that starts with `>`
    /// before and after the edit, and holds nothing that opens or closes code, display
    /// math or a comment, keeps the callout's lines and cannot change the blocks around it; a math line
    /// that opens and closes what it did keeps the formula's. The block found again in its
    /// lines must cover all of them and no more, or the note is scanned.
    static func entriesFindingEditedCalloutAgain(_ entries: [LivePreviewBlockEntry], across edit: CharacterEdit, sourceBeforeEdit: NSString, source: NSString,
                                                 isRendered: (LivePreviewBlock) -> Bool) -> [LivePreviewBlockEntry]? {
        let replacedRange = edit.replacedRange
        guard sourceBeforeEdit.length + edit.changeInLength == source.length,
              NSMaxRange(replacedRange) <= sourceBeforeEdit.length, NSMaxRange(edit.editedRange) <= source.length,
              !containsLineBreak(sourceBeforeEdit, in: replacedRange), !containsLineBreak(source, in: edit.editedRange) else { return nil }
        let lineBeforeEdit = sourceBeforeEdit.lineRange(for: replacedRange)
        let touchedIndices = entries.indices.filter { index in NSIntersectionRange(entries[index].range, lineBeforeEdit).length > 0 }
        guard touchedIndices.count == 1, let calloutIndex = touchedIndices.first else { return nil }
        let calloutRange = entries[calloutIndex].range
        guard NSMaxRange(lineBeforeEdit) <= NSMaxRange(calloutRange) else { return nil }
        let editedLine = (before: lineBeforeEdit, after: source.lineRange(for: edit.editedRange))
        guard keepsBlockLines(of: entries[calloutIndex], editedLine: editedLine, sourceBeforeEdit: sourceBeforeEdit, source: source) else { return nil }
        let newCalloutRange = NSRange(location: calloutRange.location, length: calloutRange.length + edit.changeInLength)
        guard NSMaxRange(newCalloutRange) <= source.length else { return nil }
        // With the line after it, which the callout takes in once its last line is text (a table's row is not).
        let endOfNextLine = NSMaxRange(newCalloutRange) < source.length
            ? NSMaxRange(source.lineRange(for: NSRange(location: NSMaxRange(newCalloutRange), length: 0))) : source.length
        let calloutLines = source.substring(with: NSRange(location: newCalloutRange.location, length: endOfNextLine - newCalloutRange.location)) as NSString
        guard let foundCallout = LivePreviewBlockScanner.blocks(in: calloutLines).first, foundCallout.kind == entries[calloutIndex].block.kind,
              foundCallout.range == NSRange(location: 0, length: newCalloutRange.length) else { return nil }
        let callout = foundCallout.offset(by: newCalloutRange.location)
        guard isRendered(callout) else { return nil }
        var blocks = entries.map(\.block)
        blocks[calloutIndex] = callout
        // Keys count blocks of the same source, so they are made again for every block; a
        // block whose source is unchanged keeps its key.
        let keys = LivePreviewBlockKey.keys(for: blocks)
        return entries.indices.map { index in
            if index == calloutIndex { return LivePreviewBlockEntry(block: callout, range: newCalloutRange, key: keys[index]) }
            let entry = entries[index]
            let range = entry.range.location > calloutRange.location ? entry.range.shifted(by: edit.changeInLength) : entry.range
            return LivePreviewBlockEntry(block: entry.block, range: range, key: keys[index])
        }
    }

    /// Whether an edit of one line of a callout or of display math leaves the block the lines it had.
    private static func keepsBlockLines(of entry: LivePreviewBlockEntry, editedLine: (before: NSRange, after: NSRange), sourceBeforeEdit: NSString,
                                        source: NSString) -> Bool {
        switch entry.block.kind {
        case .callout:
            // A body line: the header's `[!type]` decides whether the lines are a callout at all. A comment that runs out of
            // the callout would not be found in its lines alone, and in the same quote code left open above makes it text.
            return !entry.block.isCutByComment && editedLine.before.location > entry.range.location
                && !(holdsCommentMarker(sourceBeforeEdit, in: entry.range) && isBelowQuoteOrTable(entry.range.location, in: sourceBeforeEdit))
                && isCalloutBodyLine(sourceBeforeEdit, lineRange: editedLine.before) && isCalloutBodyLine(source, lineRange: editedLine.after)
        case .mathBlock:
            // A comment hides blocks, and a pipe can make the line a table's row. A comment in a formula nothing closes is one
            // only in the formula's lines alone.
            return !holdsCommentMarker(sourceBeforeEdit, in: entry.range) && !holdsCommentMarker(source, in: editedLine.after)
                && !(editedLine.before.location == entry.range.location && isBelowQuoteOrTable(editedLine.after.location, in: source))
                && holds("|", sourceBeforeEdit, in: editedLine.before) == holds("|", source, in: editedLine.after)
                && !UnstyledEdit.containsLineAffectingFollowingLines(source, in: editedLine.after)
                && UnstyledEdit.displayMathEffects(sourceBeforeEdit, in: editedLine.before)
                    == UnstyledEdit.displayMathEffects(source, in: editedLine.after)
        case .frontmatter, .table, .embed, .imageLine, .baseDefinition, .horizontalRule, .pluginCodeBlock, .mermaidDiagram, .webFrame, .htmlTable:
            return false
        }
    }

    /// Whether the line above the one that starts at `location` is a quote's or a table's, which take in the next line once
    /// it is text: `$$x$$` right below a callout is a formula, and `$$x$$$` a line of the callout.
    private static func isBelowQuoteOrTable(_ location: Int, in text: NSString) -> Bool {
        guard location > 0 else { return false }
        let lineAbove = text.lineRange(for: NSRange(location: location - 1, length: 0))
        return holds(">", text, in: lineAbove) || holds("|", text, in: lineAbove)
    }

    private static func containsLineBreak(_ text: NSString, in range: NSRange) -> Bool {
        text.rangeOfCharacter(from: .newlines, options: [], range: range).location != NSNotFound
    }

    /// A `>` line that opens or closes no code, display math or comment. Inline math and code (`> with $C_L$`) are text.
    private static func isCalloutBodyLine(_ text: NSString, lineRange: NSRange) -> Bool {
        lineRange.length > 0 && text.character(at: lineRange.location) == UInt16(UInt8(ascii: ">"))
            && !["```", "~~~", "$$", "%%", "<!--", "-->"].contains { marker in holds(marker, text, in: lineRange) }
    }

    private static func holdsCommentMarker(_ text: NSString, in range: NSRange) -> Bool {
        ["%%", "<!--", "-->"].contains { marker in holds(marker, text, in: range) }
    }

    private static func holds(_ marker: String, _ text: NSString, in lineRange: NSRange) -> Bool {
        text.range(of: marker, options: .literal, range: lineRange).location != NSNotFound
    }

    /// What an ordinary line can do to the blocks around it. While it stays the same, typing on the line moves the
    /// blocks; a picture, a comment or a formula typed after other text once stayed undrawn until the next scan.
    private struct LineRole: Equatable {
        /// The indentation and the heading, list, quote, number and code marks the line starts with.
        let markers: Substring
        /// A pipe makes the line above a delimiter row a table's header, and the line below a table its next row.
        let hasPipe: Bool
        /// What a `$$` in the line opens or closes.
        let displayMathEffect: DisplayMathLineEffect?
        /// An HTML comment written whole on the line closes one opened above it.
        let closesHTMLComment: Bool
        /// A `---` below a line that ends in `$$` is a rule, not the line's underline.
        let endsWithDisplayMath: Bool
        /// The marks of code and formulas on a line with both a backtick and `$$`, anything between them as one point; nil
        /// for any other line. A backtick typed or deleted takes a `$$` into code or gives it back, and with it the formula
        /// the lines below are in; a word typed beside them changes neither.
        let codeAndMathMarks: String?

        private static let markerCharacters = CharacterSet(charactersIn: "#-*+>_=:.)[]`~0123456789").union(.whitespaces)

        /// Nil for a line that is nothing but marks, and for one holding a comment, a picture or HTML that can be a
        /// block of its own: those are found again by a scan. A quote keeps its pictures in its text.
        init?(ofLine line: String) {
            guard let textStart = line.unicodeScalars.firstIndex(where: { scalar in !Self.markerCharacters.contains(scalar) }),
                  !CharacterSet.newlines.contains(line.unicodeScalars[textStart]), !Self.canChangeBlocksAnywhere(line) else { return nil }
            markers = line[..<textStart]
            hasPipe = line.utf8.contains(UInt8(ascii: "|"))
            let hasMath = line.utf8.contains(UInt8(ascii: "$"))
            closesHTMLComment = line.utf8.contains(UInt8(ascii: ">")) && (line as NSString).range(of: "-->", options: .literal).location != NSNotFound
            displayMathEffect = hasMath ? MarkdownStyleScanner.displayMathEffect(ofLine: line) : nil
            endsWithDisplayMath = hasMath && line.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("$$")
            let hasCodeBesideMath = hasMath && line.utf8.contains(UInt8(ascii: "`")) && (line as NSString).range(of: "$$", options: .literal).location != NSNotFound
            codeAndMathMarks = hasCodeBesideMath ? Self.codeAndMathMarks(in: line) : nil
        }

        private static func codeAndMathMarks(in line: String) -> String {
            line.unicodeScalars.reduce(into: "") { marks, scalar in
                if "`$\\".unicodeScalars.contains(scalar) { marks.unicodeScalars.append(scalar) } else if marks.last != "." { marks.append(".") }
            }
        }

        /// Whether the line holds a marker of an HTML comment that is not written whole on it: such a comment runs over
        /// other lines and hides the blocks in it.
        private static func leavesHTMLCommentOpenOrClosesOne(_ line: NSString) -> Bool {
            var rest = NSRange(location: 0, length: line.length)
            while true {
                let opening = line.range(of: "<!--", options: .literal, range: rest)
                let closing = line.range(of: "-->", options: .literal, range: rest)
                guard opening.location != NSNotFound else { return closing.location != NSNotFound }
                if closing.location < opening.location { return true }
                // `<!-->` and `<!--->` are whole comments.
                rest = NSRange(location: opening.location + 2, length: line.length - opening.location - 2)
                let end = line.range(of: "-->", options: .literal, range: rest)
                guard end.location != NSNotFound else { return true }
                rest = NSRange(location: NSMaxRange(end), length: line.length - NSMaxRange(end))
            }
        }

        private static func canChangeBlocksAnywhere(_ line: String) -> Bool {
            let text = line as NSString
            func holds(_ marker: String) -> Bool { text.range(of: marker, options: [.literal, .caseInsensitive]).location != NSNotFound }
            if holds("%%") || (holds("![") && !line.trimmingCharacters(in: .whitespaces).hasPrefix(">")) { return true }
            if line.utf8.contains(UInt8(ascii: "-")), leavesHTMLCommentOpenOrClosesOne(text) { return true }
            return line.utf8.contains(UInt8(ascii: "<")) && (holds("<iframe") || holds("</iframe") || holds("<table") || holds("</table"))
        }
    }

    /// A line that is not blank and does not start with block syntax. A list item (`- `,
    /// `* `) is ordinary when its text is: its marker alone cannot make a block, and only
    /// a line of nothing but dashes, stars or underscores is a rule. Code and math inside the
    /// text (`- Count the stages: $N$`) are text too: only a fence at its start opens code.
    private static func isOrdinaryLine(_ text: NSString, lineRange: NSRange) -> Bool {
        let firstCharacter = text.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.inverted, options: [], range: lineRange)
        guard firstCharacter.location != NSNotFound else { return false }
        let content = NSRange(location: firstCharacter.location, length: NSMaxRange(lineRange) - firstCharacter.location)
        if let itemText = listItemText(text, content: content) { return isOrdinaryLine(text, lineRange: itemText) }
        return !canJoinABlock(text.substring(with: content))
    }

    /// Whether a line, without its indentation, can start, end, or join a block: fences of
    /// three or more, `$$`, a callout or a quoted block, table rows and delimiter rows,
    /// embeds, rules, and frontmatter's `---` and `...`. The first character alone said so
    /// for `**Definition.** text`, `$x$ is a number`, `` `code` first `` and `.5`, and each
    /// key on such a line scanned the whole note for blocks.
    private static func canJoinABlock(_ line: String) -> Bool {
        let content = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = content.first else { return true }
        // Code a list item opens on its own line.
        if MarkdownFenceSyntax.openingAfterListMarker(content) != nil { return true }
        switch first {
        case "`", "~": return content.hasPrefix(String(repeating: first, count: 3))
        case "$": return content.hasPrefix("$$")
        case "|": return true
        case "!": return content.hasPrefix("![")
        case ".": return content.hasPrefix("...")
        case "-", "*", "_", ":", "=":
            // A rule, a setext underline or a table's delimiter row: nothing but these marks.
            return content.allSatisfy { character in "-*_:=| \t".contains(character) }
        case ">":
            // A plain quote is text, unless it holds a callout's header or a block of its own.
            let quoted = MarkdownQuoteSyntax.markersRemoved(from: content).content
            return quoted.contains("[!") || canJoinABlock(quoted)
        default: return false
        }
    }

    /// The text after a bullet list item's marker and its spaces, when `content` is one.
    private static func listItemText(_ text: NSString, content: NSRange) -> NSRange? {
        guard content.length >= 2 else { return nil }
        let marker = text.character(at: content.location)
        let space = text.character(at: content.location + 1)
        guard marker == UInt16(UInt8(ascii: "-")) || marker == UInt16(UInt8(ascii: "*")),
              space == UInt16(UInt8(ascii: " ")) || space == UInt16(UInt8(ascii: "\t")) else { return nil }
        return NSRange(location: content.location + 2, length: content.length - 2)
    }
}

/// The markup Live Preview shows as written while a note is edited, as Obsidian does. An
/// inline element (bold, a link, a formula, a highlight, a color) shows its markup while
/// the selection touches it; a line shows its own markers (a heading's `#`, a list, task
/// or quote marker, a block's `^id`) while the selection is on it.
struct RevealedMarkup: Equatable {
    let selection: NSRange
    /// The whole lines the selection is on, whose own markers show.
    let lineRange: NSRange
    /// Every line with markup that shows: `lineRange`, and the line the selection ends on,
    /// because a selection that ends where a line starts touches an element starting there.
    let shownLineRange: NSRange

    init(selection: NSRange, in source: NSString) {
        let location = min(max(selection.location, 0), source.length)
        let clampedSelection = NSRange(location: location, length: min(max(selection.length, 0), source.length - location))
        self.selection = clampedSelection
        lineRange = source.lineRange(for: clampedSelection)
        shownLineRange = NSUnionRange(lineRange, source.lineRange(for: NSRange(location: NSMaxRange(clampedSelection), length: 0)))
    }

    /// Whether the selection touches the inline element at `elementRange`. A cursor at
    /// either edge of the element counts, as in Obsidian, so typing at the end of bold
    /// text keeps its closing `**` in view.
    func showsInlineElement(at elementRange: NSRange) -> Bool {
        selection.location <= NSMaxRange(elementRange) && elementRange.location <= NSMaxRange(selection)
    }

    /// Whether the selection is on the line of a marker at `location`. `lineRange` ends
    /// where the next line starts, and that line's markers stay hidden.
    func showsLineMarker(at location: Int) -> Bool {
        NSLocationInRange(location, lineRange)
    }

    func shows(_ span: MarkdownStyleSpan) -> Bool {
        if let inlineElementRange = span.inlineElementRange { return showsInlineElement(at: inlineElementRange) }
        return showsLineMarker(at: span.range.location)
    }
}

/// What to look at again when the revealed markup moves with the selection.
enum RevealedMarkupChange {
    /// The lines of `source` that can hold markup which starts or stops showing when the
    /// revealed markup goes from `previousMarkup` to `newMarkup`, in text order. Two
    /// far-apart cursors give their two lines and nothing between them; a selection that
    /// grows or shrinks gives only the lines around the end that moved.
    static func examinedLines(from previousMarkup: RevealedMarkup?, to newMarkup: RevealedMarkup?, in source: NSString) -> [NSRange] {
        guard previousMarkup != newMarkup else { return [] }
        guard let previousSelection = previousMarkup?.selection, let newSelection = newMarkup?.selection,
              previousSelection.location <= NSMaxRange(newSelection), newSelection.location <= NSMaxRange(previousSelection) else {
            return merged([previousMarkup, newMarkup].compactMap { markup in markup?.shownLineRange })
        }
        // The selections overlap or meet, so only markup between their starts, or between
        // their ends, is touched by one of them and not the other.
        var pieces: [NSRange] = []
        if previousSelection.location != newSelection.location {
            pieces.append(lines(from: min(previousSelection.location, newSelection.location), through: max(previousSelection.location, newSelection.location), in: source))
        }
        if NSMaxRange(previousSelection) != NSMaxRange(newSelection) {
            pieces.append(lines(from: min(NSMaxRange(previousSelection), NSMaxRange(newSelection)), through: max(NSMaxRange(previousSelection), NSMaxRange(newSelection)), in: source))
        }
        return merged(pieces)
    }

    /// The whole lines from the one holding `start` through the one holding `end`.
    private static func lines(from start: Int, through end: Int, in source: NSString) -> NSRange {
        NSUnionRange(source.lineRange(for: NSRange(location: start, length: 0)), source.lineRange(for: NSRange(location: end, length: 0)))
    }

    /// `range` with the line after it. An edit that moves the selection away can leave an
    /// element at the start of that line showing: a selection ending there touched it.
    static func includingFollowingLine(_ range: NSRange, in source: NSString) -> NSRange {
        let end = NSMaxRange(range)
        guard end < source.length else { return range }
        return NSUnionRange(range, source.lineRange(for: NSRange(location: end, length: 0)))
    }

    /// The ranges in text order, with overlapping or adjacent ones joined.
    static func merged(_ ranges: [NSRange]) -> [NSRange] {
        var mergedRanges: [NSRange] = []
        for range in ranges.sorted(by: { leftRange, rightRange in leftRange.location < rightRange.location }) {
            if let last = mergedRanges.last, range.location <= NSMaxRange(last) {
                mergedRanges[mergedRanges.count - 1] = NSUnionRange(last, range)
            } else {
                mergedRanges.append(range)
            }
        }
        return mergedRanges
    }
}

/// Finds a rendered block by position in blocks kept in note order.
enum LivePreviewBlockLookup {
    /// The index of the element whose range contains `location`, in `sortedElements`, which
    /// are in order and do not overlap, as the block scanner finds blocks. A binary search,
    /// because layout passes ask this for every line on screen.
    static func index<Element>(ofElementContaining location: Int, in sortedElements: [Element], range: (Element) -> NSRange) -> Int? {
        let nextIndex = index(ofFirstElementAfter: location, in: sortedElements, range: range)
        guard nextIndex > 0, NSLocationInRange(location, range(sortedElements[nextIndex - 1])) else { return nil }
        return nextIndex - 1
    }

    /// The index of the first element that starts after `location`, the count where none does.
    static func index<Element>(ofFirstElementAfter location: Int, in sortedElements: [Element], range: (Element) -> NSRange) -> Int {
        var lowerBound = 0
        var upperBound = sortedElements.count
        while lowerBound < upperBound {
            let middle = (lowerBound + upperBound) / 2
            if range(sortedElements[middle]).location <= location { lowerBound = middle + 1 } else { upperBound = middle }
        }
        return lowerBound
    }
}

/// Which rendered block the cursor is in, so its source shows instead of its view.
enum LivePreviewBlockActivity {
    /// Whether `selection` is in the block at `blockRange` of `source`. A cursor right after
    /// a block counts as inside it when the block does not end with a line break, as at
    /// the end of the note. Any line break counts, `\r\n` included.
    static func isActive(blockRange: NSRange, selection: NSRange, in source: NSString) -> Bool {
        let blockEnd = NSMaxRange(blockRange)
        guard blockEnd <= source.length else { return false }
        let selectionEnd = NSMaxRange(selection)
        if selection.location >= blockRange.location && selection.location < blockEnd { return true }
        if selectionEnd > blockRange.location && selectionEnd < blockEnd { return true }
        guard selection.location == blockEnd else { return false }
        let endsWithLineBreak = blockEnd > 0 && Unicode.Scalar(source.character(at: blockEnd - 1)).map { scalar in CharacterSet.newlines.contains(scalar) } == true
        return !endsWithLineBreak
    }

    /// The blocks the selection enters or leaves when it goes from `previousSelection` to
    /// `newSelection` (nil while the note is not being edited), as indices into
    /// `blockRanges`, which are in note order and do not overlap. Only the blocks at the
    /// ends of either selection are looked at, so a long note's other blocks cost nothing.
    static func indicesOfBlocksChangingActivity(from previousSelection: NSRange?, to newSelection: NSRange?, blockRanges: [NSRange], in source: NSString) -> [Int] {
        var candidateIndices = Set<Int>()
        for selection in [previousSelection, newSelection].compactMap({ selection in selection }) {
            // The location before the cursor finds a block the cursor is right after.
            for location in [selection.location, selection.location - 1, NSMaxRange(selection)] where location >= 0 {
                if let index = LivePreviewBlockLookup.index(ofElementContaining: location, in: blockRanges, range: { blockRange in blockRange }) {
                    candidateIndices.insert(index)
                }
            }
        }
        return candidateIndices.sorted().filter { index in
            let wasActive = previousSelection.map { selection in isActive(blockRange: blockRanges[index], selection: selection, in: source) } ?? false
            let isActiveNow = newSelection.map { selection in isActive(blockRange: blockRanges[index], selection: selection, in: source) } ?? false
            return wasActive != isActiveNow
        }
    }
}

/// What a tap in Live Preview acts on. Checkboxes and links count only where the styler
/// draws them, so a tap on text that merely looks like one, such as a task in a code
/// sample, places the cursor instead of changing the note or leaving it.
enum LivePreviewTapTargets {
    /// The `[ ]` or `[x]` of a drawn checkbox at `characterIndex`, quoted tasks included.
    /// Every task status is drawn as a checkbox, `[>]` and `[!]` as done ones. The phone's larger area around the box,
    /// its hidden list marks included, is measured where the box is drawn (`PhoneTapTargets.checkboxArea`).
    static func taskCheckboxRange(at characterIndex: Int, in source: NSString) -> NSRange? {
        guard let marker = taskMarker(onLineOf: characterIndex, in: source),
              characterIndex >= marker.location, characterIndex <= NSMaxRange(marker) else { return nil }
        return marker
    }

    /// The `[ ]` or `[x]` of the drawn checkbox on the line holding `characterIndex`, wherever on the line it is.
    static func taskMarker(onLineOf characterIndex: Int, in source: NSString) -> NSRange? {
        guard characterIndex <= source.length else { return nil }
        let lineRange = source.lineRange(for: NSRange(location: characterIndex, length: 0))
        // A quick look first: the style scan starts from the top of the note.
        let line = source.substring(with: lineRange)
        guard line.contains("]") else { return nil }
        return MarkdownStyleScanner.spans(in: source, range: lineRange).first { span in
            span.style == .taskMarker && span.range.length == 3
        }?.range
    }

    /// Whether `characterIndex`, or the character before it, is in code, math, or
    /// frontmatter, where links are text. The character before counts for a cursor
    /// right after a link. Code or a formula in a link's own text is the link's.
    static func isInsideCode(_ characterIndex: Int, in source: NSString) -> Bool {
        guard source.length > 0 else { return false }
        let location = min(characterIndex, source.length)
        let lineRange = source.lineRange(for: NSRange(location: location, length: 0))
        let codeStyles: Set<MarkdownStyle> = [.inlineCode, .codeBlock, .math, .frontmatter]
        let checkedLocations = [location, location - 1].filter { checkedLocation in checkedLocation >= lineRange.location }
        let spans = MarkdownStyleScanner.spans(in: source, range: lineRange)
        return spans.contains { span in
            codeStyles.contains(span.style) && checkedLocations.contains { checkedLocation in NSLocationInRange(checkedLocation, span.range) }
                && !spans.contains { linkSpan in linkSpan.style == .link && NSIntersectionRange(linkSpan.range, span.range) == span.range }
        }
    }

    /// Whether `characterIndex` is in a link whose markup is showing. A tap there places
    /// the cursor in the link being edited; a tap on a link whose markup is hidden follows
    /// the link, as in Obsidian, also on the cursor's line and inside bold text that shows
    /// its own markup.
    static func isInsideLinkShowingItsMarkup(_ characterIndex: Int, in source: NSString, revealedMarkup: RevealedMarkup) -> Bool {
        guard characterIndex < source.length else { return false }
        let lineRange = source.lineRange(for: NSRange(location: characterIndex, length: 0))
        guard NSIntersectionRange(lineRange, revealedMarkup.shownLineRange).length > 0 else { return false }
        return MarkdownStyleScanner.spans(in: source, range: lineRange).contains { span in
            guard span.style == .link, let linkRange = span.inlineElementRange, NSLocationInRange(characterIndex, linkRange) else { return false }
            return revealedMarkup.showsInlineElement(at: linkRange)
        }
    }
}

/// Finds headings the way the outline lists them.
enum HeadingLocator {
    /// Where the line of the `occurrence`th heading (from zero) with `anchor` starts. The
    /// outline lists body headings outside code, so frontmatter and code are skipped: a
    /// YAML comment such as `# Summary` is not a heading.
    static func lineLocation(ofHeadingWithAnchor anchor: String, occurrence: Int = 0, in source: NSString) -> Int? {
        let frontmatterLength = FrontmatterLocator.length(in: source)
        return NotePreviewDocument.headingLineLocation(ofHeadingWithAnchor: anchor, occurrence: occurrence, in: source.substring(from: frontmatterLength))
            .map { bodyLocation in frontmatterLength + bodyLocation }
    }

    /// Shows and marks `textRange` while editing, and in reading view the heading whose section holds it: the second “Exercises”
    /// for a place under that one, and the heading itself for a place in its line. The top of the note above the first heading.
    static func scrollRequest(showing textRange: NSRange, in source: NSString) -> HeadingScrollRequest {
        let frontmatterLength = FrontmatterLocator.length(in: source)
        let heading = textRange.location < frontmatterLength ? nil
            : NotePreviewDocument.heading(holding: textRange.location - frontmatterLength, in: source.substring(from: frontmatterLength))
        return HeadingScrollRequest(anchor: heading?.anchor ?? "", occurrence: heading?.occurrence ?? 0, textRange: textRange)
    }
}

/// The smallest change that turns one text into another, for replacing a text in place
/// so the editor's undo history and cursor survive.
enum TextDifference {
    /// The range of `oldText` to replace and the range of `newText` that replaces it, or
    /// nil when the texts are equal. Both ends fall between whole characters, so an emoji
    /// or a `\r\n` is never split.
    static func changedRanges(from oldText: NSString, to newText: NSString) -> (replacedRange: NSRange, replacementRange: NSRange)? {
        guard !oldText.isEqual(newText) else { return nil }
        let sharedLength = min(oldText.length, newText.length)
        var prefixLength = SharedCharacters.prefixLength(of: oldText, and: newText, limit: sharedLength)
        while prefixLength > 0 && (!isCharacterBoundary(prefixLength, in: oldText) || !isCharacterBoundary(prefixLength, in: newText)) { prefixLength -= 1 }
        var suffixLength = SharedCharacters.suffixLength(of: oldText, and: newText, limit: sharedLength - prefixLength)
        while suffixLength > 0 && (!isCharacterBoundary(oldText.length - suffixLength, in: oldText) || !isCharacterBoundary(newText.length - suffixLength, in: newText)) { suffixLength -= 1 }
        return (NSRange(location: prefixLength, length: oldText.length - suffixLength - prefixLength),
                NSRange(location: prefixLength, length: newText.length - suffixLength - prefixLength))
    }

    /// `otherText`, with what changed from `baseText` to `editedText` made in it as well. The
    /// note's text changed elsewhere (another device's edit adopted while an input method
    /// composed, say) while the person typed in the older text: their characters go where they
    /// were typed, and the other change stays. Publishing the older text with them would write
    /// over that change with a revision that matches, and raise no conflict. Where both
    /// changed the same place, the typing goes after the other change.
    ///
    /// `publishedText` is what the session last got from the editor, when a composition has
    /// reached it since `baseText`. A writer that worked from the session's text kept those
    /// characters, as a device that synced them did, so the edit is measured from them: the
    /// final text takes their place, and they stay neither beside it nor doubled.
    static func carryingEdit(from baseText: String, published publishedText: String? = nil, to editedText: String, onto otherText: String) -> String {
        if let publishedText, holdsComposition(otherText, publishedIn: publishedText, over: baseText) {
            return carryingEdit(from: publishedText, to: editedText, onto: otherText)
        }
        let base = baseText as NSString, edited = editedText as NSString, other = otherText as NSString
        guard let typed = changedRanges(from: base, to: edited) else { return otherText }
        guard let elsewhere = changedRanges(from: base, to: other) else { return editedText }
        let typedText = edited.substring(with: typed.replacementRange)
        let lengthChange = elsewhere.replacementRange.length - elsewhere.replacedRange.length
        if NSMaxRange(typed.replacedRange) <= elsewhere.replacedRange.location {
            return other.replacingCharacters(in: typed.replacedRange, with: typedText)
        }
        if typed.replacedRange.location >= NSMaxRange(elsewhere.replacedRange) {
            let movedRange = NSRange(location: typed.replacedRange.location + lengthChange, length: typed.replacedRange.length)
            return other.replacingCharacters(in: movedRange, with: typedText)
        }
        return other.replacingCharacters(in: NSRange(location: NSMaxRange(elsewhere.replacementRange), length: 0), with: typedText)
    }

    /// Whether `otherText` was made from `publishedText`, the characters that changed from `baseText` to it still whole,
    /// rather than from `baseText`. Their being there is not enough: a second "l" typed at the end of "hel" looks kept in
    /// "Hel", which was made from "hel", and was dropped. So the text it takes less to make `otherText` from is the one.
    private static func holdsComposition(_ otherText: String, publishedIn publishedText: String, over baseText: String) -> Bool {
        let base = baseText as NSString, published = publishedText as NSString, other = otherText as NSString
        guard let composition = changedRanges(from: base, to: published)?.replacementRange, composition.length > 0,
              let fromPublished = changedRanges(from: published, to: other), let fromBase = changedRanges(from: base, to: other) else { return false }
        let elsewhere = fromPublished.replacedRange
        guard NSMaxRange(elsewhere) <= composition.location || elsewhere.location >= NSMaxRange(composition) else { return false }
        return elsewhere.length + fromPublished.replacementRange.length < fromBase.replacedRange.length + fromBase.replacementRange.length
    }

    private static func isCharacterBoundary(_ location: Int, in text: NSString) -> Bool {
        guard location > 0 && location < text.length else { return true }
        return text.rangeOfComposedCharacterSequence(at: location).location == location
    }
}
