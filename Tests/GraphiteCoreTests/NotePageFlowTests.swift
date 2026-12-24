/**
 * File: NotePageFlowTests.swift
 * -----------------------------
 * Layer: Tests
 * Description: Where NotePageFlow puts a note's blocks on pages: breaks between blocks, headings kept with what
 *              follows, lists and tables divided between items, tall blocks cut only in gaps, pictures scaled.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import XCTest
@testable import GraphiteCore

final class NotePageFlowTests: XCTestCase {
    /// Blocks whose parts have the given heights, drawn with `header` above any run of them,
    /// and whose gaps between lines are at `cuts`.
    private struct Sizes {
        var unitHeights: [[Double]]
        var headers: [Double] = []
        var cuts: [[Double]] = []

        var measurements: NotePageFlow.Measurements {
            NotePageFlow.Measurements(height: { blockIndex, units in
                (headers.indices.contains(blockIndex) ? headers[blockIndex] : 0) + unitHeights[blockIndex][units].reduce(0, +)
            }, cutOffsets: { blockIndex, _ in cuts.indices.contains(blockIndex) ? cuts[blockIndex] : [] })
        }
    }

    private func block(units: Int = 1, heading: Bool = false, picture: Bool = false) -> NotePageFlow.Block {
        NotePageFlow.Block(unitCount: units, spacingBefore: 10, keepsWithNext: heading, scalesToFit: picture)
    }

    func testBlocksThatFitStayOnOnePageWithTheirSpacing() async {
        let sizes = Sizes(unitHeights: [[100], [200], [50]])
        let placements = await NotePageFlow.placements(of: [block(), block(), block()], pageHeight: 500, measurements: sizes.measurements)
        XCTAssertEqual(placements.map(\.pageIndex), [0, 0, 0])
        XCTAssertEqual(placements.map(\.top), [0, 110, 320])
    }

    func testABlockThatDoesNotFitStartsTheNextPageWhole() async {
        let sizes = Sizes(unitHeights: [[300], [250]])
        let placements = await NotePageFlow.placements(of: [block(), block()], pageHeight: 500, measurements: sizes.measurements)
        XCTAssertEqual(placements.map(\.pageIndex), [0, 1])
        XCTAssertEqual(placements[1].top, 0, "No spacing above the first block of a page.")
        XCTAssertEqual(placements[1].sliceTop, 0)
        XCTAssertEqual(placements[1].sliceBottom, 250, "Drawn whole, not cut.")
    }

    func testAHeadingIsNeverLastOnAPage() async {
        let sizes = Sizes(unitHeights: [[400], [40], [100]])
        let placements = await NotePageFlow.placements(of: [block(), block(heading: true), block()], pageHeight: 500, measurements: sizes.measurements)
        XCTAssertEqual(placements.map(\.pageIndex), [0, 1, 1], "The heading fits after the first block, the paragraph does not; both move.")
    }

    func testAHeadingNeedsOnlyTheFirstItemOfADividedBlockOnItsPage() async {
        let sizes = Sizes(unitHeights: [[300], [40], [30, 30, 30, 30, 30, 30]])
        let placements = await NotePageFlow.placements(of: [block(), block(heading: true), block(units: 6)], pageHeight: 500, measurements: sizes.measurements)
        XCTAssertEqual(placements[1].pageIndex, 0, "The heading stays: the list's first items fit under it.")
        XCTAssertEqual(placements[2].pageIndex, 0)
        XCTAssertEqual(placements[2].units, 0..<4, "300 + 10 + 40 + 10 + 4 × 30 = 480.")
        XCTAssertEqual(placements[3].units, 4..<6)
        XCTAssertEqual(placements[3].pageIndex, 1)
    }

    func testHeadingsInARowStayWithTheTextAfterThem() async {
        let sizes = Sizes(unitHeights: [[380], [40], [30], [100]])
        let blocks = [block(), block(heading: true), block(heading: true), block()]
        let placements = await NotePageFlow.placements(of: blocks, pageHeight: 500, measurements: sizes.measurements)
        XCTAssertEqual(placements.map(\.pageIndex), [0, 1, 1, 1])
    }

    func testAListIsDividedBetweenItemsToFillThePage() async {
        let sizes = Sizes(unitHeights: [[300], Array(repeating: 40, count: 10)])
        let placements = await NotePageFlow.placements(of: [block(), block(units: 10)], pageHeight: 500, measurements: sizes.measurements)
        XCTAssertEqual(placements.count, 3)
        XCTAssertEqual(placements[1].units, 0..<4, "300 + 10 + 4 × 40 = 470 fits, a fifth item would not.")
        XCTAssertEqual(placements[1].pageIndex, 0)
        XCTAssertEqual(placements[2].units, 4..<10)
        XCTAssertEqual(placements[2].pageIndex, 1)
        XCTAssertEqual(placements[2].top, 0)
    }

    func testATableRepeatsItsHeaderOnEachPageItSpans() async {
        let sizes = Sizes(unitHeights: [Array(repeating: 50, count: 20)], headers: [30])
        let placements = await NotePageFlow.placements(of: [block(units: 20)], pageHeight: 500, measurements: sizes.measurements)
        XCTAssertEqual(placements.map(\.units), [0..<9, 9..<18, 18..<20], "30 + 9 × 50 = 480 per page.")
        XCTAssertTrue(placements.allSatisfy { placement in placement.height <= 500 })
    }

    func testATextTallerThanAPageIsCutInItsLowestGapThatFits() async {
        let sizes = Sizes(unitHeights: [[1_100]], cuts: [[180, 470, 520, 960, 1_050]])
        let placements = await NotePageFlow.placements(of: [block()], pageHeight: 500, measurements: sizes.measurements)
        XCTAssertEqual(placements.map(\.sliceTop), [0, 470, 960])
        XCTAssertEqual(placements.map(\.sliceBottom), [470, 960, 1_100])
        XCTAssertEqual(placements.map(\.pageIndex), [0, 1, 2])
    }

    func testATallTextAfterOtherBlocksStartsOnAPageOfItsOwn() async {
        let sizes = Sizes(unitHeights: [[100], [900]], cuts: [[], [450, 800]])
        let placements = await NotePageFlow.placements(of: [block(), block()], pageHeight: 500, measurements: sizes.measurements)
        XCTAssertEqual(placements.map(\.pageIndex), [0, 1, 2])
        XCTAssertEqual(placements[1].sliceBottom, 450)
    }

    /// A part taller than a page is cut whichever page it starts on, so it starts in the room left after other
    /// blocks when one of its gaps fits there, as a row of pictures does, rather than leaving that room empty
    /// (HUNT-408).
    func testATextTallerThanAPageStartsInTheRoomLeftWhenAGapFitsThere() async {
        let sizes = Sizes(unitHeights: [[100], [900]], cuts: [[], [250, 380, 600, 800]])
        let placements = await NotePageFlow.placements(of: [block(), block()], pageHeight: 500, measurements: sizes.measurements)
        XCTAssertEqual(placements.map(\.pageIndex), [0, 0, 1, 2])
        XCTAssertEqual(placements.map(\.sliceTop), [0, 0, 380, 800])
        XCTAssertEqual(placements.map(\.sliceBottom), [100, 380, 800, 900])
        for placement in placements { XCTAssertLessThanOrEqual(placement.top + placement.height, 500) }
    }

    /// A block that fits a page of its own is still moved there whole rather than cut.
    func testABlockThatFitsAPageIsNotCutToFillTheRoomLeft() async {
        let sizes = Sizes(unitHeights: [[300], [450]], cuts: [[], [100, 200]])
        let placements = await NotePageFlow.placements(of: [block(), block()], pageHeight: 500, measurements: sizes.measurements)
        XCTAssertEqual(placements.map(\.pageIndex), [0, 1])
        XCTAssertEqual(placements.last?.sliceTop, 0)
    }

    func testWithoutAGapTheCutFillsThePage() async {
        let sizes = Sizes(unitHeights: [[1_200]])
        let placements = await NotePageFlow.placements(of: [block()], pageHeight: 500, measurements: sizes.measurements)
        XCTAssertEqual(placements.map(\.sliceBottom), [500, 1_000, 1_200])
    }

    func testAPictureTallerThanAPageIsScaledDownOnAPageOfItsOwn() async {
        let sizes = Sizes(unitHeights: [[100], [1_000]])
        let placements = await NotePageFlow.placements(of: [block(), block(picture: true)], pageHeight: 500, measurements: sizes.measurements)
        XCTAssertEqual(placements[1].pageIndex, 1)
        XCTAssertEqual(placements[1].scale, 0.5)
        XCTAssertEqual(placements[1].height, 500)
    }

    func testAPictureThatFitsAPageMovesWholeAndUnscaled() async {
        let sizes = Sizes(unitHeights: [[300], [400]])
        let placements = await NotePageFlow.placements(of: [block(), block(picture: true)], pageHeight: 500, measurements: sizes.measurements)
        XCTAssertEqual(placements[1].pageIndex, 1)
        XCTAssertEqual(placements[1].scale, 1)
    }

    /// A note that began with a tall photo or a PDF's page printed its title alone on the first page (HUNT-701).
    func testAPictureThatNeedsAWholePageIsScaledBelowItsHeading() async {
        for pictureHeight in [1_000.0, 480] {
            let sizes = Sizes(unitHeights: [[300], [40], [pictureHeight]])
            let placements = await NotePageFlow.placements(of: [block(), block(heading: true), block(picture: true)], pageHeight: 500,
                                                           measurements: sizes.measurements)
            XCTAssertEqual(placements.map(\.pageIndex), [0, 1, 1], "The heading moves to a new page and the picture is below it.")
            XCTAssertEqual(placements[2].top, 50)
            XCTAssertEqual(placements[2].height, 450, accuracy: 0.0001, "Scaled into the room below the heading.")
        }
    }

    /// The title stayed alone on the first page while a heading under it moved on with the picture.
    func testATitleAHeadingAndATallPictureShareAPage() async {
        let sizes = Sizes(unitHeights: [[60], [40], [1_000]])
        let placements = await NotePageFlow.placements(of: [block(heading: true), block(heading: true), block(picture: true)], pageHeight: 500,
                                                       measurements: sizes.measurements)
        XCTAssertEqual(placements.map(\.pageIndex), [0, 0, 0])
        XCTAssertEqual(placements[2].top + placements[2].height, 500, accuracy: 0.0001)
    }

    /// A diagram that filled nearly a page went to the next one and left its heading, or the note's title, alone.
    func testADiagramNearlyAsTallAsAPageStaysBelowItsHeading() async {
        for headingHeights in [[40.0], [60, 40]] {
            let sizes = Sizes(unitHeights: headingHeights.map { height in [height] } + [[480], [20]])
            let blocks = headingHeights.map { _ in block(heading: true) } + [block(), block()]
            let placements = await NotePageFlow.placements(of: blocks, pageHeight: 500, measurements: sizes.measurements)
            let diagram = placements[headingHeights.count]
            XCTAssertEqual(placements.map(\.pageIndex), headingHeights.map { _ in 0 } + [0, 1])
            XCTAssertEqual(diagram.top + diagram.height, 500, accuracy: 0.0001, "Scaled into the room below.")
        }
    }

    func testAnItemTallerThanAPageIsCutInItsGaps() async {
        // The first item leaves too little room for the tall one to begin below it.
        let sizes = Sizes(unitHeights: [[420, 800, 100]], cuts: [[300, 450, 700]])
        let placements = await NotePageFlow.placements(of: [block(units: 3)], pageHeight: 500, measurements: sizes.measurements)
        XCTAssertEqual(placements.first?.units, 0..<1)
        XCTAssertTrue(placements.allSatisfy { placement in placement.height <= 500 })
        let secondItemSlices = placements.filter { placement in placement.units == 1..<2 }
        XCTAssertEqual(secondItemSlices.first?.sliceBottom, 450, "Cut in its lowest gap that fits a page.")
        XCTAssertEqual(placements.last?.units, 1..<3, "The rest of the tall item and the item after it fit the last page together.")
        XCTAssertEqual(placements.last?.sliceTop, 450)
    }

    func testNoPageIsEverFilledPastItsHeight() async {
        let sizes = Sizes(unitHeights: [[120], [40], [30, 60, 90, 20, 70], [700], [45], [300]], cuts: [[], [], [], [330, 640], [], []])
        let blocks = [block(), block(heading: true), block(units: 5), block(), block(heading: true), block()]
        let placements = await NotePageFlow.placements(of: blocks, pageHeight: 400, measurements: sizes.measurements)
        for placement in placements { XCTAssertLessThanOrEqual(placement.top + placement.height, 400.0001) }
        let lastOnEachPage = Dictionary(grouping: placements, by: \.pageIndex).values.compactMap { page in
            page.max { first, second in first.top < second.top }
        }
        XCTAssertFalse(lastOnEachPage.contains { placement in blocks[placement.blockIndex].keepsWithNext && placement.blockIndex < blocks.count - 1 })
    }

    func testAPageWithNoHeightPlacesNothing() async {
        let placements = await NotePageFlow.placements(of: [block()], pageHeight: 0, measurements: Sizes(unitHeights: [[10]]).measurements)
        XCTAssertEqual(placements, [])
    }

    /// A part of an embedded note or a callout, cut at a page's end, was gone on with inside the whole rest of the block. With
    /// a table too wide for the column further down, that rest is drawn smaller: the place of the cut was past most of it,
    /// and what was in between was on no page.
    func testThePartsAfterACutPartAreAllPlacedWhenOneOfThemIsDrawnSmaller() async {
        let heights: [Double] = [900, 200, 300]
        /// The last part is twice as wide as the column.
        func scale(_ units: Range<Int>) -> Double { units.contains(2) ? 0.5 : 1 }
        let measurements = NotePageFlow.Measurements(height: { _, units in heights[units].reduce(0, +) * scale(units) }, cutOffsets: { _, _ in [450] },
                                                     fittingScale: { _, units in scale(units) })
        let placements = await NotePageFlow.placements(of: [block(units: 3)], pageHeight: 500, measurements: measurements)
        XCTAssertEqual(placements.map(\.units), [0..<1, 0..<1, 1..<3])
        XCTAssertEqual(placements.map(\.sliceTop), [0, 450, 0])
        XCTAssertEqual(placements.map(\.sliceBottom), [450, 900, 250], "The first part to its end, then the parts after it.")
        XCTAssertEqual(placements.map(\.pageIndex), [0, 1, 2])
    }

    /// The rest of a callout, drawn in one, can break the lines above the cut elsewhere, as beside a wide table: gone on with at
    /// the place of the cut, it showed lines again, or left some out.
    func testTheRestIsNotDrawnInOneWhenItsLinesStandElsewhere() async {
        let heights: [Double] = [900, 200]
        func placements(shiftOfRest: Double) async -> [NotePageFlow.Placement] {
            let measurements = NotePageFlow.Measurements(height: { _, units in heights[units].reduce(0, +) + (units.count > 1 ? shiftOfRest : 0) },
                                                         cutOffsets: { _, units in [300, 450, 700].map { gap in gap + (units.count > 1 ? shiftOfRest : 0) } })
            return await NotePageFlow.placements(of: [block(units: 2)], pageHeight: 700, measurements: measurements)
        }
        let same = await placements(shiftOfRest: 0)
        XCTAssertEqual(same.map(\.units), [0..<1, 0..<2], "The box goes on in one piece.")
        let shifted = await placements(shiftOfRest: 20)
        XCTAssertEqual(shifted.map(\.units), [0..<1, 0..<1, 1..<2])
        XCTAssertEqual(shifted.map(\.sliceTop), [0, 700, 0], "The first part to its end, then the part after it.")
    }

    /// A part taller than a page, as a callout in an embedded note, is cut wherever it begins: moved to a page of its own below
    /// parts that fit, it left most of their page empty.
    func testAPartTallerThanAPageBeginsBelowThePartsAboveIt() async {
        let heights: [Double] = [100, 900]
        let measurements = NotePageFlow.Measurements(height: { _, units in heights[units].reduce(0, +) },
                                                     cutOffsets: { _, units in Array(stride(from: 50, to: heights[units].reduce(0, +), by: 100)) })
        let placements = await NotePageFlow.placements(of: [block(units: 2)], pageHeight: 600, measurements: measurements)
        XCTAssertEqual(placements.map(\.units), [0..<2, 0..<2])
        XCTAssertEqual(placements.map(\.sliceBottom), [550, 1000])
        XCTAssertEqual(placements.map(\.pageIndex), [0, 1])
    }

    /// A long code block or list in a callout went to the next page whole, and left much of the page before it empty.
    func testAPartMadeOfItemsIsCutWhenMuchOfThePageWouldStayEmpty() async {
        func placements(firstPartHeight: Double, isDivisible: Bool) async -> [NotePageFlow.Placement] {
            let heights = [firstPartHeight, 400, 50]
            let measurements = NotePageFlow.Measurements(height: { _, units in heights[units].reduce(0, +) },
                                                         cutOffsets: { _, units in Array(stride(from: 20, to: heights[units].reduce(0, +), by: 20)) },
                                                         isDivisible: { _, unit in isDivisible && unit == 1 })
            return await NotePageFlow.placements(of: [block(units: 3)], pageHeight: 500, measurements: measurements)
        }
        let halfFull = await placements(firstPartHeight: 250, isDivisible: true)
        XCTAssertEqual(halfFull.map(\.pageIndex), [0, 1], "It begins below the first part, in the same box.")
        XCTAssertEqual(halfFull.map(\.units), [0..<2, 0..<3])
        XCTAssertEqual(halfFull.map(\.sliceTop), [0, 500], "It goes on where it was cut.")
        XCTAssertEqual(halfFull.map(\.sliceBottom), [500, 700])
        let nearlyFull = await placements(firstPartHeight: 420, isDivisible: true)
        XCTAssertEqual(nearlyFull.map(\.pageIndex), [0, 1], "For little room it is not cut.")
        let paragraph = await placements(firstPartHeight: 250, isDivisible: false)
        XCTAssertEqual(paragraph.map(\.pageIndex), [0, 1], "A paragraph or a diagram stays in one piece.")
    }
}
