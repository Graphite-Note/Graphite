/**
 * File: PencilToolbox.swift
 * -------------------------
 * Layer: UI
 * Description: The state of one Pencil bar: the tool in use, among the presets and the eraser every bar shares
 *              (`PencilToolSet`). Each side of a split has one of its own (`SidePencilToolboxes`).
 *
 * Authors: Bahey Shalash
 * Version: 0.24
 * Date: 27/12/2026
 */

import SwiftUI
import GraphiteCore
#if canImport(UIKit)
import UIKit
#endif

/// The state of a fixed tool bar: the tool in use and the ruler, over the ink presets and the eraser that every bar
/// shares and that are kept between launches (`PencilToolSet`).
///
/// Each side of a split has a toolbox of its own, so a pen taken up for one PDF leaves the tool of the PDF beside it as
/// it was. A color or a size changed changes the pen itself, on both sides, as a pen lent across a desk does.
@MainActor @Observable
final class PencilToolbox {
    static let shared = PencilToolbox()
    static let storageKey = PencilToolSet.storageKey
    static let maximumPresetCount = PencilToolSet.maximumPresetCount
    /// The three sizes the eraser that removes only the ink it passes over starts with (`PencilEraserWidths`).
    static let defaultEraserWidthChoices: [Double] = PencilEraserWidths.defaultChoices
    /// The widths those sizes can be changed to, in points of the page.
    static let eraserWidthRange: ClosedRange<Double> = PencilEraserWidths.range

    /// Posted, with the toolbox as its object, as soon as the tool in use or anything about
    /// it changes. Canvases take the new tool then, before the next touch arrives, rather
    /// than when SwiftUI next updates their view.
    static let selectionDidChange = Notification.Name("GraphitePencilToolboxSelectionDidChange")

    /// The presets and the eraser, shared with the other sides' toolboxes.
    let toolSet: PencilToolSet
    /// The window one of whose sides has this toolbox; nil for one that is not a side's.
    @ObservationIgnored weak var window: SidePencilToolboxes?
    private(set) var toolInUse: PencilToolKind { didSet { toolChanged() } }
    /// The preset in use, by its identifier: another side can add or remove a preset before it.
    private var presetInUseIdentifier: UUID { didSet { toolChanged() } }
    /// Where that preset was when it was taken up, for when another side has removed it since.
    @ObservationIgnored private var presetPlaceWhenTakenUp: Int

    var presets: [InkPreset] { toolSet.presets }
    var presetInUseIndex: Int {
        presets.firstIndex { preset in preset.id == presetInUseIdentifier } ?? min(presetPlaceWhenTakenUp, presets.count - 1)
    }
    var erasesWholeStrokes: Bool {
        get { toolSet.erasesWholeStrokes }
        set { toolSet.erasesWholeStrokes = newValue }
    }
    var eraserWidth: Double { toolSet.eraserWidth }
    /// The pixel eraser's three sizes on the bar; a second tap on the one in use changes it.
    var eraserWidthChoices: [Double] { toolSet.eraserWidthChoices }
    /// While a size's width is dragged in its popover, the canvases take each step at once but
    /// the state is saved once, when the drag ends (`PencilToolSet.isAdjustingWidth`).
    var isAdjustingWidth: Bool {
        get { toolSet.isAdjustingWidth }
        set { toolSet.isAdjustingWidth = newValue }
    }
    /// How many points of the screen a point of ink takes on the canvas last given a tool or
    /// written on: its zoom times the scale of the page under it. A width is in points of the
    /// page or drawing, so the width popover draws its sample at this scale, as wide as the
    /// stroke will be (HUNT-406).
    var screenPointsPerInkPoint: Double = 1

    /// Takes the scale of the canvas in a window given a tool or written on (HUNT-406).
    func followInkScale(onScreen scale: Double) {
        guard scale.isFinite, scale > 0, abs(screenPointsPerInkPoint - scale) > 0.001 else { return }
        screenPointsPerInkPoint = scale
    }

    /// How wide a stroke of `width` points of the page is on a screen showing a point of ink
    /// `screenPointsPerInkPoint` points wide.
    static func screenWidth(ofWidth width: Double, screenPointsPerInkPoint: Double) -> Double {
        width * (screenPointsPerInkPoint.isFinite && screenPointsPerInkPoint > 0 ? screenPointsPerInkPoint : 1)
    }
    /// The ruler is put away with the app, like a real one.
    var isRulerActive = false { didSet { announceChange() } }

    convenience init(defaults: UserDefaults = .standard) {
        self.init(toolSet: PencilToolSet(defaults: defaults))
    }

