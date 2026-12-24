/**
 * File: NotePageFlow.swift
 * ------------------------
 * Layer: Core
 * Description: Lays a note's blocks out on pages for a PDF: page breaks between blocks, a heading kept with what
 *              follows it, a list, table, code block or callout divided between its items, and a block taller than
 *              a page cut only where no line is, or scaled to fit for a picture.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */

import Foundation

/// Decides where each block of a note goes on the pages of a PDF. It measures nothing
/// itself: heights and the places a block may be cut come from `Measurements`, so the
/// decisions are tested with plain numbers.
public enum NotePageFlow {
    /// One block of the note, in reading order.
    public struct Block: Equatable, Sendable {
        /// Items the block can be divided between (a list's items, a table's rows, a code
        /// block's lines, a callout's blocks); 1 for a block that is never divided.
        public let unitCount: Int
        /// The room above the block when something is above it on its page.
        public let spacingBefore: Double
        /// A heading, which never ends a page.
        public let keepsWithNext: Bool
        /// A picture, which is scaled down to fit a page rather than cut.
        public let scalesToFit: Bool

        public init(unitCount: Int = 1, spacingBefore: Double, keepsWithNext: Bool = false, scalesToFit: Bool = false) {
            self.unitCount = max(1, unitCount)
            self.spacingBefore = spacingBefore
            self.keepsWithNext = keepsWithNext
            self.scalesToFit = scalesToFit
        }
    }

    /// What the flow asks of the drawn blocks; drawing a block to measure it may take turns
    /// of the main actor, so the answers are awaited.
    public struct Measurements {
        /// The height of a block drawn with only `units` of its items.
        public let height: (_ blockIndex: Int, _ units: Range<Int>) async -> Double
        /// Offsets from the top of a block drawn with `units`, at which it can be cut
        /// without cutting through a line of text, in increasing order.
        public let cutOffsets: (_ blockIndex: Int, _ units: Range<Int>) async -> [Double]
        /// How much smaller a block is drawn with `units` so that it fits the column, which its heights and offsets have in
        /// them: one that holds a table too wide for the column is, without the table it is not.
        public let fittingScale: (_ blockIndex: Int, _ units: Range<Int>) async -> Double
        /// Whether one item of a block is made of items itself, as a list or code block in a callout: it goes on over the page's
        /// end, as it does outside the callout, rather than leave much of the page empty.
        public let isDivisible: (_ blockIndex: Int, _ unit: Int) -> Bool

        public init(height: @escaping (_ blockIndex: Int, _ units: Range<Int>) async -> Double,
                    cutOffsets: @escaping (_ blockIndex: Int, _ units: Range<Int>) async -> [Double],
                    fittingScale: @escaping (_ blockIndex: Int, _ units: Range<Int>) async -> Double = { _, _ in 1 },
                    isDivisible: @escaping (_ blockIndex: Int, _ unit: Int) -> Bool = { _, _ in false }) {
            self.height = height
            self.cutOffsets = cutOffsets
            self.fittingScale = fittingScale
            self.isDivisible = isDivisible
        }
    }

    /// A block, or part of one, on a page: the block drawn with `units`, of which the band
    /// from `sliceTop` to `sliceBottom` shows, scaled by `scale`, `top` below the top of
    /// the page's text.
    public struct Placement: Equatable, Sendable {
        public let blockIndex: Int
        public let units: Range<Int>
        public let sliceTop: Double
        public let sliceBottom: Double
        public let scale: Double
        public let pageIndex: Int
        public let top: Double

        public var height: Double { (sliceBottom - sliceTop) * scale }
    }

    /// Where every block goes, page by page. It runs on the caller's actor, where the
    /// measurements draw the blocks (`nonisolated(nonsending)`).
    /// - Parameter pageHeight: The height of a page's text, in the units of the measurements.
    nonisolated(nonsending) public static func placements(of blocks: [Block], pageHeight: Double, measurements: Measurements) async -> [Placement] {
        guard pageHeight > 0 else { return [] }
        var flow = Flow(blocks: blocks, pageHeight: pageHeight, measurements: measurements)
        for blockIndex in blocks.indices { await flow.place(blockIndex) }
        return flow.placements
    }

    /// The flow's state while it places blocks: the page being filled and how far down it is.
    private struct Flow {
        let blocks: [Block]
        let pageHeight: Double
        let measurements: Measurements
        var placements: [Placement] = []
        var pageIndex = 0
        /// How far down the current page's text is filled; 0 on an empty page.
        var filledHeight: Double = 0

        var isPageEmpty: Bool { filledHeight == 0 }
        var availableHeight: Double { pageHeight - filledHeight }

