/**
 * File: PencilToolsOfEachSideTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: Each side of a split takes up its own Pencil tool from the one set of presets, and a preset turned into another ink and back keeps its sizes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */
import XCTest
@testable import GraphiteUI
import GraphiteTestSupport

/// Reported from an iPad with two PDFs side by side (Graphite-Note/Graphite#403).
@MainActor
final class PencilToolsOfEachSideTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() async throws {
        defaults = try IsolatedDeviceState.make(prefix: "PencilToolsOfEachSide", for: self).preferences
    }

    func testAToolTakenUpOnOneSideLeavesTheOtherSidesTool() {
        let toolSet = PencilToolSet(defaults: defaults)
        let left = PencilToolbox(toolSet: toolSet), right = PencilToolbox(toolSet: toolSet)
        left.usePreset(at: 1)
        XCTAssertEqual(left.presetInUse.ink, .pencil)
        XCTAssertEqual(right.presetInUse.ink, .pen)
        right.use(.eraser)
        XCTAssertEqual(left.toolInUse, .ink)
        XCTAssertEqual(PencilToolbox(toolSet: toolSet).toolInUse, .eraser, "A side opened now starts with the tool last taken up.")
        XCTAssertEqual(PencilToolbox(defaults: defaults).toolInUse, .eraser, "And so does the next launch.")
        XCTAssertGreaterThan(right.lastUse, left.lastUse, "Apple Pencil's double tap is the right side's.")
        left.wasUsed()
        XCTAssertGreaterThan(left.lastUse, right.lastUse)
    }

    func testAPresetSetUpOnOneSideIsTheSameOnTheOther() {
        let toolSet = PencilToolSet(defaults: defaults)
        let left = PencilToolbox(toolSet: toolSet), right = PencilToolbox(toolSet: toolSet)
        var changesHeard = 0
        let observer = NotificationCenter.default.addObserver(forName: PencilToolbox.selectionDidChange, object: right, queue: nil) { _ in
            MainActor.assumeIsolated { changesHeard += 1 }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        left.chooseColor(hex: "#e93147")
        XCTAssertEqual(right.presetInUse.colorHex, "#e93147")
        XCTAssertGreaterThan(changesHeard, 0, "The right side's canvases take the pen's new color.")
    }

    func testAPresetRemovedOnOneSideWhileTheOtherDrawsWithIt() {
        let toolSet = PencilToolSet(defaults: defaults)
        let left = PencilToolbox(toolSet: toolSet), right = PencilToolbox(toolSet: toolSet)
        left.usePreset(at: 2)
        right.usePreset(at: 2)
        right.removePresetInUse()
        XCTAssertEqual(right.presets.count, 2)
        XCTAssertEqual(right.presetInUse.ink, .pencil)
        XCTAssertEqual(left.presetInUse.ink, .pencil, "The left side draws with the preset nearest to where its own was.")

        left.usePreset(at: 1)
        right.usePreset(at: 0)
        right.addPreset()
        XCTAssertEqual(left.presetInUse.ink, .pencil, "A preset added before it leaves the left side with its own.")
        XCTAssertEqual(left.presetInUseIndex, 2)
    }

    func testAPresetTurnedIntoAnotherInkAndBackHasTheSizeLastSet() {
        let toolbox = PencilToolbox(defaults: defaults)
        toolbox.chooseInk(.fountainPen)
        toolbox.changeWidthChoice(at: 0, to: toolbox.presetInUse.ink.widthRange.lowerBound)
        let fountainPen = toolbox.presetInUse
        toolbox.chooseInk(.pencil)
        XCTAssertEqual(toolbox.presetInUse.width, PencilInk.pencil.mediumWidth, "The first time, the ink's own.")
        toolbox.useWidthChoice(at: 2)
        let pencilWidth = toolbox.presetInUse.width
        toolbox.chooseInk(.fountainPen)
        XCTAssertEqual(toolbox.presetInUse.width, fountainPen.width)
        XCTAssertEqual(toolbox.presetInUse.widthChoices, fountainPen.widthChoices)

        let nextLaunch = PencilToolbox(defaults: defaults)
        XCTAssertEqual(nextLaunch.presetInUse.width, fountainPen.width)
        nextLaunch.chooseInk(.pencil)
        XCTAssertEqual(nextLaunch.presetInUse.width, pencilWidth, "Remembered between launches.")
    }

    func testAPresetSavedBeforeSizesWereRememberedIsRead() throws {
        let record = """
        {"id":"7D0E3C1A-0000-4000-8000-000000000001","ink":"monoline","colorHex":"#086ddd","width":1.6,"widthChoices":[0.5,1.6,3],"opacity":1}
        """
        let preset = try JSONDecoder().decode(InkPreset.self, from: Data(record.utf8))
        XCTAssertEqual(preset.width, 1.6)
        XCTAssertTrue(preset.sizesOfOtherInks.isEmpty)
    }

    func testACopyIsOfferedThreeTimesAndNoMoreOncePasted() {
        var offers = PasteOffers()
        for _ in 1...PasteOffers.limit {
            XCTAssertTrue(offers.canOffer(changeCount: 7))
            offers.wasOffered(changeCount: 7)
        }
        XCTAssertFalse(offers.canOffer(changeCount: 7))
        XCTAssertTrue(offers.canOffer(changeCount: 8), "The next copy is offered.")
        offers.wasPasted(changeCount: 8)
        XCTAssertFalse(offers.canOffer(changeCount: 8))
    }

    func testTheSidesOfAWindowKeepTheirToolboxes() {
        let sides = SidePencilToolboxes()
        let left = UUID(), right = UUID()
        let leftToolbox = sides.toolbox(ofSide: left, amongOpenSides: [left])
        let rightToolbox = sides.toolbox(ofSide: right, amongOpenSides: [left, right])
        XCTAssertFalse(leftToolbox === rightToolbox)
        XCTAssertTrue(leftToolbox.toolSet === rightToolbox.toolSet)
        XCTAssertTrue(sides.toolbox(ofSide: left, amongOpenSides: [left, right]) === leftToolbox)
        XCTAssertTrue(sides.toolbox(ofSide: right, amongOpenSides: [right]) === rightToolbox, "The side left open keeps its own.")
    }
}
