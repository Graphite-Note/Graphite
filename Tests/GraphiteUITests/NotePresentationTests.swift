/**
 * File: NotePresentationTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: A note presented as slides: its slides built by the reading view's builder, moves between them,
 *              ending, the note left as it was; the keys, taps and swipes, the time, the slide number, the canvas
 *              mapping of the Pencil's marks, a tall slide drawn smaller or in parts, the upright canvas of a
 *              slide shown alone, and the Mac's screens.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 18/12/2026
 */

import XCTest
import SwiftUI
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class NotePresentationTests: XCTestCase {
    private var vault: TemporaryVault!
    private var index: VaultIndex!

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "NotePresentationVault", for: self)
        index = try VaultIndex(databaseURL: vault.cacheDirectory.appendingPathComponent("index.sqlite"))
    }

    override func tearDown() async throws {
        index = nil
        try? FileManager.default.removeItem(at: vault.cacheDirectory) // Best-effort removal of a temporary folder.
    }

    private static let lecture = """
    ---
    course: Signals
    ---
    # Sampling

    A signal is sampled every $T$ seconds.

    ---

    ## The theorem

    $$
    f_s > 2 f_{max}
    $$

    ---

    > [!note] Aliasing
    > Too slow, and frequencies fold over.

    """

    private func presentation(of text: String, clock: ManualClock = ManualClock()) throws -> NotePresentation {
        let path = try VaultPath("Lectures/Sampling.md")
        _ = try vault.writeFile(path.rawValue, text: text)
        let source = NotePresentationSource(text: text, path: path, vault: try XCTUnwrap(ReadingVault(vault.root, index)), configuration: ReadingConfiguration())
        return NotePresentation.started(from: source, clock: clock,
                                        pencil: PresentationPencilChoices(tool: .laser, inkColor: .red, laserStyle: .dot))
    }

    private func waitForEverySlide(of presentation: NotePresentation) async throws {
        try await waitUntil("every slide is built") {
            presentation.slides.allSatisfy { content in if case .building = content { false } else { true } }
        }
    }

    func testEachSlideIsBuiltAsTheReadingViewBuildsItsText() async throws {
        let presentation = try presentation(of: Self.lecture)
        XCTAssertEqual(presentation.slides.count, 3)
        XCTAssertEqual(presentation.title, "Sampling")
        try await waitForEverySlide(of: presentation)
        guard case .built(let first) = presentation.slides[0], case .built(let second) = presentation.slides[1],
              case .built(let third) = presentation.slides[2] else { return XCTFail("Every slide is built: \(presentation.slides)") }
        XCTAssertFalse(first.contains { block in if case .properties = block { true } else { false } }, "No properties on a slide.")
        XCTAssertTrue(first.contains { block in
            if case .heading(_, 1, let text, _) = block { text.trimmingCharacters(in: .whitespaces) == "Sampling" } else { false }
        }, "\(first)")
        XCTAssertTrue(second.contains { block in if case .displayMath = block { true } else { false } }, "\(second)")
        XCTAssertTrue(third.contains { block in if case .callout(_, "note", _, _, _) = block { true } else { false } }, "\(third)")
    }

    func testMovingChangesTheSlideAndCountsTheMoves() throws {
        let presentation = try presentation(of: Self.lecture)
        presentation.move(.previous)
        XCTAssertEqual(presentation.moveCount, 0, "Nothing before the first slide.")
        presentation.move(.next)
        presentation.move(.last)
        XCTAssertEqual(presentation.position.index, 2)
        XCTAssertNil(presentation.nextSlide)
        XCTAssertEqual(presentation.moveCount, 2)
        presentation.move(.first)
        XCTAssertEqual(presentation.position.index, 0)
        XCTAssertNotNil(presentation.nextSlide)
    }

    func testEndingReleasesTheSlidesAndLeavesTheNoteAsItWas() async throws {
        let presentation = try presentation(of: Self.lecture)
        try await waitForEverySlide(of: presentation)
        presentation.move(.next)
        presentation.end()
        XCTAssertTrue(presentation.hasEnded)
        XCTAssertTrue(presentation.slides.isEmpty)
        presentation.move(.next)
        XCTAssertEqual(presentation.moveCount, 1, "An ended presentation does not move.")
        XCTAssertEqual(try vault.readText(at: "Lectures/Sampling.md"), Self.lecture, "Presenting writes nothing.")
    }

    func testTheTimeCountsFromTheStartOnTheInjectedClock() throws {
        let clock = ManualClock(startingAt: .seconds(100))
        let presentation = try presentation(of: Self.lecture, clock: clock)
        clock.advance(by: .seconds(65))
        XCTAssertEqual(PresentationElapsedTime.text(for: presentation.clock.now - presentation.startedAt), "01:05")
        XCTAssertEqual(PresentationElapsedTime.text(for: .seconds(3_725)), "1:02:05")
        XCTAssertEqual(PresentationElapsedTime.text(for: .seconds(-3)), "00:00")
    }

    func testASlideIsBuiltWithoutPropertiesTitleOrPluginsAtTheSlidesTextSize() {
        var noteConfiguration = ReadingConfiguration()
        noteConfiguration.inlineTitle = "Sampling"
        noteConfiguration.runsPluginPostProcessors = true
        noteConfiguration.usesStrictLineBreaks = true
        let configuration = NotePresentation.slideConfiguration(from: noteConfiguration)
        XCTAssertFalse(configuration.showsProperties)
        XCTAssertNil(configuration.inlineTitle)
        XCTAssertFalse(configuration.runsPluginPostProcessors)
        XCTAssertTrue(configuration.usesStrictLineBreaks, "The vault's own reading settings stay.")
        XCTAssertEqual(configuration.textSize, NotePresentation.slideTextSize)
    }

    func testTheKeysAreThoseOfObsidiansSlides() {
        let forward: [KeyEquivalent] = [.rightArrow, .downArrow, .pageDown, .return, .space, "n", "N"]
        for key in forward { XCTAssertEqual(PresentationKeys.request(for: key, modifiers: []), .move(.next), "\(key)") }
        let back: [KeyEquivalent] = [.leftArrow, .upArrow, .pageUp, .delete, "p"]
        for key in back { XCTAssertEqual(PresentationKeys.request(for: key, modifiers: []), .move(.previous), "\(key)") }
        XCTAssertEqual(PresentationKeys.request(for: .space, modifiers: .shift), .move(.previous))
        XCTAssertEqual(PresentationKeys.request(for: .home, modifiers: []), .move(.first))
        XCTAssertEqual(PresentationKeys.request(for: .end, modifiers: []), .move(.last))
        XCTAssertEqual(PresentationKeys.request(for: .escape, modifiers: []), .end)
        XCTAssertNil(PresentationKeys.request(for: "x", modifiers: []))
    }

    func testATapOnTheLeftQuarterGoesBackAndASwipeLeftGoesForward() {
        XCTAssertEqual(PresentationTouches.move(forTapAtX: 100, width: 1_000), .previous)
        XCTAssertEqual(PresentationTouches.move(forTapAtX: 260, width: 1_000), .next)
        XCTAssertEqual(PresentationTouches.move(forTapAtX: 10, width: 0), .next)
        XCTAssertEqual(PresentationTouches.move(forSwipeDistance: -80), .next)
        XCTAssertEqual(PresentationTouches.move(forSwipeDistance: 80), .previous)
    }

    func testTheSlideNumberSaysWhichSlideOfHowMany() {
        XCTAssertEqual(PresentationSlideNumber.text(for: SlidePosition(slideCount: 12, index: 2)), "3 of 12")
        XCTAssertEqual(PresentationSlideNumber.text(for: SlidePosition(slideCount: 0)), "No slides")
    }

    func testAPointOfTheSlideIsTheSameCanvasPointOnEveryScreen() {
        // The device in landscape, and a 1080p external display: both keep the canvas's shape.
        let device = PresentationCanvasMapping(viewSize: CGSize(width: 1_194, height: 834))
        let display = PresentationCanvasMapping(viewSize: CGSize(width: 1_920, height: 1_080))
        XCTAssertEqual(display.canvasFrame, CGRect(x: 0, y: 0, width: 1_920, height: 1_080))
        XCTAssertEqual(device.canvasFrame.width / device.canvasFrame.height, 16.0 / 9.0, accuracy: 0.001)
        XCTAssertEqual(device.canvasFrame.midY, 417, accuracy: 0.001, "Centred, with bars above and below.")
        let touched = CGPoint(x: 600, y: 400)
        let canvasPoint = device.canvasPoint(fromViewPoint: touched)
        let roundTrip = device.viewPoint(fromCanvasPoint: canvasPoint)
        XCTAssertEqual(roundTrip.x, touched.x, accuracy: 0.001)
        XCTAssertEqual(roundTrip.y, touched.y, accuracy: 0.001)
        let onDisplay = display.viewPoint(fromCanvasPoint: canvasPoint)
        XCTAssertEqual(onDisplay.x / 1_920, (touched.x - device.canvasFrame.minX) / device.canvasFrame.width, accuracy: 0.001)
        XCTAssertEqual(onDisplay.y / 1_080, (touched.y - device.canvasFrame.minY) / device.canvasFrame.height, accuracy: 0.001)
    }

    func testASlideALittleTallIsDrawnSmallerAndATallerOneInPartsThatOverlap() {
        let short = SlideParts(contentHeight: 300, columnHeight: 624)
        XCTAssertEqual(short.scale, 1)
        XCTAssertEqual(short.count, 1)
        XCTAssertEqual(short.offset(ofPart: 3), 0)
        XCTAssertEqual(SlideParts(contentHeight: 0, columnHeight: 624).count, 1)
        // 780 points at 0.8 fill the column: drawn smaller, in one part.
        let littleTall = SlideParts(contentHeight: 780, columnHeight: 624)
        XCTAssertEqual(littleTall.scale, 0.8, accuracy: 0.0001)
        XCTAssertEqual(littleTall.count, 1)
        // Past the floor, a long note of one slide is shown at full size a column at a time, each part keeping
        // the overlap of the one before at its top, the last ending at the blocks' foot.
        XCTAssertEqual(SlideParts(contentHeight: 624 / 0.75, columnHeight: 624).count, 1, "Drawn at 75 %, in one part.")
        let long = SlideParts(contentHeight: 9_000, columnHeight: 624)
        XCTAssertEqual(long.scale, 1)
        let shownHeight: CGFloat = 624
        let step = shownHeight - SlideParts.overlap
        XCTAssertEqual(long.count, 1 + Int(((9_000 - shownHeight) / step).rounded(.up)))
        XCTAssertEqual(long.offset(ofPart: 0), 0)
        XCTAssertEqual(long.offset(ofPart: 1), step, accuracy: 0.0001)
        XCTAssertEqual(long.offset(ofPart: long.count - 1), 9_000 - shownHeight, accuracy: 0.0001)
        XCTAssertEqual(long.offset(ofPart: 999), long.offset(ofPart: long.count - 1), "A part past the end is the last.")
        XCTAssertLessThanOrEqual(long.offset(ofPart: long.count - 1) - long.offset(ofPart: long.count - 2), step + 0.0001)
    }

    func testMovesStepThroughTheTallSlidesPartsBeforeTheNextSlide() throws {
        let presentation = try presentation(of: Self.lecture)
        let threeParts = SlideParts(contentHeight: 1_600, columnHeight: 624)
        XCTAssertEqual(threeParts.count, 3)
        presentation.record(threeParts, ofSlideAt: 0)
        presentation.record(SlideParts(contentHeight: 5_000, columnHeight: 624), ofSlideAt: 1) // Not the slide shown.
        XCTAssertEqual(presentation.partCount, 3)
        XCTAssertTrue(presentation.canMoveForward)
        XCTAssertFalse(presentation.canMoveBack)
        presentation.move(.next)
        presentation.move(.next)
        XCTAssertEqual(presentation.position.index, 0)
        XCTAssertEqual(presentation.shownPart, 2)
        XCTAssertTrue(presentation.canMoveBack)
        presentation.move(.next)
        XCTAssertEqual(presentation.position.index, 1, "After the last part, the next slide.")
        XCTAssertEqual(presentation.shownPart, 0)
        XCTAssertEqual(presentation.partCount, 1, "The new slide's parts are those its screen records.")
        presentation.move(.previous)
        XCTAssertEqual(presentation.position.index, 0)
        XCTAssertEqual(presentation.shownPart, 2, "Back onto a tall slide shows its last part.")
        presentation.move(.previous)
        XCTAssertEqual(presentation.shownPart, 1)
        presentation.move(.last)
        presentation.move(.first)
        XCTAssertEqual(presentation.shownPart, 0, "The first slide from its top.")
        XCTAssertEqual(presentation.moveCount, 7, "Each part counts as a move, so the number shows after it.")
    }

    func testFirstAndLastGoBackToTheTopOfATallSlideAlreadyShown() throws {
        let presentation = try presentation(of: Self.lecture)
        let threeParts = SlideParts(contentHeight: 1_600, columnHeight: 624)
        presentation.record(threeParts, ofSlideAt: 0)
        presentation.move(.next)
        presentation.move(.first)
        XCTAssertEqual(presentation.shownPart, 0, "Home on the first slide shows its top.")
        let moveCount = presentation.moveCount
        presentation.move(.first)
        XCTAssertEqual(presentation.moveCount, moveCount, "At the top already: nothing moves.")
        presentation.move(.last)
        presentation.record(threeParts, ofSlideAt: presentation.position.index)
        presentation.move(.next)
        XCTAssertEqual(presentation.shownPart, 1)
        presentation.move(.last)
        XCTAssertEqual(presentation.shownPart, 0, "End on the last slide shows its top.")
    }

    func testAnUprightScreenShowingTheSlideAloneGetsAnUprightCanvas() {
        let iPhone = CGSize(width: 402, height: 874)
        XCTAssertEqual(SlideCanvasShape.widescreen.canvasSize(in: iPhone), NotePresentation.canvasSize)
        let upright = SlideCanvasShape.fitsUprightScreen.canvasSize(in: iPhone)
        XCTAssertEqual(upright.width, NotePresentation.canvasSize.height)
        XCTAssertEqual(upright.width / upright.height, iPhone.width / iPhone.height, accuracy: 0.001)
        XCTAssertEqual(SlideCanvasShape.fitsUprightScreen.canvasSize(in: CGSize(width: 874, height: 402)), NotePresentation.canvasSize,
                       "Sideways, the slide is 16 by 9.")
        // Upright, the slide fills the screen at the scale a 16 by 9 slide has on the same screen turned sideways.
        let mapping = PresentationCanvasMapping(viewSize: iPhone, canvasShape: .fitsUprightScreen)
        XCTAssertEqual(mapping.canvasFrame.width, iPhone.width, accuracy: 0.5)
        XCTAssertEqual(mapping.canvasFrame.height, iPhone.height, accuracy: 0.5)
        XCTAssertEqual(mapping.scale, PresentationCanvasMapping(viewSize: CGSize(width: 874, height: 402)).scale, accuracy: 0.001)
        let touched = CGPoint(x: 200, y: 700)
        let roundTrip = mapping.viewPoint(fromCanvasPoint: mapping.canvasPoint(fromViewPoint: touched))
        XCTAssertEqual(roundTrip.x, touched.x, accuracy: 0.001)
        XCTAssertEqual(roundTrip.y, touched.y, accuracy: 0.001)
    }

    func testThePencilsChoicesAreReadFromTheDevicesPreferences() throws {
        let suiteName = "NotePresentationTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        XCTAssertEqual(PresentationPencilChoices.stored(in: defaults), PresentationPencilChoices(tool: .laser, inkColor: .red, laserStyle: .dot))
        defaults.set("fadingInk", forKey: "GraphitePresentationPencilTool")
        defaults.set("blue", forKey: "GraphitePresentationInkColor")
        defaults.set("line", forKey: LaserPointerStyle.preferenceKey)
        XCTAssertEqual(PresentationPencilChoices.stored(in: defaults), PresentationPencilChoices(tool: .fadingInk, inkColor: .blue, laserStyle: .line))
        defaults.set("chalk", forKey: "GraphitePresentationPencilTool")
        XCTAssertEqual(PresentationPencilTool.stored(in: defaults), .laser, "A tool this build does not know reads as the laser.")
        // Any colour picked for the fading ink is kept as its hex (asked 2026-12-11).
        let picked = try XCTUnwrap(PresentationInkColor(rawValue: "#1A7F6B"))
        defaults.set(picked.rawValue, forKey: "GraphitePresentationInkColor")
        XCTAssertEqual(PresentationInkColor.stored(in: defaults).hex, "#1a7f6b")
        XCTAssertFalse(PresentationInkColor.presets.contains(picked))
        defaults.set("plaid", forKey: "GraphitePresentationInkColor")
        XCTAssertEqual(PresentationInkColor.stored(in: defaults), .red, "Not a colour: red.")
    }

    /// A tool looks the same on a slide as on the Pencil bar (asked 2026-12-11): the presentation's menu drew the laser as
    /// the "rays" symbol, where the bar and the palette draw the laser's own glyph.
    func testThePresentationsToolsHaveTheSymbolsOfThePencilBarsTools() {
        XCTAssertEqual(PresentationPencilTool.laser.symbolName, PencilToolKind.laser.symbolName)
        XCTAssertEqual(PresentationPencilTool.fadingInk.symbolName, PencilToolKind.ink.symbolName)
    }

    #if os(macOS)
    func testTheMacPutsThePresenterOnGraphitesScreenAndTheSlideOnAnother() {
        XCTAssertNil(MacPresentationScreenPlan(screenCount: 0, mainScreenIndex: nil))
        XCTAssertEqual(MacPresentationScreenPlan(screenCount: 1, mainScreenIndex: 0)?.audienceScreenIndex, nil)
        let twoScreens = MacPresentationScreenPlan(screenCount: 2, mainScreenIndex: 1)
        XCTAssertEqual(twoScreens?.presenterScreenIndex, 1)
        XCTAssertEqual(twoScreens?.audienceScreenIndex, 0)
        XCTAssertEqual(MacPresentationScreenPlan(screenCount: 3, mainScreenIndex: nil)?.presenterScreenIndex, 0)
        XCTAssertEqual(MacPresentationScreenPlan(screenCount: 3, mainScreenIndex: 7)?.audienceScreenIndex, 1)
    }
    #endif
}
