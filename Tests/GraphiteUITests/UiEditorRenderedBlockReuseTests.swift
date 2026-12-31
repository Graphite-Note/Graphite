/**
 * File: UiEditorRenderedBlockReuseTests.swift
 * -------------------------------------------
 * Layer: Tests
 * Description: Reusing Live Preview's rendered block views, refreshing only the blocks that read the index after a save,
 *              and heights shared between editors.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.6
 * Date: 22/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI

/// Reusing rendered blocks' views (P8), refreshing only the blocks that read the index
/// after a save (P39), and heights shared between editors (P43).
@MainActor
final class UiEditorRenderedBlockReuseTests: XCTestCase {
    private let note = """
    ---
    title: Reuse
    ---
    | a | b |
    | - | - |
    | 1 | 2 |

    $$
    x^2
    $$

    ![[Diagram.png]]

    ![[Lecture.m4a]]

    > [!note] Callout
    > Body

    ```base
    views: []
    ```

    ---
    """ as NSString

    private var blocks: [LivePreviewBlock] { LivePreviewBlockScanner.blocks(in: note) }

    private func key(ofBlockAt index: Int) -> LivePreviewBlockKey {
        LivePreviewBlockKey.keys(for: blocks)[index]
    }

    private var databaseDirectory: URL?

    override func tearDown() async throws {
        if let databaseDirectory { try? FileManager.default.removeItem(at: databaseDirectory) }
        databaseDirectory = nil
        try await super.tearDown()
    }

    private func environment(indexVersion: Int = 0, textSize: Double = 17, isIndexComplete: Bool = false) throws -> LivePreviewEnvironment {
        let root = FileManager.default.temporaryDirectory
        let directory = databaseDirectory ?? root.appendingPathComponent("Index-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        databaseDirectory = directory
        let index = try VaultIndex(databaseURL: directory.appendingPathComponent("Index-\(UUID().uuidString).sqlite"))
        let context = BaseEmbedContext(store: VaultStore(root: root), index: index, embeddingNote: try VaultPath("Note.md"),
                                       contentVersion: indexVersion, isIndexComplete: isIndexComplete, open: { _ in })
        return LivePreviewEnvironment(root: root, textSize: textSize, colorsEnabled: true, paletteHexByName: ["red": "#ff0000"], drawingVersion: 0,
                                      resolve: { _, _ in nil }, open: { _ in }, follow: { _, _ in }, updateProperties: { _ in },
                                      baseContext: context, indexVersion: indexVersion)
    }

    // MARK: Refreshing after a save (P39)

    func testASaveChangesOnlyTheIndexPartOfTheSignature() throws {
        let beforeSave = LivePreviewWidgetSignature(environment: try environment(indexVersion: 4), accentHex: "#7c3aed", notePath: "Note.md")
        let afterSave = LivePreviewWidgetSignature(environment: try environment(indexVersion: 5), accentHex: "#7c3aed", notePath: "Note.md")
        XCTAssertEqual(beforeSave.appearance, afterSave.appearance)
        XCTAssertNotEqual(beforeSave.index, afterSave.index)

        let indexComplete = LivePreviewWidgetSignature(environment: try environment(indexVersion: 4, isIndexComplete: true), accentHex: "#7c3aed", notePath: "Note.md")
        XCTAssertEqual(beforeSave.appearance, indexComplete.appearance)
        XCTAssertNotEqual(beforeSave.index, indexComplete.index)
    }

    func testTextSizeAccentAndRenamingChangeTheAppearance() throws {
        let signature = LivePreviewWidgetSignature(environment: try environment(), accentHex: "#7c3aed", notePath: "Note.md")
        XCTAssertNotEqual(signature.appearance, LivePreviewWidgetSignature(environment: try environment(textSize: 20), accentHex: "#7c3aed", notePath: "Note.md").appearance)
        XCTAssertNotEqual(signature.appearance, LivePreviewWidgetSignature(environment: try environment(), accentHex: "#0ea5e9", notePath: "Note.md").appearance)
        XCTAssertNotEqual(signature.appearance, LivePreviewWidgetSignature(environment: try environment(), accentHex: "#7c3aed", notePath: "Renamed.md").appearance)
        XCTAssertEqual(LivePreviewWidgetSignature(environment: nil, accentHex: "#7c3aed", notePath: "Note.md"),
                       LivePreviewWidgetSignature(environment: nil, accentHex: "#0ea5e9", notePath: "Other.md"))
    }

    /// Bases and embeds read the index, and so does a callout that contains either or a table with
    /// pictures; tables of text, math, properties, rules, and callouts of text do not, so a save leaves them alone.
    /// The signature compares the fonts, palette and property types as values instead of a joined
    /// description of them; each of them still changes the appearance, and nothing else does.
    func testFontsPaletteAndPropertyTypesChangeTheAppearanceAndEqualSettingsDoNot() throws {
        let signature = LivePreviewWidgetSignature(environment: try environment(), accentHex: "#7c3aed", notePath: "Note.md")
        XCTAssertEqual(signature, LivePreviewWidgetSignature(environment: try environment(), accentHex: "#7c3aed", notePath: "Note.md"))

        var otherFont = try environment()
        otherFont.typography.textFamily = .installed("Georgia")
        XCTAssertNotEqual(signature.appearance, LivePreviewWidgetSignature(environment: otherFont, accentHex: "#7c3aed", notePath: "Note.md").appearance)

        var typedProperty = try environment()
        typedProperty.declaredPropertyTypes = ["due": .date]
        XCTAssertNotEqual(signature.appearance, LivePreviewWidgetSignature(environment: typedProperty, accentHex: "#7c3aed", notePath: "Note.md").appearance)

        let otherPalette = LivePreviewEnvironment(root: try environment().root, textSize: 17, colorsEnabled: true, paletteHexByName: ["red": "#ee0000"], drawingVersion: 0,
                                                  resolve: { _, _ in nil }, open: { _ in }, follow: { _, _ in }, updateProperties: { _ in },
                                                  baseContext: nil, indexVersion: 0)
        XCTAssertNotEqual(signature.appearance, LivePreviewWidgetSignature(environment: otherPalette, accentHex: "#7c3aed", notePath: "Note.md").appearance)
    }

    /// Callouts and embedded notes on screen kept the colors of the code theme chosen before, and the layout, line breaks and
    /// drawing commands of the settings before, until the note was opened again (HUNT-937).
    func testTheSettingsOfCodeCalloutsLineBreaksAndPicturesChangeTheAppearance() throws {
        let before = LivePreviewWidgetSignature(environment: try environment(), accentHex: "#7c3aed", notePath: "Note.md")
        let changes: [(name: String, apply: (inout LivePreviewEnvironment) -> Void)] = [
            ("Code Theme", { environment in environment.codeColorTheme = .dracula }),
            ("Icons, Banners and Columns", { environment in environment.drawsCalloutLayouts = true }),
            ("Strict Line Breaks", { environment in environment.usesStrictLineBreaks = true }),
            ("Readable Line Length", { environment in environment.embeddedImageColumnWidth = 700 }),
            ("Drawings", { environment in environment.editDrawing = { _ in } })
        ]
        for change in changes {
            var changedEnvironment = try environment()
            change.apply(&changedEnvironment)
            let after = LivePreviewWidgetSignature(environment: changedEnvironment, accentHex: "#7c3aed", notePath: "Note.md")
            XCTAssertNotEqual(before.appearance, after.appearance, change.name)
        }
    }

    func testOnlyBasesEmbedsAndCalloutsHoldingThemReadTheIndex() {
        let readingKinds = blocks.map { block in LivePreviewWidgetSignature.readsIndex(block) }
        XCTAssertEqual(blocks.count, 8)
        XCTAssertEqual(readingKinds, [false, false, false, true, true, false, true, false])
        let calloutsHoldingEmbeds = LivePreviewBlockScanner.blocks(in: "> [!note] Figure\n> ![[Diagram.png]]\n\n> [!tip] Query\n> ```base\n> views: []\n> ```\n")
        XCTAssertEqual(calloutsHoldingEmbeds.map(\.kind), [.callout, .callout])
        XCTAssertEqual(calloutsHoldingEmbeds.map { block in LivePreviewWidgetSignature.readsIndex(block) }, [true, true])
        // A table of pictures looks them up again once the index has read them (issue #102).
        let tableOfPictures = LivePreviewBlockScanner.blocks(in: "| Before | After |\n| --- | --- |\n| ![[Raw.png\\|100]] | ![](Done.png) |\n")
        XCTAssertEqual(tableOfPictures.map(\.kind), [.table])
        XCTAssertEqual(tableOfPictures.map { block in LivePreviewWidgetSignature.readsIndex(block) }, [true])
    }

    /// A diagram's view reads no index, so a save leaves it alone; it is kept off screen while the cursor is in its fence,
    /// so leaving the fence shows it again without reading and laying it out again.
    func testADiagramReadsNoIndexAndIsKeptOffScreen() throws {
        let diagram = try XCTUnwrap(LivePreviewBlockScanner.blocks(in: "Intro\n\n```mermaid\nflowchart TD\n  A --> B\n```\n" as NSString).first)
        XCTAssertEqual(diagram.kind, .mermaidDiagram)
        XCTAssertFalse(LivePreviewWidgetSignature.readsIndex(diagram))
        let estimate = try XCTUnwrap(DetachedWidgetPool<String>.estimatedMegabytes(of: diagram))
        XCTAssertLessThan(estimate, 1, "As small as a formula of its lines")
        // The same code drawn by a plugin is another block, whose view is made again.
        let pluginBlock = try XCTUnwrap(LivePreviewBlockScanner.blocks(in: "```mermaid\nflowchart TD\n  A --> B\n```\n" as NSString, pluginCodeBlockLanguages: ["mermaid"]).first)
        XCTAssertNotEqual(LivePreviewBlockKey.keys(for: [diagram]), LivePreviewBlockKey.keys(for: [pluginBlock]))
    }

    // MARK: Views kept off screen (P8)

    /// A frame given to a view is read back with its last digits changed; compared exactly, every view counted as moved
    /// at every placement pass, the passes that follow a real move were spent, and the map below a table in the
    /// Graphite Guide's `Lisbon weekend.md` stayed over its heading (HUNT-362).
    func testAFrameReadBackWithItsLastDigitsChangedIsTheSameFrame() {
        let frame = CGRect(x: 52, y: 988.1163888888885, width: 730, height: 523)
        let readBack = CGRect(x: 52, y: 988.1163888888887, width: 730, height: 523)
        XCTAssertTrue(LivePreviewRenderedBlocks.isSameFrame(readBack, frame))
        XCTAssertFalse(LivePreviewRenderedBlocks.isSameFrame(frame.offsetBy(dx: 0, dy: 0.5), frame), "Half a point is a move.")
        XCTAssertFalse(LivePreviewRenderedBlocks.isSameFrame(CGRect(x: 52, y: 988.1163888888885, width: 730, height: 456), frame), "So is a new height.")
    }

    func testAViewTakenOffScreenIsShownAgain() {
        var pool = DetachedWidgetPool<String>(budgetMegabytes: 24)
        pool.keep("table view", for: key(ofBlockAt: 1), estimatedMegabytes: 6)
        XCTAssertEqual(pool.host(for: key(ofBlockAt: 1)), "table view")
        XCTAssertEqual(pool.take(key(ofBlockAt: 1)), "table view")
        XCTAssertNil(pool.take(key(ofBlockAt: 1)))
        XCTAssertTrue(pool.isEmpty)
    }

    func testTheViewsTakenOffLongestAgoGoFirstPastTheBudget() {
        var pool = DetachedWidgetPool<String>(budgetMegabytes: 12)
        pool.keep("properties", for: key(ofBlockAt: 0), estimatedMegabytes: 4)
        pool.keep("table", for: key(ofBlockAt: 1), estimatedMegabytes: 6)
        pool.keep("math", for: key(ofBlockAt: 2), estimatedMegabytes: 1)
        XCTAssertEqual(pool.keys, [key(ofBlockAt: 0), key(ofBlockAt: 1), key(ofBlockAt: 2)])

        pool.keep("image", for: key(ofBlockAt: 3), estimatedMegabytes: 6)
        XCTAssertEqual(pool.keys, [key(ofBlockAt: 2), key(ofBlockAt: 3)])
        XCTAssertNil(pool.host(for: key(ofBlockAt: 0)))

        // A view kept again moves to the end instead of being counted twice.
        pool.keep("math", for: key(ofBlockAt: 2), estimatedMegabytes: 1)
        pool.keep("callout", for: key(ofBlockAt: 5), estimatedMegabytes: 1)
        XCTAssertEqual(pool.keys, [key(ofBlockAt: 3), key(ofBlockAt: 2), key(ofBlockAt: 5)])
    }

    func testViewsOfBlocksNoLongerInTheNoteAreDropped() {
        var pool = DetachedWidgetPool<String>(budgetMegabytes: 24)
        pool.keep("table", for: key(ofBlockAt: 1), estimatedMegabytes: 6)
        pool.keep("math", for: key(ofBlockAt: 2), estimatedMegabytes: 1)
        pool.removeHosts(notIn: [key(ofBlockAt: 2)])
        XCTAssertEqual(pool.keys, [key(ofBlockAt: 2)])
        pool.removeAll()
        XCTAssertTrue(pool.isEmpty)
    }

    /// A small table's view is estimated as small, so a note of small tables keeps its views
    /// as it scrolls; every table was estimated as large as a 12-by-4 one.
    func testTablesAreEstimatedFromTheirSize() throws {
        func table(_ markdown: String) throws -> LivePreviewBlock {
            try XCTUnwrap(LivePreviewBlockScanner.blocks(in: "Intro\n\n\(markdown)\n\nAfter\n" as NSString).first { block in block.kind == .table })
        }
        let smallTable = try table("| a | b | c |\n| - | - | - |\n| 1 | 2 | 3 |\n| 4 | 5 | 6 |")
        let largeTable = try table((["| a | b | c | d |", "| - | - | - | - |"] + (1...12).map { _ in "| 1 | 2 | 3 | 4 |" }).joined(separator: "\n"))
        let small = try XCTUnwrap(DetachedWidgetPool<String>.estimatedMegabytes(of: smallTable))
        let large = try XCTUnwrap(DetachedWidgetPool<String>.estimatedMegabytes(of: largeTable))
        XCTAssertLessThan(small, 2)
        XCTAssertEqual(large, 6, accuracy: 0.5, "As measured for a 12-by-4 table")
    }

    /// A line of screenshots of whole pages was counted as one of photos, a thirteenth of what it holds, so the views kept
    /// off screen of a note with fifty of them took hundreds of megabytes on the iPhone.
    func testAPicturesViewIsCountedByItsDecodedPixels() throws {
        func estimate(_ markdown: String, decodedMegabytes: Double?) throws -> Double {
            let block = try XCTUnwrap(LivePreviewBlockScanner.blocks(in: markdown as NSString).first)
            return try XCTUnwrap(DetachedWidgetPool<String>.estimatedMegabytes(of: block, decodedMegabytes: { _ in decodedMegabytes }))
        }
        let line = "![[Page 1.png|200]] ![[Page 2.png|200]]"
        XCTAssertLessThan(try estimate(line, decodedMegabytes: nil), 3, "Not decoded yet: counted as photos.")
        XCTAssertGreaterThan(try estimate(line, decodedMegabytes: 14), 28)
        XCTAssertEqual(try estimate("![[Page 1.png]]", decodedMegabytes: 23), 23)
        XCTAssertEqual(try estimate("![[Page 1.png]]", decodedMegabytes: 1), 12, "Never less than before.")
        XCTAssertGreaterThan(try estimate("> [!note] Pages\n> ![[Page 1.png]]", decodedMegabytes: 23), 23)
    }

    /// A player kept off screen could go on playing, so audio and video are built again.
    func testPlayersAreNeverKept() {
        let estimates = blocks.map { block in DetachedWidgetPool<String>.estimatedMegabytes(of: block) }
        XCTAssertNotNil(estimates[3], "image embed")
        XCTAssertNil(estimates[4], "audio embed")
        XCTAssertTrue(estimates.enumerated().allSatisfy { index, estimate in index == 4 || estimate != nil })
    }

    // MARK: Heights shared between editors (P43)

    func testHeightsHoldForOneWidthAndTextSize() throws {
        var cache = MeasuredBlockHeightCache(capacity: 10)
        let measuredKey = try XCTUnwrap(MeasuredBlockHeightCache.Key(blockKey: key(ofBlockAt: 1), columnWidth: 684.4, textSize: 17))
        cache.record(212, for: measuredKey)
        XCTAssertEqual(cache.height(for: try XCTUnwrap(MeasuredBlockHeightCache.Key(blockKey: key(ofBlockAt: 1), columnWidth: 684, textSize: 17))), 212)
        XCTAssertNil(cache.height(for: try XCTUnwrap(MeasuredBlockHeightCache.Key(blockKey: key(ofBlockAt: 1), columnWidth: 500, textSize: 17))))
        XCTAssertNil(cache.height(for: try XCTUnwrap(MeasuredBlockHeightCache.Key(blockKey: key(ofBlockAt: 1), columnWidth: 684, textSize: 20))))
        XCTAssertNil(cache.height(for: try XCTUnwrap(MeasuredBlockHeightCache.Key(blockKey: key(ofBlockAt: 2), columnWidth: 684, textSize: 17))))
    }

    func testAWidthBeforeLayoutHasNoKey() {
        XCTAssertNil(MeasuredBlockHeightCache.Key(blockKey: key(ofBlockAt: 1), columnWidth: .nan, textSize: 17))
        XCTAssertNil(MeasuredBlockHeightCache.Key(blockKey: key(ofBlockAt: 1), columnWidth: .infinity, textSize: 17))
        XCTAssertNil(MeasuredBlockHeightCache.Key(blockKey: key(ofBlockAt: 1), columnWidth: -40, textSize: 17))
        XCTAssertNil(MeasuredBlockHeightCache.Key(blockKey: key(ofBlockAt: 1), columnWidth: 0, textSize: 17))
    }

    /// A note opening is styled before its text view has a width. Its blocks reserved estimates
    /// then, which a restyle corrected a moment later, after a scroll could have begun: the text
    /// above the screen changed height, and the note jumped once scrolled back to its top (Mac
    /// benchmark, 2026-11-12: 3 jumps over 50 points in each run after the first, up to 479).
    func testANoteOpenedAgainReservesTheHeightsMeasuredBeforeItsViewHasAWidth() throws {
        // A formula of its own, so heights other tests measured do not answer for it.
        let source = "$$\nx_{\(UUID().uuidString.prefix(8))}\n$$\n" as NSString
        let block = try XCTUnwrap(LivePreviewBlockScanner.blocks(in: source).first)
        let entry = LivePreviewBlockEntry(block: block, range: block.range, key: LivePreviewBlockKey.keys(for: [block])[0])
        let configuration = EditorConfiguration()
        let estimate = LivePreviewBlockHeightEstimate.height(of: block, columnWidth: 730)
        XCTAssertEqual(LivePreviewRenderedBlocks(detachedViewsBudgetMegabytes: 1).reservedHeight(of: entry, columnWidth: -74, configuration: configuration),
                       estimate)

        let measuringEditor = LivePreviewRenderedBlocks(detachedViewsBudgetMegabytes: 1)
        _ = measuringEditor.recordMeasuredHeight(41.5, forBlockWithKey: entry.key, isFrontmatter: false, columnWidth: 730, configuration: configuration)

        let reopenedEditor = LivePreviewRenderedBlocks(detachedViewsBudgetMegabytes: 1)
        XCTAssertEqual(reopenedEditor.reservedHeight(of: entry, columnWidth: -74, configuration: configuration), 41.5)
        XCTAssertEqual(reopenedEditor.reservedHeight(of: entry, columnWidth: 730, configuration: configuration), 41.5)
        var largerText = configuration
        largerText.textSize = 24
        XCTAssertEqual(reopenedEditor.reservedHeight(of: entry, columnWidth: -74, configuration: largerText), estimate)
    }

    func testTheLatestHeightAtAnyWidthFollowsTheLastMeasurementAndLeavesWithIt() throws {
        var cache = MeasuredBlockHeightCache(capacity: 4)
        let settings = MeasuredBlockHeightCache.Settings(blockKey: key(ofBlockAt: 1), textSize: 17)
        XCTAssertNil(cache.latestHeight(for: settings))
        cache.record(212, for: try XCTUnwrap(MeasuredBlockHeightCache.Key(blockKey: key(ofBlockAt: 1), columnWidth: 684, textSize: 17)))
        cache.record(260, for: try XCTUnwrap(MeasuredBlockHeightCache.Key(blockKey: key(ofBlockAt: 1), columnWidth: 400, textSize: 17)))
        XCTAssertEqual(cache.latestHeight(for: settings), 260)
        XCTAssertNil(cache.latestHeight(for: MeasuredBlockHeightCache.Settings(blockKey: key(ofBlockAt: 1), textSize: 20)))
        XCTAssertNil(cache.latestHeight(for: MeasuredBlockHeightCache.Settings(blockKey: key(ofBlockAt: 2), textSize: 17)))
        // Heights of other blocks push this block's out of the cache, and its latest height with them.
        for blockIndex in 2...6 {
            cache.record(10, for: try XCTUnwrap(MeasuredBlockHeightCache.Key(blockKey: key(ofBlockAt: blockIndex), columnWidth: 684, textSize: 17)))
        }
        XCTAssertNil(cache.latestHeight(for: settings))
    }

    /// The first time a note's blocks are shown, each table, formula and callout reserved the
    /// same estimate from its lines, and its view's first reports restyled it three times as it
    /// scrolled in (a table 176, then 8, 135 and 155 points). Once one table was measured, the
    /// next is estimated from it and waits for its view's height to settle.
    func testATableNotYetShownIsEstimatedFromTheTablesMeasuredAndWaitsForItsViewToSettle() throws {
        // A width no other test uses: what blocks of a kind measured is shared by every editor.
        let columnWidth: CGFloat = 613
        let configuration = EditorConfiguration()
        func table(_ name: String) throws -> LivePreviewBlockEntry {
            let source = "| \(name) | b |\n| - | - |\n| 1 | 2 |\n| 3 | 4 |\n| 5 | 6 |\n" as NSString
            let block = try XCTUnwrap(LivePreviewBlockScanner.blocks(in: source).first)
            return LivePreviewBlockEntry(block: block, range: block.range, key: LivePreviewBlockKey.keys(for: [block])[0])
        }
        let first = try table("first-\(UUID().uuidString.prefix(8))"), second = try table("second-\(UUID().uuidString.prefix(8))")
        let formulaBlock = try XCTUnwrap(LivePreviewBlockScanner.blocks(in: "$$\nx_{\(UUID().uuidString.prefix(8))}\n$$\n" as NSString).first)
        let formula = LivePreviewBlockEntry(block: formulaBlock, range: formulaBlock.range, key: LivePreviewBlockKey.keys(for: [formulaBlock])[0])
        let sourceEstimate = LivePreviewBlockHeightEstimate.height(of: first.block, columnWidth: columnWidth)
        let renderedBlocks = LivePreviewRenderedBlocks(detachedViewsBudgetMegabytes: 1)
        XCTAssertEqual(renderedBlocks.reservedHeight(of: first, columnWidth: columnWidth, configuration: configuration), sourceEstimate)
        XCTAssertEqual(renderedBlocks.reservedHeight(of: second, columnWidth: columnWidth, configuration: configuration), sourceEstimate)
        XCTAssertFalse(renderedBlocks.knowsHeightBeforeItsView(ofBlockWithKey: second.key, columnWidth: columnWidth, configuration: configuration))

        // The first table's view reports as SwiftUI lays it out; its first few points say nothing.
        for height: CGFloat in [8, 134.8, 154.8] {
            _ = renderedBlocks.recordMeasuredHeight(height, forBlockWithKey: first.key, isFrontmatter: false, columnWidth: columnWidth, configuration: configuration)
        }
        XCTAssertEqual(renderedBlocks.reservedHeight(of: second, columnWidth: columnWidth, configuration: configuration), 155)
        XCTAssertTrue(renderedBlocks.knowsHeightBeforeItsView(ofBlockWithKey: second.key, columnWidth: columnWidth, configuration: configuration))
        // Another editor, as another note opened, estimates its tables the same way.
        let otherEditor = LivePreviewRenderedBlocks(detachedViewsBudgetMegabytes: 1)
        XCTAssertEqual(otherEditor.reservedHeight(of: second, columnWidth: columnWidth, configuration: configuration), 155)
        // A formula learns nothing from tables, nor a table at another width.
        XCTAssertEqual(renderedBlocks.reservedHeight(of: formula, columnWidth: columnWidth, configuration: configuration),
                       LivePreviewBlockHeightEstimate.height(of: formula.block, columnWidth: columnWidth))
        XCTAssertEqual(otherEditor.reservedHeight(of: second, columnWidth: columnWidth + 40, configuration: configuration),
                       LivePreviewBlockHeightEstimate.height(of: second.block, columnWidth: columnWidth + 40))
    }

    func testWhatAKindMeasuredIsTheSumOfItsLatestHeightsOverTheirEstimatesWithinBounds() throws {
        var learning = BlockEstimateLearning()
        let key = BlockEstimateLearning.Key(kind: .callout, columnWidth: 700, textSize: 17)
        XCTAssertNil(learning.scale(for: key))
        learning.record(10, estimate: 86, forBlockWithKey: self.key(ofBlockAt: 1), under: key)
        XCTAssertNil(learning.scale(for: key), "A view's first few points are not its height.")
        learning.record(56, estimate: 86, forBlockWithKey: self.key(ofBlockAt: 1), under: key)
        learning.record(78, estimate: 86, forBlockWithKey: self.key(ofBlockAt: 1), under: key)
        learning.record(96, estimate: 116, forBlockWithKey: self.key(ofBlockAt: 2), under: key)
        XCTAssertEqual(try XCTUnwrap(learning.scale(for: key)), (78 + 96) / (86 + 116), accuracy: 0.0001)
        XCTAssertNil(learning.scale(for: BlockEstimateLearning.Key(kind: .table, columnWidth: 700, textSize: 17)))
        XCTAssertNil(learning.scale(for: BlockEstimateLearning.Key(kind: .callout, columnWidth: 700, textSize: 20)))

        var tall = BlockEstimateLearning()
        tall.record(900, estimate: 86, forBlockWithKey: self.key(ofBlockAt: 1), under: key)
        XCTAssertEqual(tall.scale(for: key), 2, "A correction stays within half and twice the estimate.")
        // Only the latest blocks count.
        var many = BlockEstimateLearning()
        let keys = LivePreviewBlockKey.keys(for: Array(repeating: blocks[5], count: BlockEstimateLearning.blocksPerKind + 1))
        many.record(172, estimate: 86, forBlockWithKey: keys[0], under: key)
        for blockKey in keys.dropFirst() { many.record(86, estimate: 86, forBlockWithKey: blockKey, under: key) }
        XCTAssertEqual(many.scale(for: key), 1)
        XCTAssertNil(BlockEstimateLearning.Kind(blocks[0].kind), "The properties are one block a note.")
    }

    func testTheCacheStaysWithinItsCapacityDroppingTheOldestHeights() throws {
        var cache = MeasuredBlockHeightCache(capacity: 8)
        let keys = try (1...40).map { width in try XCTUnwrap(MeasuredBlockHeightCache.Key(blockKey: key(ofBlockAt: 1), columnWidth: CGFloat(width), textSize: 17)) }
        for (index, measuredKey) in keys.enumerated() {
            cache.record(CGFloat(index + 100), for: measuredKey)
            XCTAssertLessThanOrEqual(cache.count, 8)
        }
        XCTAssertEqual(cache.height(for: keys[39]), 139)
        XCTAssertNil(cache.height(for: keys[0]))

        // Recording a height again updates it without growing the cache.
        let countBefore = cache.count
        cache.record(500, for: keys[39])
        XCTAssertEqual(cache.count, countBefore)
        XCTAssertEqual(cache.height(for: keys[39]), 500)
    }
}