        mutating func startNewPage() {
            pageIndex += 1
            filledHeight = 0
        }

        mutating func append(_ blockIndex: Int, units: Range<Int>, sliceTop: Double, sliceBottom: Double, scale: Double = 1) {
            let spacing = isPageEmpty ? 0 : blocks[blockIndex].spacingBefore
            let placement = Placement(blockIndex: blockIndex, units: units, sliceTop: sliceTop, sliceBottom: sliceBottom, scale: scale,
                                      pageIndex: pageIndex, top: filledHeight + spacing)
            placements.append(placement)
            filledHeight = placement.top + placement.height
        }

        /// What is left of a block to place: its parts from `firstUnit`, the first `cutUnitCount` of them drawn in one and
        /// already shown down to `shownOffset` when they were cut.
        struct Remainder {
            var firstUnit = 0
            var cutUnitCount = 1
            var shownOffset: Double = 0

            var cutUnits: Range<Int> { firstUnit..<(firstUnit + cutUnitCount) }
        }

        /// Places one block, over as many pages as it needs.
        nonisolated(nonsending) mutating func place(_ blockIndex: Int) async {
            var remainder = Remainder()
            while remainder.firstUnit < blocks[blockIndex].unitCount {
                guard let next = await placeWhatFits(of: blockIndex, remainder) else { return }
                remainder = next
            }
        }

        /// Places as much of the rest of the block as the page takes; nil once it is all placed.
        nonisolated(nonsending) mutating func placeWhatFits(of blockIndex: Int, _ remainder: Remainder) async -> Remainder? {
            let block = blocks[blockIndex]
            let remainingUnits = remainder.firstUnit..<block.unitCount
            let spacing = isPageEmpty ? 0 : block.spacingBefore
            let remainingHeight = await measurements.height(blockIndex, remainingUnits)
            if block.keepsWithNext, !isPageEmpty, remainder.firstUnit == 0,
               spacing + remainingHeight + (await leadingHeight(after: blockIndex, scalesPictures: holdsOnlyHeadings)) > availableHeight {
                startNewPage()
                return remainder
            }
            if spacing + remainingHeight - remainder.shownOffset <= availableHeight, await continuesTheCutPart(of: blockIndex, remainder) {
                append(blockIndex, units: remainingUnits, sliceTop: remainder.shownOffset, sliceBottom: remainingHeight)
                return nil
            }
            if block.scalesToFit, block.unitCount == 1 {
                placeScaled(blockIndex, height: remainingHeight)
                return nil
            }
            if remainder.shownOffset == 0, remainingUnits.count > 1 {
                let fittingCount = await largestFittingUnitCount(blockIndex, from: remainder.firstUnit, availableHeight: availableHeight - spacing)
                if fittingCount > 0 {
                    let fittingUnits = remainder.firstUnit..<(remainder.firstUnit + fittingCount)
                    if let cut = await cutInRoom(below: fittingUnits, of: blockIndex, room: availableHeight - spacing) {
                        let cutUnits = remainder.firstUnit..<(fittingUnits.upperBound + 1)
                        append(blockIndex, units: cutUnits, sliceTop: 0, sliceBottom: cut)
                        startNewPage()
                        return Remainder(firstUnit: remainder.firstUnit, cutUnitCount: cutUnits.count, shownOffset: cut)
                    }
                    append(blockIndex, units: fittingUnits, sliceTop: 0, sliceBottom: await measurements.height(blockIndex, fittingUnits))
                    startNewPage()
                    return Remainder(firstUnit: fittingUnits.upperBound)
                }
            }
            guard isPageEmpty else {
                if remainder.firstUnit == 0, remainder.shownOffset == 0, let next = await placeFirstPartBelowHeadings(of: blockIndex, spacing: spacing) {
                    return next
                }
                if let cut = await lowestCutInRoomLeft(of: blockIndex, remainder, spacing: spacing) {
                    append(blockIndex, units: remainder.cutUnits, sliceTop: remainder.shownOffset, sliceBottom: cut)
                    startNewPage()
                    return Remainder(firstUnit: remainder.firstUnit, cutUnitCount: remainder.cutUnitCount, shownOffset: cut)
                }
                startNewPage()
                return remainder
            }
            return await placeUnitAloneOnPage(of: blockIndex, remainder)
        }

