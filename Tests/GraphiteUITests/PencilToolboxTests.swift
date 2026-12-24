/**
 * File: PencilToolboxTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: The Pencil bar's state, presets, undo steps and where the document controls go.
 *
 * Authors: Bahey Shalash
 * Version: 0.13
 * Date: 24/12/2026
 */

import XCTest
@testable import GraphiteUI
import GraphiteCore
import GraphiteTestSupport

/// The state of the fixed Pencil tool bar.
@MainActor
final class PencilToolboxTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() async throws {
        defaults = try IsolatedDeviceState.make(prefix: "PencilToolboxTests", for: self).preferences
    }

    func testStartsWithAPenAPencilAndAHighlighterAtMediumWidths() {
        let toolbox = PencilToolbox(defaults: defaults)
        XCTAssertEqual(toolbox.toolInUse, .ink)
        XCTAssertEqual(toolbox.presets.map(\.ink), [.pen, .pencil, .highlighter])
        XCTAssertEqual(toolbox.presetInUse.ink, .pen)
        XCTAssertTrue(toolbox.erasesWholeStrokes)
        XCTAssertFalse(toolbox.isRulerActive)
        for preset in toolbox.presets {
            XCTAssertEqual(preset.width, preset.ink.mediumWidth)
            XCTAssertEqual(preset.colorHex, preset.ink.defaultColorHex)
            XCTAssertEqual(preset.opacity, 1)
        }
    }

    func testEveryInkOffersThreeWidthsItCanDraw() {
        XCTAssertEqual(PencilInk.allCases.count, 8, "Every ink of the system's palette.")
        XCTAssertEqual(Set(PencilInk.allCases.map(\.title)).count, 8)
        for ink in PencilInk.allCases {
            XCTAssertEqual(ink.widthChoices.count, 3, ink.title)
            XCTAssertEqual(ink.widthChoices, ink.widthChoices.sorted(), ink.title)
            XCTAssertTrue(ink.widthChoices.allSatisfy(ink.widthRange.contains), ink.title)
            XCTAssertEqual(TextColorMarkup.canonicalHex(ink.defaultColorHex), ink.defaultColorHex, ink.title)
        }
    }

    func testEachPresetKeepsItsOwnColorWidthAndOpacity() {
        let toolbox = PencilToolbox(defaults: defaults)
        toolbox.chooseColor(hex: "#E93147")
        toolbox.useWidthChoice(at: 2)
        toolbox.chooseOpacity(0.5)
        toolbox.usePreset(at: 2)
        toolbox.chooseColor(hex: "#08b94e")
        XCTAssertEqual(toolbox.presets[0].colorHex, "#e93147", "Colors are kept in one spelling.")
        XCTAssertEqual(toolbox.presets[0].width, PencilInk.pen.widthChoices[2])
        XCTAssertEqual(toolbox.presets[0].opacity, 0.5)
        XCTAssertEqual(toolbox.presets[2].colorHex, "#08b94e")
        XCTAssertEqual(toolbox.presets[2].width, PencilInk.highlighter.mediumWidth)
        XCTAssertEqual(toolbox.presets[1].colorHex, PencilInk.pencil.defaultColorHex)

        // A width between the three choices is one the options' slider gives; the size in
        // use takes it.
        toolbox.chooseWidth(21.5)
        XCTAssertEqual(toolbox.presetInUse.width, 21.5)
        XCTAssertEqual(toolbox.presetInUse.widthChoices, [10, 21.5, 28])
        XCTAssertEqual(toolbox.chosenWidthIndex, 1)
        // A width the ink cannot draw, an opacity out of range and a color that is none
        // change nothing.
        toolbox.chooseWidth(123)
        toolbox.chooseWidth(.nan)
        toolbox.chooseOpacity(0)
        toolbox.chooseOpacity(1.5)
        toolbox.chooseColor(hex: "not a color")
        XCTAssertEqual(toolbox.presetInUse.width, 21.5)
        XCTAssertEqual(toolbox.presetInUse.opacity, 1)
        XCTAssertEqual(toolbox.presetInUse.colorHex, "#08b94e")
        toolbox.usePreset(at: 9)
        XCTAssertEqual(toolbox.presetInUseIndex, 2)
    }

    func testAPresetBecomesAnyInkAtThatInksMediumWidth() {
        let toolbox = PencilToolbox(defaults: defaults)
        toolbox.chooseInk(.watercolor)
        XCTAssertEqual(toolbox.presetInUse.ink, .watercolor)
        XCTAssertEqual(toolbox.presetInUse.width, PencilInk.watercolor.mediumWidth, "A pen's width would be a hairline.")
        XCTAssertEqual(toolbox.presetInUse.colorHex, PencilInk.watercolor.defaultColorHex)

        // A color still the old ink's default follows the ink; a chosen color stays.
        toolbox.chooseInk(.highlighter)
        XCTAssertEqual(toolbox.presetInUse.colorHex, PencilInk.highlighter.defaultColorHex)
        toolbox.chooseColor(hex: "#086ddd")
        toolbox.chooseInk(.fountainPen)
        XCTAssertEqual(toolbox.presetInUse.colorHex, "#086ddd")
        XCTAssertEqual(toolbox.presets.map(\.ink), [.fountainPen, .pencil, .highlighter])
    }

    func testPresetsAreAddedAfterTheOneInUseAndRemovedDownToOne() {
        let toolbox = PencilToolbox(defaults: defaults)
        toolbox.chooseColor(hex: "#e93147")
        toolbox.addPreset()
        XCTAssertEqual(toolbox.presets.map(\.ink), [.pen, .pen, .pencil, .highlighter])
        XCTAssertEqual(toolbox.presetInUseIndex, 1, "The copy is taken up, to be set up differently.")
        XCTAssertEqual(toolbox.presetInUse.colorHex, "#e93147")
        XCTAssertNotEqual(toolbox.presets[0].id, toolbox.presets[1].id)
        toolbox.chooseColor(hex: "#086ddd")
        XCTAssertEqual(toolbox.presets[0].colorHex, "#e93147")

        while toolbox.canAddPreset { toolbox.addPreset() }
        XCTAssertEqual(toolbox.presets.count, PencilToolbox.maximumPresetCount)
        toolbox.addPreset()
        XCTAssertEqual(toolbox.presets.count, PencilToolbox.maximumPresetCount)

        // Removing the last preset takes up the one before it.
        toolbox.usePreset(at: toolbox.presets.count - 1)
        toolbox.removePresetInUse()
        XCTAssertEqual(toolbox.presetInUseIndex, toolbox.presets.count - 1)
        XCTAssertEqual(toolbox.presetInUse.ink, .pencil)
        while toolbox.canRemovePreset { toolbox.removePresetInUse() }
        XCTAssertEqual(toolbox.presets.count, 1)
        toolbox.removePresetInUse()
        XCTAssertEqual(toolbox.presets.count, 1, "The bar always has something to draw with.")
        XCTAssertEqual(toolbox.presetInUseIndex, 0)
    }

    func testChoosingAColorWithTheEraserInUseTakesUpTheInkLastInUse() {
        let toolbox = PencilToolbox(defaults: defaults)
        toolbox.usePreset(at: 1)
        toolbox.use(.eraser)
        XCTAssertEqual(toolbox.selection.kind, .eraser)
        toolbox.chooseColor(hex: "#086ddd")
        XCTAssertEqual(toolbox.toolInUse, .ink)
        XCTAssertEqual(toolbox.presetInUse.ink, .pencil)
        XCTAssertEqual(toolbox.presets[1].colorHex, "#086ddd")
        toolbox.use(.lasso)
        toolbox.chooseWidth(PencilInk.pencil.widthChoices[0])
        toolbox.useWidthChoice(at: 0)
        toolbox.changeWidthChoice(at: 1, to: 9)
        toolbox.chooseInk(.crayon)
        XCTAssertEqual(toolbox.presets[1].width, PencilInk.pencil.mediumWidth, "The lasso has no width to choose.")
        XCTAssertEqual(toolbox.presets[1].widthChoices, PencilInk.pencil.widthChoices)
        XCTAssertEqual(toolbox.presets[1].ink, .pencil)

        toolbox.chooseEraserWidth(PencilToolbox.defaultEraserWidthChoices[2])
        XCTAssertEqual(toolbox.eraserWidth, PencilToolbox.defaultEraserWidthChoices[2])
        toolbox.chooseEraserWidth(5)
        XCTAssertEqual(toolbox.eraserWidth, PencilToolbox.defaultEraserWidthChoices[2])
    }

    func testStateIsKeptBetweenLaunchesAndDamagedStateFallsBack() throws {
        let toolbox = PencilToolbox(defaults: defaults)
        toolbox.usePreset(at: 1)
        toolbox.chooseInk(.crayon)
        toolbox.chooseColor(hex: "#7852ee")
        toolbox.useWidthChoice(at: 0)
        toolbox.changeWidthChoice(at: 2, to: 44)
        toolbox.chooseOpacity(0.4)
        toolbox.addPreset()
        toolbox.erasesWholeStrokes = false
        toolbox.changeEraserWidthChoice(at: 0, to: 12)
        toolbox.isRulerActive = true
        toolbox.use(.lasso)

        let relaunched = PencilToolbox(defaults: defaults)
        XCTAssertEqual(relaunched.toolInUse, .lasso)
        XCTAssertEqual(relaunched.presets, toolbox.presets)
        XCTAssertEqual(relaunched.presetInUseIndex, 2)
        XCTAssertEqual(relaunched.presetInUse.ink, .crayon)
        XCTAssertEqual(relaunched.presetInUse.opacity, 0.4)
        XCTAssertEqual(relaunched.presetInUse.widthChoices, [PencilInk.crayon.widthChoices[0], PencilInk.crayon.widthChoices[1], 44])
        XCTAssertFalse(relaunched.erasesWholeStrokes)
        XCTAssertEqual(relaunched.eraserWidthChoices, [12, 6, 14])
        XCTAssertEqual(relaunched.eraserWidth, 12)
        XCTAssertFalse(relaunched.isRulerActive, "The ruler is put away with the app.")

        // Values another build would not offer fall back to ones the bar can show.
        let identifier = UUID().uuidString
        let damaged = """
        {"toolInUse":"ink","presetInUseIndex":7,"erasesWholeStrokes":true,"eraserWidth":3,
         "presets":[{"id":"\(identifier)","ink":"pen","colorHex":"purple","width":99,"opacity":4}]}
        """
        defaults.set(Data(damaged.utf8), forKey: PencilToolbox.storageKey)
        let recovered = PencilToolbox(defaults: defaults)
        XCTAssertEqual(recovered.presets.count, 1)
        XCTAssertEqual(recovered.presetInUseIndex, 0)
        XCTAssertEqual(recovered.presetInUse.id.uuidString, identifier)
        XCTAssertEqual(recovered.presetInUse.colorHex, PencilInk.pen.defaultColorHex)
        XCTAssertEqual(recovered.presetInUse.width, PencilInk.pen.widthRange.upperBound)
        XCTAssertEqual(recovered.presetInUse.opacity, 1)
        XCTAssertEqual(recovered.presetInUse.widthChoices, PencilInk.pen.widthChoices, "A tool saved before its sizes could change has the ink's.")
        XCTAssertEqual(recovered.eraserWidthChoices, PencilToolbox.defaultEraserWidthChoices)
        XCTAssertEqual(recovered.eraserWidth, PencilToolbox.defaultEraserWidthChoices[1])

        // Sizes another build would not offer: an ink's are kept within what it draws, and
        // eraser sizes that are not three it can erase with are its own again.
        let unusualSizes = """
        {"toolInUse":"eraser","presetInUseIndex":0,"erasesWholeStrokes":false,"eraserWidth":500,"eraserWidthChoices":[10,500,30],
         "presets":[{"id":"\(identifier)","ink":"pen","colorHex":"#1c1c1e","width":2,"opacity":1,"widthChoices":[0.1,2,40]}]}
        """
        defaults.set(Data(unusualSizes.utf8), forKey: PencilToolbox.storageKey)
        let withUnusualSizes = PencilToolbox(defaults: defaults)
        XCTAssertEqual(withUnusualSizes.presetInUse.widthChoices, [PencilInk.pen.widthRange.lowerBound, 2, PencilInk.pen.widthRange.upperBound])
        XCTAssertEqual(withUnusualSizes.eraserWidthChoices, PencilToolbox.defaultEraserWidthChoices)
        XCTAssertEqual(withUnusualSizes.eraserWidth, PencilToolbox.defaultEraserWidthChoices[1])

        // No presets, two presets with one identifier, an ink this build does not know, and
        // text that is no state at all: the three presets the bar starts with.
        let withoutPresets = ##"{"toolInUse":"eraser","presetInUseIndex":0,"erasesWholeStrokes":true,"eraserWidth":36,"presets":[]}"##
        let twin = ##"{"id":"\##(identifier)","ink":"pen","colorHex":"#1c1c1e","width":2.8,"opacity":1}"##
        let withTwins = ##"{"toolInUse":"ink","presetInUseIndex":1,"erasesWholeStrokes":true,"eraserWidth":36,"presets":[\##(twin),\##(twin)]}"##
        let withUnknownInk = ##"{"toolInUse":"ink","presetInUseIndex":0,"erasesWholeStrokes":true,"eraserWidth":36,"presets":[{"id":"\##(identifier)","ink":"quill","colorHex":"#1c1c1e","width":2.8,"opacity":1}]}"##
        for damagedState in [withoutPresets, withTwins, withUnknownInk, "not JSON"] {
            defaults.set(Data(damagedState.utf8), forKey: PencilToolbox.storageKey)
            let fallback = PencilToolbox(defaults: defaults)
            XCTAssertEqual(fallback.presets.map(\.ink), [.pen, .pencil, .highlighter], damagedState)
            XCTAssertEqual(fallback.presetInUseIndex, 0, damagedState)
        }
    }

    func testSelectionChangesExactlyWhenTheToolDoesAndCanvasesAreTold() {
        let toolbox = PencilToolbox(defaults: defaults)
        var notificationCount = 0
        let observer = NotificationCenter.default.addObserver(forName: PencilToolbox.selectionDidChange, object: toolbox, queue: nil) { _ in
            MainActor.assumeIsolated { notificationCount += 1 }
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        let penSelection = toolbox.selection
        XCTAssertEqual(toolbox.selection, penSelection)
        // Choosing what is already chosen tells no one.
        toolbox.usePreset(at: 0)
        toolbox.use(.ink)
        toolbox.chooseWidth(penSelection.preset.width)
        toolbox.chooseColor(hex: penSelection.preset.colorHex)
        XCTAssertEqual(notificationCount, 0)

        toolbox.useWidthChoice(at: 0)
        XCTAssertNotEqual(toolbox.selection, penSelection)
        XCTAssertEqual(notificationCount, 1)
        let fineSelection = toolbox.selection
        toolbox.isRulerActive = true
        XCTAssertNotEqual(toolbox.selection, fineSelection)
        XCTAssertEqual(notificationCount, 2)
        toolbox.use(.eraser)
        XCTAssertEqual(toolbox.selection.kind, .eraser)
        XCTAssertEqual(toolbox.selection.preset, fineSelection.preset, "The ink last in use is kept while erasing.")
        XCTAssertEqual(PencilToolbarStyle(rawValue: "fixed"), .fixed)
        XCTAssertEqual(PencilToolbarStyle.allCases.map(\.title), ["Floating Palette", "Fixed Bar"])
    }

    // MARK: Sizes

    /// Each step of a width's slider reaches the canvases at once, but the toolbox is saved once, when the drag
    /// ends: each step wrote it to the defaults, waking everything that follows them (HUNT-405).
    func testAWidthDraggedInItsPopoverIsSavedOnceWhenTheDragEnds() throws {
        let toolbox = PencilToolbox(defaults: defaults)
        toolbox.changeWidthChoice(at: 1, to: 3)
        let savedBefore = defaults.data(forKey: PencilToolbox.storageKey)
        var announcedSteps = 0
        let observer = NotificationCenter.default.addObserver(forName: PencilToolbox.selectionDidChange, object: toolbox, queue: nil) { _ in
            announcedSteps += 1
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        toolbox.isAdjustingWidth = true
        for width in stride(from: 3.1, through: 4.0, by: 0.1) { toolbox.changeWidthChoice(at: 1, to: width) }
        XCTAssertEqual(announcedSteps, 10, "The canvases hear every step.")
        XCTAssertEqual(toolbox.selection.preset.width, 4.0, accuracy: 0.001)
        XCTAssertEqual(defaults.data(forKey: PencilToolbox.storageKey), savedBefore, "Nothing is saved while the slider moves.")

        toolbox.isAdjustingWidth = false
        XCTAssertEqual(PencilToolbox(defaults: defaults).presetInUse.widthChoices[1], 4.0, accuracy: 0.001, "The width is saved when the drag ends.")
    }

    /// The width popover's sample is as wide as the stroke on the screen: a width is in points of the page, which a
    /// page fitted to an iPad's width shows about 1.4 to 2.2 times larger (HUNT-406).
    func testTheWidthSampleIsAsWideAsTheStrokeOnTheScreen() {
        XCTAssertEqual(PencilToolbox.screenWidth(ofWidth: 2.8, screenPointsPerInkPoint: 1.7), 4.76, accuracy: 0.001)
        XCTAssertEqual(PencilToolbox.screenWidth(ofWidth: 2.8, screenPointsPerInkPoint: 0), 2.8)
        XCTAssertEqual(PencilToolbox.screenWidth(ofWidth: 2.8, screenPointsPerInkPoint: .nan), 2.8)
    }

    func testEachToolsThreeSizesCanEachBeGivenAnotherWidth() {
        let toolbox = PencilToolbox(defaults: defaults)
        XCTAssertEqual(toolbox.presetInUse.widthChoices, PencilInk.pen.widthChoices)
        XCTAssertEqual(toolbox.chosenWidthIndex, 1)

        // A second tap on the size in use opens its width; the size takes the new one and
        // the pen draws with it.
        toolbox.changeWidthChoice(at: 1, to: 3.5)
        XCTAssertEqual(toolbox.presetInUse.widthChoices, [1.6, 3.5, 4.8])
        XCTAssertEqual(toolbox.presetInUse.width, 3.5)
        XCTAssertEqual(toolbox.selection.preset.width, 3.5)
        toolbox.useWidthChoice(at: 0)
        XCTAssertEqual(toolbox.presetInUse.width, 1.6)
        XCTAssertEqual(toolbox.presetInUse.widthChoices, [1.6, 3.5, 4.8], "Choosing a size changes none.")
        toolbox.useWidthChoice(at: 1)
        XCTAssertEqual(toolbox.presetInUse.width, 3.5)

        // A width the ink cannot draw is kept within what it draws; anything else changes nothing.
        toolbox.changeWidthChoice(at: 2, to: 400)
        XCTAssertEqual(toolbox.presetInUse.widthChoices[2], PencilInk.pen.widthRange.upperBound)
        toolbox.changeWidthChoice(at: 0, to: .nan)
        toolbox.changeWidthChoice(at: 3, to: 2)
        toolbox.useWidthChoice(at: -1)
        XCTAssertEqual(toolbox.presetInUse.widthChoices, [1.6, 3.5, PencilInk.pen.widthRange.upperBound])

        // Each tool keeps its own sizes.
        toolbox.usePreset(at: 2)
        XCTAssertEqual(toolbox.presetInUse.widthChoices, PencilInk.highlighter.widthChoices)
        toolbox.changeWidthChoice(at: 0, to: 13)
        toolbox.usePreset(at: 0)
        XCTAssertEqual(toolbox.presets[2].widthChoices, [13, 18, 28])
        XCTAssertEqual(toolbox.presets[0].widthChoices[1], 3.5)

        // Not while erasing or selecting: the sizes on the bar are then the eraser's.
        toolbox.use(.lasso)
        toolbox.changeWidthChoice(at: 1, to: 2)
        XCTAssertEqual(toolbox.presets[0].widthChoices[1], 3.5)
    }

    func testThePixelErasersThreeSizesCanEachBeGivenAnotherWidth() {
        let toolbox = PencilToolbox(defaults: defaults)
        XCTAssertEqual(toolbox.eraserWidthChoices, PencilToolbox.defaultEraserWidthChoices)
        toolbox.changeEraserWidthChoice(at: 2, to: 80)
        XCTAssertEqual(toolbox.eraserWidthChoices, [2, 6, 80])
        XCTAssertEqual(toolbox.eraserWidth, 80, "The eraser erases with the size just changed.")
        toolbox.chooseEraserWidth(2)
        XCTAssertEqual(toolbox.eraserWidth, 2)
        toolbox.chooseEraserWidth(14)
        XCTAssertEqual(toolbox.eraserWidth, 2, "A size the eraser no longer has.")
        toolbox.changeEraserWidthChoice(at: 0, to: 0.2)
        XCTAssertEqual(toolbox.eraserWidthChoices[0], PencilToolbox.eraserWidthRange.lowerBound)
        toolbox.changeEraserWidthChoice(at: 5, to: 20)
        toolbox.changeEraserWidthChoice(at: 1, to: .infinity)
        XCTAssertEqual(toolbox.eraserWidthChoices, [PencilToolbox.eraserWidthRange.lowerBound, 6, 80])
        XCTAssertEqual(PencilToolbox(defaults: defaults).eraserWidthChoices, toolbox.eraserWidthChoices, "Kept between launches.")
    }

    func testWidthsReadInMillimetersOnThePage() {
        XCTAssertEqual(PencilWidthText.millimeters(72), (25.4).formatted(.number.precision(.fractionLength(1))) + " mm")
        XCTAssertEqual(PencilWidthText.millimeters(2.8), (1.0).formatted(.number.precision(.fractionLength(1))) + " mm")
        XCTAssertEqual(PencilSizeChoice.eraser(choiceIndex: 2).choiceIndex, 2)
    }

    func testTheHighlighterHasLightColorsOfItsOwn() {
        let preferences = GraphitePreferences(defaults: defaults)
        XCTAssertEqual(preferences.highlighterPalette, PaletteColor.defaultHighlighterPalette)
        XCTAssertEqual(PaletteColor.defaultHighlighterPalette.first?.hex, PencilInk.highlighter.defaultColorHex,
                       "A new highlighter's color is the first of its own.")
        XCTAssertTrue(Set(PaletteColor.defaultHighlighterPalette.map(\.hex)).isDisjoint(with: PaletteColor.defaultPalette.map(\.hex)),
                      "None is a writing color.")
        for highlighterColor in PaletteColor.defaultHighlighterPalette {
            XCTAssertEqual(TextColorMarkup.canonicalHex(highlighterColor.hex), highlighterColor.hex, highlighterColor.name)
        }
        preferences.highlighterPalette = [PaletteColor(name: "mint", hex: "#b5f5d0")]
        XCTAssertEqual(GraphitePreferences.storedHighlighterPalette(in: defaults).map(\.hex), ["#b5f5d0"])
        XCTAssertEqual(GraphitePreferences(defaults: defaults).highlighterPalette.map(\.name), ["mint"])
        XCTAssertEqual(GraphitePreferences.storedColorPalette(in: defaults), PaletteColor.defaultPalette, "The note colors stay as they were.")
    }

    // MARK: Hold to make a shape

    func testAStrokeRestsWhereItStaysWithinTheRestingRadius() {
        var rest = StrokeRest(startingAt: CGPoint(x: 100, y: 100))
        XCTAssertFalse(rest.isLongEnoughForAShape, "A tap held down is no shape.")
        // A resting Pencil trembles: still at rest, though the stroke grows a little.
        XCTAssertFalse(rest.move(to: CGPoint(x: 102, y: 101)))
        XCTAssertFalse(rest.move(to: CGPoint(x: 99, y: 103)))
        XCTAssertEqual(rest.restingPoint, CGPoint(x: 100, y: 100))
        XCTAssertFalse(rest.isLongEnoughForAShape)

        // Drawing on leaves the resting place, which moves along with the touch.
        XCTAssertTrue(rest.move(to: CGPoint(x: 120, y: 100)))
        XCTAssertEqual(rest.restingPoint, CGPoint(x: 120, y: 100))
        XCTAssertTrue(rest.move(to: CGPoint(x: 140, y: 100)))
        XCTAssertTrue(rest.isLongEnoughForAShape)
        XCTAssertFalse(rest.move(to: CGPoint(x: 140 + StrokeRest.restingRadius, y: 100)), "The radius itself is at rest.")
        XCTAssertTrue(rest.move(to: CGPoint(x: 141 + StrokeRest.restingRadius, y: 100)))
    }

    func testHoldingToMakeAShapeIsOnUntilTurnedOff() {
        XCTAssertTrue(StrokeHoldPreference.isOn(in: defaults))
        XCTAssertTrue(GraphitePreferences(defaults: defaults).makesShapesOnHold)
        let preferences = GraphitePreferences(defaults: defaults)
        preferences.makesShapesOnHold = false
        XCTAssertFalse(StrokeHoldPreference.isOn(in: defaults))
        XCTAssertFalse(GraphitePreferences(defaults: defaults).makesShapesOnHold)
    }

    // MARK: Apple Pencil's double tap and squeeze

    /// Just after launch there is no earlier tool, and the gesture still answers (HUNT-025).
    func testSwitchingToThePreviousToolWithNoneTakesUpTheEraser() {
        let toolbox = PencilToolbox(defaults: defaults)
        XCTAssertNil(toolbox.previousTool)
        toolbox.switchToPreviousTool()
        XCTAssertEqual(toolbox.toolInUse, .eraser)
        toolbox.switchToPreviousTool()
        XCTAssertEqual(toolbox.toolInUse, .ink, "And the next one goes back.")
    }

    func testSwitchingToThePreviousToolGoesBackAndForthBetweenTwoTools() {
        let toolbox = PencilToolbox(defaults: defaults)
        toolbox.usePreset(at: 0)
        toolbox.usePreset(at: 2)
        toolbox.switchToPreviousTool()
        XCTAssertEqual(toolbox.presetInUseIndex, 0)
        toolbox.switchToPreviousTool()
        XCTAssertEqual(toolbox.presetInUseIndex, 2)
        toolbox.use(.lasso)
        toolbox.switchToPreviousTool()
        XCTAssertEqual(toolbox.toolInUse, .ink)
        XCTAssertEqual(toolbox.presetInUseIndex, 2)
        toolbox.switchToPreviousTool()
        XCTAssertEqual(toolbox.toolInUse, .lasso)
    }

    func testChoosingAColorWhileErasingIsAChangeOfTool() {
        let toolbox = PencilToolbox(defaults: defaults)
        toolbox.usePreset(at: 1)
        toolbox.use(.eraser)
        toolbox.chooseColor(hex: "#e93147")
        XCTAssertEqual(toolbox.toolInUse, .ink)
        toolbox.switchToPreviousTool()
        XCTAssertEqual(toolbox.toolInUse, .eraser)
    }

    func testTheEraserSwitchGoesToTheEraserAndBackToTheToolBeforeIt() {
        let toolbox = PencilToolbox(defaults: defaults)
        toolbox.usePreset(at: 1)
        toolbox.switchToEraser()
        XCTAssertEqual(toolbox.toolInUse, .eraser)
        toolbox.switchToEraser()
        XCTAssertEqual(toolbox.toolInUse, .ink)
        XCTAssertEqual(toolbox.presetInUseIndex, 1)
        toolbox.use(.lasso)
        toolbox.switchToEraser()
        toolbox.switchToEraser()
        XCTAssertEqual(toolbox.toolInUse, .lasso)

        // After a relaunch while erasing there is no tool before the eraser: the switch
        // gives way to the ink last in use.
        toolbox.use(.eraser)
        let restartedWhileErasing = PencilToolbox(defaults: defaults)
        XCTAssertEqual(restartedWhileErasing.toolInUse, .eraser, "The tool in use is kept between launches.")
        XCTAssertNil(restartedWhileErasing.previousTool)
        restartedWhileErasing.switchToEraser()
        XCTAssertEqual(restartedWhileErasing.toolInUse, .ink)
        XCTAssertEqual(restartedWhileErasing.presetInUseIndex, 1)
    }

    func testThePreviousToolWhosePresetWasRemovedTakesThePresetInUse() {
        let toolbox = PencilToolbox(defaults: defaults)
        toolbox.usePreset(at: 2)
        toolbox.use(.eraser)
        toolbox.usePreset(at: 2)
        toolbox.removePresetInUse()
        XCTAssertEqual(toolbox.presets.count, 2)
        toolbox.switchToPreviousTool()
        XCTAssertEqual(toolbox.toolInUse, .eraser)
        toolbox.switchToPreviousTool()
        XCTAssertEqual(toolbox.toolInUse, .ink)
        XCTAssertTrue(toolbox.presets.indices.contains(toolbox.presetInUseIndex))
    }

    func testAPencilGestureIsAnsweredOnceHoweverManyBarsHearIt() {
        let toolbox = PencilToolbox(defaults: defaults)
        XCTAssertTrue(toolbox.acceptsPencilGesture(at: 120.5))
        XCTAssertFalse(toolbox.acceptsPencilGesture(at: 120.5), "The same double tap, heard by another bar.")
        XCTAssertTrue(toolbox.acceptsPencilGesture(at: 121.25))
    }

    // MARK: Moving through the history

    func testStepsThroughTheHistoryGoAsFarAsItGoes() {
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        var text = ""
        func type(_ letter: String) {
            let before = text
            undoManager.beginUndoGrouping()
            text += letter
            registerUndo(to: before)
            undoManager.endUndoGrouping()
        }
        func registerUndo(to earlierText: String) {
            let laterText = text
            undoManager.registerUndo(withTarget: undoManager) { _ in
                text = earlierText
                registerUndo(to: laterText)
            }
        }
        for letter in ["a", "b", "c", "d"] { type(letter) }
        let availability = UndoAvailability(following: undoManager)
        XCTAssertEqual(availability.step(by: -3), -3)
        XCTAssertEqual(text, "a")
        XCTAssertTrue(availability.canRedo)
        XCTAssertEqual(availability.step(by: -5), -1, "Only one change was left to undo.")
        XCTAssertEqual(text, "")
        XCTAssertFalse(availability.canUndo)
        XCTAssertEqual(availability.step(by: 2), 2)
        XCTAssertEqual(text, "ab")
        XCTAssertEqual(availability.step(by: 9), 2)
        XCTAssertEqual(text, "abcd")
        XCTAssertEqual(availability.step(by: 0), 0)
    }

    func testTheScrubberTakesOneStepPerStepWidthOfTheDrag() {
        let stepWidth = UndoHistoryScrubber.stepWidth
        XCTAssertEqual(UndoHistoryScrubber.requestedSteps(forDragOf: 0, from: 0), 0)
        XCTAssertEqual(UndoHistoryScrubber.requestedSteps(forDragOf: -stepWidth * 0.4, from: 0), 0, "Less than half a step moves nothing.")
        XCTAssertEqual(UndoHistoryScrubber.requestedSteps(forDragOf: -stepWidth * 3, from: 0), -3)
        XCTAssertEqual(UndoHistoryScrubber.requestedSteps(forDragOf: stepWidth * 2, from: -3), -1, "A second drag starts where the first ended.")
        XCTAssertEqual(UndoHistoryScrubber.requestedSteps(forDragOf: .nan, from: -2), -2)
    }

    // MARK: Where Read/Write, Undo and Redo go

    func testDocumentControlsGoToTheTabBarWhereItHasRoom() {
        let minimumWidth = DocumentToolbarLayout.minimumTabBarWidthForControls
        XCTAssertTrue(DocumentToolbarLayout.showsControlsInTabBar(usesControlRow: true, showsTabBar: true, tabBarWidth: 1_032, on: .pad), "iPad portrait")
        XCTAssertTrue(DocumentToolbarLayout.showsControlsInTabBar(usesControlRow: true, showsTabBar: true, tabBarWidth: 510, on: .pad), "Half of iPad portrait")
        XCTAssertTrue(DocumentToolbarLayout.showsControlsInTabBar(usesControlRow: true, showsTabBar: true, tabBarWidth: minimumWidth, on: .pad))
        XCTAssertFalse(DocumentToolbarLayout.showsControlsInTabBar(usesControlRow: true, showsTabBar: true, tabBarWidth: minimumWidth - 1, on: .pad))
        XCTAssertFalse(DocumentToolbarLayout.showsControlsInTabBar(usesControlRow: true, showsTabBar: true, tabBarWidth: 402, on: .pad), "Too narrow beside two tabs")
        XCTAssertTrue(DocumentToolbarLayout.showsControlsInTabBar(usesControlRow: true, showsTabBar: true, tabBarWidth: 334, on: .phone),
                      "Half of iPhone Duo open and upright: beside its one tab, not a third row")
        XCTAssertFalse(DocumentToolbarLayout.showsControlsInTabBar(usesControlRow: true, showsTabBar: false, tabBarWidth: 1_032, on: .pad), "Focus hides the tab bar")
        XCTAssertFalse(DocumentToolbarLayout.showsControlsInTabBar(usesControlRow: false, showsTabBar: true, tabBarWidth: 1_376, on: .pad), "The toolbar has room")
        XCTAssertFalse(DocumentToolbarLayout.showsControlsInTabBar(usesControlRow: true, showsTabBar: true, tabBarWidth: nil, on: .pad), "Not measured yet")
    }

    /// The tool kinds and the stored state as main, without the laser pointer, reads them.
    private enum ToolKindWithoutLaser: String, Codable { case ink, eraser, lasso }
    private struct StoredStateWithoutLaser: Codable {
        var toolInUse: ToolKindWithoutLaser
        var presets: [InkPreset]
        var presetInUseIndex: Int
        var erasesWholeStrokes: Bool
        var eraserWidth: Double
        var eraserWidthChoices: [Double]?
    }

    func testTheLaserIsNeverSavedSoABuildWithoutItKeepsThePresets() throws {
        let toolbox = PencilToolbox(defaults: defaults)
        toolbox.chooseInk(.fountainPen)
        toolbox.use(.eraser)
        toolbox.use(.laser)
        XCTAssertEqual(toolbox.toolInUse, .laser)
        let saved = try XCTUnwrap(defaults.data(forKey: PencilToolbox.storageKey))
        if let exportPath = ProcessInfo.processInfo.environment["GRAPHITE_TOOLBOX_STATE_EXPORT"] { try saved.write(to: URL(fileURLWithPath: exportPath)) }
        let readWithoutLaser = try JSONDecoder().decode(StoredStateWithoutLaser.self, from: saved)
        XCTAssertEqual(readWithoutLaser.toolInUse, .eraser, "The tool before the laser is saved in its place.")
        XCTAssertEqual(readWithoutLaser.presets.first?.ink, .fountainPen, "The presets survive.")
        // Read again, the toolbox has the eraser, not the laser.
        XCTAssertEqual(PencilToolbox(defaults: defaults).toolInUse, .eraser)
        // The laser straight after a launch saves the tool the launch had.
        let relaunched = PencilToolbox(defaults: defaults)
        relaunched.use(.laser)
        XCTAssertEqual(try JSONDecoder().decode(StoredStateWithoutLaser.self, from: try XCTUnwrap(defaults.data(forKey: PencilToolbox.storageKey))).toolInUse, .eraser)
    }

    /// The text highlighter, like the laser, is put away with the app: the tool before it is saved, so a build without
    /// it reads the state and keeps the presets; it draws no ink and takes none of the bar's colours.
    func testTheTextHighlighterIsNeverSavedAndDrawsNoInk() throws {
        let toolbox = PencilToolbox(defaults: defaults)
        toolbox.use(.lasso)
        toolbox.use(.textHighlighter)
        XCTAssertEqual(toolbox.toolInUse, .textHighlighter)
        let saved = try XCTUnwrap(defaults.data(forKey: PencilToolbox.storageKey))
        XCTAssertEqual(try JSONDecoder().decode(StoredStateWithoutLaser.self, from: saved).toolInUse, .lasso)
        XCTAssertEqual(PencilToolbox(defaults: defaults).toolInUse, .lasso)
        XCTAssertFalse(PencilToolKind.textHighlighter.drawsInk)
        XCTAssertFalse(PencilToolRowLayout.offersColors(toolInUse: .textHighlighter))
        XCTAssertNotEqual(PencilToolKind.textHighlighter.symbolName, PencilInk.highlighter.symbolName,
                          "The text highlighter is told apart from the Pencil's freehand highlighter on the bar.")
    }

    /// The bar's size dots show the widths they stand for: a width changed in its popover
    /// changes its dot, every ink's three sizes are told apart, and every dot stays visible
    /// and inside its button.
    func testTheSizeDotsFollowTheirWidthsWithinAVisibleRange() {
        // The reported case: monoline from 1.4 mm down to 0.2 mm and back.
        let monolineBroad = PencilSizeDot.diameter(forWidth: 1.4 / PencilWidthText.millimetersPerPoint)
        let monolineFine = PencilSizeDot.diameter(forWidth: 0.2 / PencilWidthText.millimetersPerPoint)
        XCTAssertGreaterThan(monolineBroad - monolineFine, 6)
        for ink in PencilInk.allCases {
            let diameters = ink.widthChoices.map(PencilSizeDot.diameter(forWidth:))
            for (smaller, larger) in zip(diameters, diameters.dropFirst()) {
                XCTAssertGreaterThan(larger - smaller, 1.5, "\(ink): its three sizes look different.")
            }
            for width in [ink.widthRange.lowerBound, ink.widthRange.upperBound] {
                let diameter = PencilSizeDot.diameter(forWidth: width)
                XCTAssertGreaterThanOrEqual(diameter, PencilSizeDot.smallestDiameter)
                XCTAssertLessThanOrEqual(diameter, PencilSizeDot.largestDiameter)
            }
        }
        XCTAssertLessThanOrEqual(PencilSizeDot.largestDiameter, 28, "Inside the 28-point button.")
        XCTAssertEqual(PencilSizeDot.diameter(forWidth: 100), PencilSizeDot.largestDiameter, "The broadest eraser is clamped.")
        XCTAssertEqual(PencilSizeDot.diameter(forWidth: 0.1), PencilSizeDot.smallestDiameter)
        XCTAssertEqual(PencilSizeDot.diameter(forWidth: .nan), PencilSizeDot.smallestDiameter)
    }
}
