/**
 * File: PencilToolSet.swift
 * -------------------------
 * Layer: UI
 * Description: The Pencil bars' ink presets and eraser, shared by every side of every window and kept between launches.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */

import Foundation
import Observation

/// The ink presets and the eraser of the Pencil bars, kept between launches with the tool last taken up.
///
/// There is one for the whole app. Each side of a split takes up a tool from it by itself (`PencilToolbox`).
@MainActor @Observable
final class PencilToolSet {
    static let storageKey = "GraphitePencilToolbox.v2"
    static let maximumPresetCount = 6

    static var defaultPresets: [InkPreset] { [InkPreset(ink: .pen), InkPreset(ink: .pencil), InkPreset(ink: .highlighter)] }

    private struct StoredState: Codable {
        var toolInUse: PencilToolKind
        var presets: [InkPreset]
        var presetInUseIndex: Int
        var erasesWholeStrokes: Bool
        var eraserWidth: Double
        /// Absent from a state saved before the eraser's sizes could be changed.
        var eraserWidthChoices: [Double]?
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let toolboxes = NSHashTable<PencilToolbox>.weakObjects()

    private(set) var presets: [InkPreset] { didSet { changed() } }
    var erasesWholeStrokes: Bool { didSet { changed() } }
    var eraserWidth: Double { didSet { changed() } }
    var eraserWidthChoices: [Double] { didSet { changed() } }
    /// While a size's width is dragged in its popover, the canvases take each step at once but
    /// the state is saved once, when the drag ends: each step wrote the whole toolbox to the
    /// defaults, waking everything that follows them (HUNT-405).
    @ObservationIgnored var isAdjustingWidth = false {
        didSet { if oldValue, !isAdjustingWidth { save() } }
    }

    /// The tool last taken up in any toolbox, which the next launch and a side opened now start with. The laser points
    /// while presenting and is put away with the app, so the tool before it is kept; and a build without it could not
    /// read a saved state naming it, and would start with its default presets.
    @ObservationIgnored private(set) var toolLastTakenUp: PencilToolKind
    @ObservationIgnored private(set) var presetIndexLastTakenUp: Int

    init(defaults: UserDefaults) {
        self.defaults = defaults
        // What cannot be read is replaced by the tools a new bar has.
        let stored = defaults.data(forKey: Self.storageKey).flatMap { storedState in try? JSONDecoder().decode(StoredState.self, from: storedState) }
        var storedPresets = (stored?.presets ?? []).prefix(Self.maximumPresetCount).map(\.validated)
        // Two presets with one identifier would be one button to the bar.
        if Set(storedPresets.map(\.id)).count != storedPresets.count { storedPresets = [] }
        let hasStoredPresets = !storedPresets.isEmpty
        if !hasStoredPresets { storedPresets = Self.defaultPresets }
        presets = storedPresets
        presetIndexLastTakenUp = hasStoredPresets ? min(max(stored?.presetInUseIndex ?? 0, 0), storedPresets.count - 1) : 0
        toolLastTakenUp = stored?.toolInUse ?? .ink
        erasesWholeStrokes = stored?.erasesWholeStrokes ?? true
        let storedEraserWidths = PencilEraserWidths.restored(choices: stored?.eraserWidthChoices, widthInUse: stored?.eraserWidth)
        eraserWidthChoices = storedEraserWidths.choices
        eraserWidth = storedEraserWidths.widthInUse
    }

    @ObservationIgnored private var useCount = 0
    /// A number for a use of one of the toolboxes, higher than every one before it (`PencilToolbox.lastUse`).
    func nextUse() -> Int {
        useCount += 1
        return useCount
    }

    func add(_ toolbox: PencilToolbox) {
        toolboxes.add(toolbox)
    }

    /// Keeps the tool a toolbox took up, for the next launch and the next side opened.
    func keepToolTakenUp(_ tool: PencilToolKind, presetIndex: Int) {
        let keptTool = tool.isPutAwayWithApp ? toolLastTakenUp : tool
        guard toolLastTakenUp != keptTool || presetIndexLastTakenUp != presetIndex else { return }
        toolLastTakenUp = keptTool
        presetIndexLastTakenUp = presetIndex
        if !isAdjustingWidth { save() }
    }

    /// Changes a preset, for every side that draws with it. A change to what it already is tells no one.
    func changePreset(at presetIndex: Int, _ change: (inout InkPreset) -> Void) {
        guard presets.indices.contains(presetIndex) else { return }
        var preset = presets[presetIndex]
        change(&preset)
        if preset != presets[presetIndex] { presets[presetIndex] = preset }
    }

    func insertPreset(_ preset: InkPreset, at presetIndex: Int) {
        guard presets.count < Self.maximumPresetCount else { return }
        let placeAmongPresets = min(max(presetIndex, 0), presets.count)
        if placeAmongPresets <= presetIndexLastTakenUp { presetIndexLastTakenUp += 1 }
        presets.insert(preset, at: placeAmongPresets)
    }

    /// Removes a preset, but never the last one: a bar always has something to draw with.
    func removePreset(at presetIndex: Int) {
        guard presets.count > 1, presets.indices.contains(presetIndex) else { return }
        if presetIndex < presetIndexLastTakenUp || presetIndexLastTakenUp == presets.count - 1 { presetIndexLastTakenUp -= 1 }
        presets.remove(at: presetIndex)
    }

    private func changed() {
        if !isAdjustingWidth { save() }
        for toolbox in toolboxes.allObjects { toolbox.announceChange() }
    }

    private func save() {
        let state = StoredState(toolInUse: toolLastTakenUp, presets: presets, presetInUseIndex: presetIndexLastTakenUp,
                                erasesWholeStrokes: erasesWholeStrokes, eraserWidth: eraserWidth, eraserWidthChoices: eraserWidthChoices)
        defaults.set(try? JSONEncoder().encode(state), forKey: Self.storageKey) // Names and finite numbers always encode.
    }
}
