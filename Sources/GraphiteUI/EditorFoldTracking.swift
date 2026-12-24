/**
 * File: EditorFoldTracking.swift
 * ------------------------------
 * Layer: UI
 * Description: What folds in the note on screen and how folds follow its edits, the same in the iPad's and the Mac's editors.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import Foundation
import GraphiteCore

/// The headings and list items that fold in the text an editor shows, kept up to date as it
/// is edited. What is folded lives in the session (`MarkdownSession.foldedKeys`); this works
/// out what that hides, and carries folds across edits.
@MainActor
final class EditorFoldTracking {
    /// Notes longer than this do not fold, to keep typing fast.
    private static let maximumFoldingLength = 2_000_000

    private(set) var regions: [FoldableRegion] = [] {
        didSet { revision += 1 }
    }
    /// Changes with `regions`, for what is worked out from them on every frame.
    private var revision = 0
    /// The text `regions` were found in or moved to.
    private var source: NSString?
    /// Whether the text moved on from `regions` and a scan is owed; see `update`.
    private(set) var isWaitingForScan = false
    /// The folds last applied to the text's styling.
    var appliedFoldedKeys: Set<String> = []
    /// The text's length, the edit's location, and the folds before the edit under way.
    private var lengthBeforeEdit = 0
    private var editLocationBeforeEdit = 0
    private var foldedBeforeEdit: [FoldableRegion] = []
    /// Those folds with the ones inside another, which stay folded when the outer one opens.
    private var foldedAtAnyDepthBeforeEdit: [FoldableRegion] = []
    /// Whether the edit under way was recorded before it was made.
    private var wasRecordedBeforeEdit = false
    /// What the edit replaced, when Undo or Redo made it, which can put moved lines back.
    private var rangeReplacedByHistoryChange: NSRange?
    /// Keeps the folded regions and the headers that show a fold button, worked out again only
    /// when the regions or the folds change: they were worked out several times on every
    /// frame of a scroll, each a pass over every foldable region.
    private var layoutCache: (revision: Int, foldedKeys: Set<String>, folded: [FoldableRegion], regionsByStart: [Int: FoldableRegion])?

    /// Takes in the text. Typing only moves the regions, which keeps a keystroke in a long note
    /// within a frame. An edit that needs them found again reads every line, once; with
    /// `mayPostponeScan` that waits for `scanIfWaiting()` so a burst of typing pays once.
    func update(source newSource: NSString, editSinceLastUpdate edit: (edit: CharacterEdit, sourceBeforeEdit: NSString)?, mayPostponeScan: Bool = false) {
        if edit == nil, newSource === source { return }
        defer { source = newSource }
        if newSource.length > Self.maximumFoldingLength {
            regions = []
            isWaitingForScan = false
            return
        }
        if !isWaitingForScan, let edit, edit.sourceBeforeEdit === source,
           let moved = NoteFolding.regions(regions, across: edit.edit.replacedRange, replacementLength: edit.edit.editedRange.length,
                                           before: edit.sourceBeforeEdit, after: newSource) {
            regions = moved
            return
        }
        if mayPostponeScan {
            isWaitingForScan = true
            return
        }
        regions = NoteFolding.regions(in: newSource as String)
        isWaitingForScan = false
    }

    /// Finds the regions owed by an `update` that postponed it.
    func scanIfWaiting() {
        guard isWaitingForScan, let source else { return }
        regions = NoteFolding.regions(in: source as String)
        isWaitingForScan = false
    }

    private func layout(foldedKeys: Set<String>) -> (folded: [FoldableRegion], regionsByStart: [Int: FoldableRegion]) {
        if let layoutCache, layoutCache.revision == revision, layoutCache.foldedKeys == foldedKeys {
            return (layoutCache.folded, layoutCache.regionsByStart)
        }
        let folded = NoteFolding.foldedRegions(in: regions, foldedKeys: foldedKeys)
        var regionsByStart: [Int: FoldableRegion] = [:]
        for region in regions where NoteFolding.regions(hiding: region.headerRange.location, in: folded).isEmpty {
            if regionsByStart[region.headerRange.location] == nil { regionsByStart[region.headerRange.location] = region }
        }
        layoutCache = (revision, foldedKeys, folded, regionsByStart)
        return (folded, regionsByStart)
    }

    /// The regions folded away, without those inside another folded one.
    func folded(foldedKeys: Set<String>) -> [FoldableRegion] { layout(foldedKeys: foldedKeys).folded }

    /// The visible headers that show a fold button, by where their lines start.
    func regionsByStart(foldedKeys: Set<String>) -> [Int: FoldableRegion] { layout(foldedKeys: foldedKeys).regionsByStart }

    /// Where the sections whose fold changed since `appliedFoldedKeys` lie, so only they are
    /// restyled; nil when so many changed, as with Fold All, that the whole note is. A block drawn as a view that reaches out
    /// of a section, one of `blockRanges`, is restyled with it: folding the section takes the view away.
    func sectionsChangingFold(to foldedKeys: Set<String>, blockRanges: [NSRange]) -> [NSRange]? {
        let changedKeys = foldedKeys.symmetricDifference(appliedFoldedKeys)
        guard changedKeys.count <= 8 else { return nil }
        let changed = regions.filter { region in changedKeys.contains(region.key) }
        guard changed.count == changedKeys.count else { return nil }
        return NoteFolding.foldedSections(changed).map { section in
            blockRanges.filter { blockRange in NSIntersectionRange(blockRange, section).length > 0 }.reduce(section, NSUnionRange)
        }
    }

    /// Takes note of an edit about to be made, whose folds `carryFoldsAcrossEdit` follows. `rangeOfHistoryChange` is what it
    /// replaces when Undo or Redo makes it, for which UIKit asks as for any edit.
    func recordEditAboutToBeMade(at location: Int, textLength: Int, foldedKeys: Set<String>, followsFolds: Bool = true,
                                 rangeOfHistoryChange: NSRange? = nil) {
        lengthBeforeEdit = textLength
        editLocationBeforeEdit = location
        foldedBeforeEdit = followsFolds ? folded(foldedKeys: foldedKeys) : []
        foldedAtAnyDepthBeforeEdit = foldedBeforeEdit.isEmpty ? [] : regions.filter { region in foldedKeys.contains(region.key) }
        wasRecordedBeforeEdit = true
        rangeReplacedByHistoryChange = rangeOfHistoryChange
    }

    /// Takes note of an edit the text view made without asking first, as AppKit does for Undo and Redo, before its text is
    /// taken in. The fold of a line that changed was lost, and the lines it hid stayed out of sight.
    func recordEditMadeWithoutAsking(_ made: (edit: CharacterEdit, sourceBeforeEdit: NSString)?, newSource: @autoclosure () -> NSString,
                                     foldedKeys: Set<String>) {
        guard !foldedKeys.isEmpty, !wasRecordedBeforeEdit, !isWaitingForScan, let made, made.sourceBeforeEdit === source else { return }
        let edit = made.edit.narrowed(before: made.sourceBeforeEdit, after: newSource())
        recordEditAboutToBeMade(at: edit.replacedRange.location, textLength: made.sourceBeforeEdit.length, foldedKeys: foldedKeys,
                                rangeOfHistoryChange: edit.replacedRange)
    }

    /// A folded heading or list item whose line was edited has a new key; the fold moves to
    /// it, as the fold belongs to the line. Returns whether the folds changed, so the note is
    /// restyled rather than left with the old section's hidden lines.
    func carryFoldsAcrossEdit(textLength: Int, foldedKeys: Set<String>) -> (changed: Bool, foldedKeys: Set<String>) {
        let previouslyFolded = foldedBeforeEdit
        foldedBeforeEdit = []
        wasRecordedBeforeEdit = false
        guard !previouslyFolded.isEmpty else { return (false, foldedKeys) }
        let lengthChange = textLength - lengthBeforeEdit
        let editLocation = editLocationBeforeEdit
        // Every fold follows its header to where the edit moved it, whatever key the header
        // has now: keys count headings of the same text, so a new "## Notes" typed above a
        // folded one took its key, and the fold jumped to the other heading.
        var keys = foldedKeys.subtracting(foldedAtAnyDepthBeforeEdit.map(\.key))
        let keysByStart = Dictionary(regions.map { region in (region.headerRange.location, region.key) }) { firstKey, _ in firstKey }
        let keysNow = Set(regions.map(\.key))
        for region in foldedAtAnyDepthBeforeEdit {
            let isMovedByEdit = editLocation < region.headerRange.location
                || (editLocation == region.headerRange.location && isPutDown(region, byInserting: lengthChange))
            let headerStart = region.headerRange.location + (isMovedByEdit ? lengthChange : 0)
            // An Undo can put moved lines back: the fold goes with its line, not to the line now in its place.
            let isStillThere = keysNow.contains(region.key)
            let movedKey = keysByStart[headerStart]
            let isAtMovedPlace = isMovedByEdit && movedKey.map { movedKey in Self.withoutCount(movedKey) == Self.withoutCount(region.key) } ?? false
            let mayHaveMovedItself = !isAtMovedPlace && rangeReplacedByHistoryChange.map { replacedRange in
                replacedRange.location <= NSMaxRange(region.headerRange) && NSMaxRange(replacedRange) >= region.headerRange.location
            } ?? false
            if isStillThere, mayHaveMovedItself {
                keys.insert(region.key)
            } else if let movedKey {
                keys.insert(movedKey)
            } else if isStillThere {
                keys.insert(region.key)
            }
        }
        var changed = keys != foldedKeys
        // A section that still folds but whose hidden text moved or changed needs restyling too.
        let stillFolded = NoteFolding.foldedRegions(in: regions, foldedKeys: keys)
        if stillFolded.map(\.hiddenRange) != previouslyFolded.map({ region in
            NSRange(location: region.hiddenRange.location + (editLocation < region.hiddenRange.location ? lengthChange : 0), length: region.hiddenRange.length)
        }) { changed = true }
        return (changed, keys)
    }

    /// A key's kind and header text, without which one of the same text it is.
    private static func withoutCount(_ key: String) -> Substring { key.prefix(upTo: key.lastIndex(of: "|") ?? key.endIndex) }

    /// Whether text put in right before `region`'s header line moved it down as it was, as a section pasted there does. Text
    /// typed at the header's start, or a new `#`, leaves the line where it starts.
    private func isPutDown(_ region: FoldableRegion, byInserting insertedLength: Int) -> Bool {
        guard insertedLength > 0, let source, region.headerRange.location + insertedLength <= source.length else { return false }
        let start = region.headerRange.location + insertedLength
        return source.lineRange(for: NSRange(location: start, length: 0)).location == start
            && regions.contains { candidate in candidate.headerRange == NSRange(location: start, length: region.headerRange.length) }
    }

    /// Where a cursor that landed in a folded section goes instead: past the section when
    /// it moved down into it, else to the end of the section's header line.
    func locationOutsideFolds(for selection: NSRange, movedFrom previousLocation: Int, textLength: Int, foldedKeys: Set<String>) -> Int? {
        guard selection.length == 0 else { return nil }
        let location = selection.location
        for region in folded(foldedKeys: foldedKeys) {
            let hasVisibleEnd = region.endLocation > NSMaxRange(region.hiddenRange)
            let isHidden = location > region.hiddenRange.location && (location < region.endLocation || (!hasVisibleEnd && location == region.endLocation))
            guard isHidden else { continue }
            // A tap lands in the hidden text's collapsed lines, which sit at the end of the
            // header line; the arrow keys move from the header past the section.
            let movedDownByOneLine = previousLocation == region.hiddenRange.location
            return movedDownByOneLine && hasVisibleEnd && region.endLocation <= textLength ? region.endLocation : region.hiddenRange.location
        }
        return nil
    }

    /// The edit that replaces `range` with `replacement`, when it is made on a folded section
    /// rather than typed: Return at the end of a folded line starts a line after the section.
    func newLineAfterFoldedSection(replacing range: NSRange, with replacement: String, in text: String, foldedKeys: Set<String>) -> MarkdownTextEdit? {
        guard replacement == "\n", range.length == 0,
              let region = folded(foldedKeys: foldedKeys).first(where: { region in region.hiddenRange.location == range.location }) else { return nil }
        return NoteFolding.newLineAfterFoldedSection(region, in: text)
    }

    /// The folds to take off before an edit of `range` is made, which reaches into what they
    /// hide; nothing is typed into, or deleted from, text that cannot be seen.
    func foldsTouched(byEditReplacing range: NSRange, foldedKeys: Set<String>) -> [FoldableRegion] {
        let folded = folded(foldedKeys: foldedKeys)
        guard folded.contains(where: { region in NoteFolding.edit(replacing: range, touchesHiddenTextOf: region) }) else { return [] }
        return folded.filter { region in
            NSIntersectionRange(NSRange(location: region.hiddenRange.location, length: region.endLocation - region.hiddenRange.location), range).length > 0
                || NSLocationInRange(range.location, region.hiddenRange)
        }
    }
}