        /// Whether the rest of the block, drawn in one, goes on where its first part was cut. Not when another part of it is
        /// too wide for the column: the rest is drawn smaller than the part alone was, or its lines are broken elsewhere, and
        /// the place of the cut is then somewhere else in it, past much of the text or before lines already shown.
        nonisolated(nonsending) func continuesTheCutPart(of blockIndex: Int, _ remainder: Remainder) async -> Bool {
            guard remainder.shownOffset > 0 else { return true }
            let part = remainder.cutUnits, rest = remainder.firstUnit..<blocks[blockIndex].unitCount
            guard part != rest else { return true }
            guard await measurements.fittingScale(blockIndex, part) == measurements.fittingScale(blockIndex, rest) else { return false }
            let gapsOfPart = await gaps(of: blockIndex, part, above: remainder.shownOffset)
            let gapsOfRest = await gaps(of: blockIndex, rest, above: remainder.shownOffset)
            return gapsOfPart.count == gapsOfRest.count
                && zip(gapsOfPart, gapsOfRest).allSatisfy { gapOfPart, gapOfRest in abs(gapOfPart - gapOfRest) <= Self.gapTolerance }
        }

        /// The gaps between the lines of a drawn part above `offset`, without the gap at `offset` itself, whose lower edge can
        /// be the end of the part.
        nonisolated(nonsending) private func gaps(of blockIndex: Int, _ units: Range<Int>, above offset: Double) async -> [Double] {
            await measurements.cutOffsets(blockIndex, units).filter { gap in gap < offset - Self.gapTolerance }
        }

        /// On a page of headings only, the block's first part (a diagram, one long paragraph) that would fit a page of its own
        /// is scaled into the room left: moved on, it left its heading alone on the page. Nil when it is taller than a page,
        /// or little room is left.
        nonisolated(nonsending) mutating func placeFirstPartBelowHeadings(of blockIndex: Int, spacing: Double) async -> Remainder? {
            let room = availableHeight - spacing
            guard holdsOnlyHeadings, room >= pageHeight * Self.leastShareBelowHeading else { return nil }
            let height = await measurements.height(blockIndex, 0..<1)
            guard height <= pageHeight else { return nil }
            append(blockIndex, units: 0..<1, sliceTop: 0, sliceBottom: height, scale: min(1, room / height))
            if blocks[blockIndex].unitCount > 1 { startNewPage() }
            return Remainder(firstUnit: 1)
        }

        /// Where the next part, when it is taller than a whole page and so is cut whichever page
        /// it starts on, can first be cut in the room left on this page: its lowest gap that
        /// fits. Moved to a page of its own, a row of pictures taller than a page left the page
        /// before it empty, and a section dropped on a page, which shows only its first page,
        /// showed none of its pictures (HUNT-408). So is one that fits a page but is made of items itself, when the room left
        /// is much of the page. Nil for any other part that fits a page, and when no gap fits.
        nonisolated(nonsending) func lowestCutInRoomLeft(of blockIndex: Int, _ remainder: Remainder, spacing: Double) async -> Double? {
            let unit = remainder.cutUnits
            let room = availableHeight - spacing
            let mayBeCut = room >= pageHeight * Self.leastShareLeftToCut && measurements.isDivisible(blockIndex, remainder.firstUnit)
            let height = await measurements.height(blockIndex, unit) - remainder.shownOffset
            guard mayBeCut || height > pageHeight else { return nil }
            return await measurements.cutOffsets(blockIndex, unit).last { offset in
                offset > remainder.shownOffset && offset <= remainder.shownOffset + room
            }
        }

        /// Where the part after `fittingUnits`, the last that fit in `room`, is cut to fill the page: the part is made of items
        /// itself (`Measurements.isDivisible`), as the code block or list that ends a callout, or is taller than a page and so is
        /// cut anyway, and moved on it would leave much of the page empty. Nil for any other part, and for one that would make the
        /// parts above it smaller, as a wide table does.
        nonisolated(nonsending) func cutInRoom(below fittingUnits: Range<Int>, of blockIndex: Int, room: Double) async -> Double? {
            let filledHeight = await measurements.height(blockIndex, fittingUnits)
            guard room - filledHeight >= pageHeight * Self.leastShareLeftToCut else { return nil }
            let isCutAnyway = await measurements.height(blockIndex, fittingUnits.upperBound..<(fittingUnits.upperBound + 1)) > pageHeight
            guard isCutAnyway || measurements.isDivisible(blockIndex, fittingUnits.upperBound) else { return nil }
            let cutUnits = fittingUnits.lowerBound..<(fittingUnits.upperBound + 1)
            guard await measurements.fittingScale(blockIndex, cutUnits) == measurements.fittingScale(blockIndex, fittingUnits) else { return nil }
            return await measurements.cutOffsets(blockIndex, cutUnits).last { offset in offset > filledHeight && offset <= room }
        }