    /// A toolbox over tools other toolboxes may use as well. It starts with the tool last taken up in any of them.
    init(toolSet: PencilToolSet) {
        self.toolSet = toolSet
        toolInUse = toolSet.toolLastTakenUp
        presetInUseIdentifier = toolSet.presets[toolSet.presetIndexLastTakenUp].id
        presetPlaceWhenTakenUp = toolSet.presetIndexLastTakenUp
        toolSet.add(self)
    }

    /// The tool in use changed: it is kept for the next launch, and the canvases take it.
    private func toolChanged() {
        toolSet.keepToolTakenUp(toolInUse, presetIndex: presetInUseIndex)
        wasUsed()
        announceChange()
    }

    /// Tells the canvases that follow this toolbox to take its tool again.
    func announceChange() {
        NotificationCenter.default.post(name: Self.selectionDidChange, object: self)
    }

    // MARK: The side in use

    /// A number that is higher the later the toolbox was used, so Apple Pencil's double tap and squeeze, which name no
    /// side, are answered by the side last written on, tapped or given a tool.
    @ObservationIgnored private(set) var lastUse = 0

    func wasUsed() {
        lastUse = toolSet.nextUse()
    }

    @ObservationIgnored private var lastPencilGestureTimestamp: TimeInterval?

    /// Whether an Apple Pencil gesture is one not yet answered: every bar on screen hears it.
    func acceptsPencilGesture(at timestamp: TimeInterval) -> Bool {
        guard timestamp != lastPencilGestureTimestamp else { return false }
        lastPencilGestureTimestamp = timestamp
        return true
    }

    // MARK: Tools

    /// The ink preset in use, or the one last in use while erasing or selecting.
    var presetInUse: InkPreset { presets[presetInUseIndex] }

    /// A tool of the bar, told apart from the others by its kind and, for an ink, its preset.
    struct Tool: Equatable {
        var kind: PencilToolKind
        var presetIdentifier: UUID
    }

    /// The tool in use, told apart from every other.
    var toolTakenUp: Tool { Tool(kind: toolInUse, presetIdentifier: presetInUse.id) }
    /// The tool in use before the last change of tool, which Apple Pencil's "switch to the
    /// previous tool" takes up again. Not kept between launches, as Apple's palette does not.
    @ObservationIgnored private(set) var previousTool: Tool?

    /// Makes a change of tool and remembers the tool it replaced.
    private func changeTool(_ change: () -> Void) {
        let toolBefore = toolTakenUp
        change()
        if toolTakenUp != toolBefore { previousTool = toolBefore }
    }

    func use(_ kind: PencilToolKind) {
        changeTool { if toolInUse != kind { toolInUse = kind } }
    }

    func usePreset(at presetIndex: Int) {
        guard presets.indices.contains(presetIndex) else { return }
        changeTool {
            if presetInUseIndex != presetIndex { takeUpPreset(at: presetIndex) }
            if toolInUse != .ink { toolInUse = .ink }
        }
    }

    private func takeUpPreset(at presetIndex: Int) {
        presetPlaceWhenTakenUp = presetIndex
        presetInUseIdentifier = presets[presetIndex].id
    }

    /// Takes up the tool in use before the last change, as a double tap or squeeze of Apple
    /// Pencil does when set to switch to the previous tool. A preset removed meanwhile is
    /// replaced by the one in use. With no earlier tool, as just after launch, the gesture
    /// still answers: it takes up the eraser, which is what a double tap does by default.
    func switchToPreviousTool() {
        guard let previousTool else {
            use(.eraser)
            return
        }
        let presetIndex = presets.firstIndex { preset in preset.id == previousTool.presetIdentifier } ?? presetInUseIndex
        changeTool {
            if presetInUseIndex != presetIndex { takeUpPreset(at: presetIndex) }
            if toolInUse != previousTool.kind { toolInUse = previousTool.kind }
        }
    }

    /// Takes up the eraser, or, when it is in use, the tool before it: Apple Pencil's
    /// "switch between the current tool and the eraser".
    func switchToEraser() {
        guard toolInUse == .eraser else { use(.eraser); return }
        if let previousTool, previousTool.kind != .eraser { switchToPreviousTool() } else { use(.ink) }
    }

    /// Gives the ink in use the color. With the eraser or the lasso in use, the ink last in
    /// use takes the color and is in use again: choosing a color means wanting to draw.
    func chooseColor(hex: String) {
        guard let canonicalHex = TextColorMarkup.canonicalHex(hex) else { return }
        use(.ink)
        changePresetInUse { preset in preset.colorHex = canonicalHex }
    }

    /// Any width the ink can draw, as the options' slider gives it. The size in use on the
    /// bar, when the width was one of the three, takes the new width.
    func chooseWidth(_ width: Double) {
        guard toolInUse == .ink, width.isFinite, presetInUse.ink.widthRange.contains(width), presetInUse.width != width else { return }
        if let chosenWidthIndex {
            changeWidthChoice(at: chosenWidthIndex, to: width)
        } else {
            changePresetInUse { preset in preset.width = width }
        }
    }

    /// Which of the three sizes of the ink in use is chosen; nil when its width is none of them.
    var chosenWidthIndex: Int? { presetInUse.widthChoices.firstIndex(of: presetInUse.width) }

    /// Draws with one of the three sizes of the ink in use.
    func useWidthChoice(at choiceIndex: Int) {
        guard toolInUse == .ink, presetInUse.widthChoices.indices.contains(choiceIndex) else { return }
        let width = presetInUse.widthChoices[choiceIndex]
        changePresetInUse { preset in preset.width = width }
    }

    /// Gives one of the three sizes of the ink in use another width, kept within what the
    /// ink draws, and draws with it.
    func changeWidthChoice(at choiceIndex: Int, to width: Double) {
        guard toolInUse == .ink, presetInUse.widthChoices.indices.contains(choiceIndex), width.isFinite else { return }
        let widthRange = presetInUse.ink.widthRange
        changePresetInUse { preset in
            preset.widthChoices[choiceIndex] = min(max(width, widthRange.lowerBound), widthRange.upperBound)
            preset.width = preset.widthChoices[choiceIndex]
        }
    }

    func chooseOpacity(_ opacity: Double) {
        guard toolInUse == .ink, opacity.isFinite, InkPreset.opacityRange.contains(opacity), presetInUse.opacity != opacity else { return }
        changePresetInUse { preset in preset.opacity = opacity }
    }

    /// Turns the preset in use into another ink, with the width and sizes this tool last had as that ink
    /// (`InkPreset.become`).
    func chooseInk(_ ink: PencilInk) {
        guard toolInUse == .ink else { return }
        changePresetInUse { preset in preset.become(ink) }
    }

    private func changePresetInUse(_ change: (inout InkPreset) -> Void) {
        toolSet.changePreset(at: presetInUseIndex, change)
    }

    var canAddPreset: Bool { presets.count < Self.maximumPresetCount }
    var canRemovePreset: Bool { presets.count > 1 }

    /// Adds a copy of the preset in use after it and takes it up, to be set up differently.
    func addPreset() {
        guard canAddPreset else { return }
        var preset = presetInUse
        preset.id = UUID()
        let newPresetIndex = presetInUseIndex + 1
        toolSet.insertPreset(preset, at: newPresetIndex)
        usePreset(at: newPresetIndex)
    }

    func removePresetInUse() {
        guard canRemovePreset else { return }
        let removedIndex = presetInUseIndex
        // The one that takes its place is taken up first: the presets are never without the one in use.
        takeUpPreset(at: removedIndex == presets.count - 1 ? removedIndex - 1 : removedIndex + 1)
        toolSet.removePreset(at: removedIndex)
        presetPlaceWhenTakenUp = presetInUseIndex
        toolSet.keepToolTakenUp(toolInUse, presetIndex: presetInUseIndex)
    }

    func chooseEraserWidth(_ width: Double) {
        guard eraserWidthChoices.contains(width), eraserWidth != width else { return }
        toolSet.eraserWidth = width
    }

    /// Erases with one of the eraser's three sizes. A width is the pixel eraser's, so a size
    /// chosen while the eraser removes whole strokes turns it to erasing pixels: the bar
    /// shows the eraser's sizes in both kinds, as it shows an ink's.
    func useEraserWidthChoice(at choiceIndex: Int) {
        guard eraserWidthChoices.indices.contains(choiceIndex) else { return }
        if toolInUse != .eraser { use(.eraser) }
        if erasesWholeStrokes { erasesWholeStrokes = false }
        chooseEraserWidth(eraserWidthChoices[choiceIndex])
    }

    /// Which of the eraser's three sizes is in use; nil while it removes whole strokes.
    var chosenEraserWidthIndex: Int? { erasesWholeStrokes ? nil : eraserWidthChoices.firstIndex(of: eraserWidth) }

    /// Gives one of the eraser's three sizes another width, the nearest of its steps
    /// (`PencilEraserWidths.steps`) within `eraserWidthRange`, and erases with it.
    func changeEraserWidthChoice(at choiceIndex: Int, to width: Double) {
        guard eraserWidthChoices.indices.contains(choiceIndex), width.isFinite else { return }
        let erasingWidth = PencilEraserWidths.snapped(width)
        if eraserWidthChoices[choiceIndex] != erasingWidth { toolSet.eraserWidthChoices[choiceIndex] = erasingWidth }
        if eraserWidth != erasingWidth { toolSet.eraserWidth = erasingWidth }
    }

    var selection: PencilToolSelection {
        PencilToolSelection(kind: toolInUse, preset: presetInUse, erasesWholeStrokes: erasesWholeStrokes,
                            eraserWidth: eraserWidth, isRulerActive: isRulerActive)
    }
}