        /// Alone on a page, the next part is still taller than the page: it is cut where no
        /// line is, as low on the page as it can be.
        nonisolated(nonsending) mutating func placeUnitAloneOnPage(of blockIndex: Int, _ remainder: Remainder) async -> Remainder {
            let unit = remainder.cutUnits
            let unitHeight = await measurements.height(blockIndex, unit)
            if unitHeight - remainder.shownOffset <= pageHeight {
                append(blockIndex, units: unit, sliceTop: remainder.shownOffset, sliceBottom: unitHeight)
                return Remainder(firstUnit: unit.upperBound)
            }
            let lowestCut = await measurements.cutOffsets(blockIndex, unit).last { offset in
                offset > remainder.shownOffset && offset <= remainder.shownOffset + pageHeight
            }
            // With no place free of text, the page is filled: a line is cut only then.
            let cut = lowestCut ?? remainder.shownOffset + pageHeight
            append(blockIndex, units: unit, sliceTop: remainder.shownOffset, sliceBottom: cut)
            startNewPage()
            return Remainder(firstUnit: remainder.firstUnit, cutUnitCount: remainder.cutUnitCount, shownOffset: cut)
        }

        /// The least share of a page a picture is scaled into below its heading: with less, it would be too small to read.
        static let leastShareBelowHeading = 0.5

        /// How far apart, in points, the same gap of two drawings can be found: about a pixel of the pictures searched.
        static let gapTolerance = 0.5

        /// The least share of a page left empty for which a part that would fit the next page is cut.
        static let leastShareLeftToCut = 0.2

        /// Whether nothing but headings is on the page being filled.
        var holdsOnlyHeadings: Bool {
            !isPageEmpty && placements.reversed().prefix { placement in placement.pageIndex == pageIndex }
                .allSatisfy { placement in blocks[placement.blockIndex].keepsWithNext }
        }

        /// A picture taller than the room left: below its heading when the page holds nothing else, otherwise on a page of
        /// its own; scaled down to the room it is given.
        mutating func placeScaled(_ blockIndex: Int, height: Double) {
            let roomBelowHeading = availableHeight - blocks[blockIndex].spacingBefore
            if holdsOnlyHeadings, roomBelowHeading >= pageHeight * Self.leastShareBelowHeading {
                // The heading was given this page for the picture: moved on, the picture left the note's title alone on its page.
                append(blockIndex, units: 0..<1, sliceTop: 0, sliceBottom: height, scale: min(1, roomBelowHeading / height))
                return
            }
            if !isPageEmpty { startNewPage() }
            let scale = height > pageHeight ? pageHeight / height : 1
            append(blockIndex, units: 0..<1, sliceTop: 0, sliceBottom: height, scale: scale)
        }

        /// The most items of the block, from `firstUnit`, that fit in `availableHeight`;
        /// heights grow with the number of items, so it is found by halving.
        nonisolated(nonsending) func largestFittingUnitCount(_ blockIndex: Int, from firstUnit: Int, availableHeight: Double) async -> Int {
            var fitting = 0
            var notFitting = blocks[blockIndex].unitCount - firstUnit
            while notFitting - fitting > 1 {
                let candidate = (fitting + notFitting) / 2
                if await measurements.height(blockIndex, firstUnit..<(firstUnit + candidate)) <= availableHeight {
                    fitting = candidate
                } else {
                    notFitting = candidate
                }
            }
            return fitting
        }

        /// The room what follows a heading needs on the heading's page: its spacing and the
        /// first part of the next block that cannot be divided (its first item, its first
        /// lines, or all of it), with the next heading's own followers; never more than a page.
        /// - Parameter scalesPictures: On a page of headings only, a picture, or a part that fits a page, is scaled into the
        ///   room left (`placeScaled`, `placeFirstPartBelowHeadings`): a heading under the note's title stays there with it.
        nonisolated(nonsending) func leadingHeight(after blockIndex: Int, scalesPictures: Bool) async -> Double {
            let nextIndex = blockIndex + 1
            guard blocks.indices.contains(nextIndex) else { return 0 }
            let next = blocks[nextIndex]
            let firstUnit = 0..<1
            var leading = await measurements.height(nextIndex, firstUnit)
            if leading > pageHeight, next.unitCount == 1, !next.scalesToFit {
                leading = await measurements.cutOffsets(nextIndex, firstUnit).first ?? pageHeight
            }
            if scalesPictures, next.scalesToFit || leading <= pageHeight { leading = min(leading, pageHeight * Self.leastShareBelowHeading) }
            if next.keepsWithNext { leading += await leadingHeight(after: nextIndex, scalesPictures: scalesPictures) }
            return min(next.spacingBefore + leading, pageHeight)
        }
    }
}
