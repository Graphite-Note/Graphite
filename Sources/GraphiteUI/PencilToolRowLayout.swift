/**
 * File: PencilToolRowLayout.swift
 * -------------------------------
 * Layer: UI
 * Description: The Pencil bar's forms and how closely it sets its buttons: which tools, sizes, colors and toggles a bar
 *              of a given width shows, how wide each form is, how many colors its strip shows at once (more scroll
 *              sideways inside it), and which controls move, least used first, into the one control that opens the rest.
 *
 * Authors: Bahey Shalash
 * Version: 0.8
 * Date: 24/12/2026
 */

import GraphiteCore

/// The pure part of the Pencil bar's forms: nothing here draws. The bar (`PencilToolRow`) builds each form at the widths
/// given here, so the widths below are the bar's own, and tries them in `preferredArrangements`' order.
enum PencilToolRowLayout {
    /// A tool of the bar's row: one of the ink presets by position, or one of the other tools.
    enum Tool: Hashable {
        case preset(index: Int)
        case eraser, lasso, laser, textHighlighter, text
    }

    /// The tools of the row in the order the bar shows them: the presets, the eraser, the lasso, the laser pointer,
    /// then the text highlighter and the text tool where the page has them.
    static func tools(presetCount: Int, offersTextMarking: Bool, offersTextBoxes: Bool) -> [Tool] {
        var tools = (0..<max(presetCount, 0)).map { presetIndex in Tool.preset(index: presetIndex) }
        tools += [.eraser, .lasso, .laser]
        if offersTextMarking { tools.append(.textHighlighter) }
        if offersTextBoxes { tools.append(.text) }
        return tools
    }

    /// Which tools a bar that keeps room for `shownCount` of them shows, and which it folds into its control. The tools
    /// shown are the first ones, but the tool in use is always among them: it takes the last place when it would have
    /// been folded, so the person always sees what they write with.
    /// - Parameters:
    ///   - tools: Every tool of the row, in order.
    ///   - shownCount: How many the bar has room for; at least one is always shown.
    ///   - toolInUse: The tool in use, nil when it is not among `tools` (the text tool where no text boxes are placed).
    static func split(_ tools: [Tool], showing shownCount: Int, toolInUse: Tool?) -> (shown: [Tool], folded: [Tool]) {
        let limit = max(1, min(shownCount, tools.count))
        guard limit < tools.count else { return (tools, []) }
        var kept = Set(tools.prefix(limit))
        if let toolInUse, tools.contains(toolInUse), !kept.contains(toolInUse), let lastKept = tools.prefix(limit).last {
            kept.remove(lastKept)
            kept.insert(toolInUse)
        }
        return (tools.filter { tool in kept.contains(tool) }, tools.filter { tool in !kept.contains(tool) })
    }

    /// The tools the folded forms keep on the bar: the ones a person writes with (every ink preset, the eraser and the
    /// lasso), and the tool in use wherever it is, in the bar's order. The laser pointer, the text highlighter and the text
    /// tool, used now and then rather than while writing, go behind the More control, so a PDF's
    /// folded bar is as wide as before the text highlighter and keeps every color upright beside the sidebar.
    static func compactSplit(_ tools: [Tool], toolInUse: Tool?) -> (shown: [Tool], folded: [Tool]) {
        let shown = tools.filter { tool in
            switch tool {
            case .preset, .eraser, .lasso: true
            case .laser, .textHighlighter, .text: tool == toolInUse
            }
        }
        return (shown, tools.filter { tool in !shown.contains(tool) })
    }

    // MARK: Densities and forms

    /// How closely the bar sets its buttons. Each button is touched over the row's whole height and its own width; a
    /// narrower bar puts them closer and draws the color dots smaller before it moves anything into a menu.
    struct Density: Hashable {
        /// The width of a tool, a toggle, Add Image or the More control.
        let toolPitch: Double
        /// The width of each of the three sizes.
        let sizePitch: Double
        /// The width of a color, its dot centered in it.
        let swatchPitch: Double
        let swatchDiameter: Double
        /// A hairline with room on both sides.
        let separatorWidth: Double
        /// The room at each end of the row.
        let edgeInset: Double

        static let regular = Density(toolPitch: 36, sizePitch: 36, swatchPitch: 32, swatchDiameter: 22, separatorWidth: 13, edgeInset: 10)
        static let tight = Density(toolPitch: 32, sizePitch: 30, swatchPitch: 28, swatchDiameter: 20, separatorWidth: 9, edgeInset: 6)
        /// Mini colors: 16-point dots 22 points apart, the closest a finger still picks one from its neighbors.
        static let tightest = Density(toolPitch: 28, sizePitch: 26, swatchPitch: 22, swatchDiameter: 16, separatorWidth: 5, edgeInset: 4)

        /// The ring around the color in use, three points clear of its dot on each side.
        var swatchRingDiameter: Double { swatchDiameter + 6 }
        /// Other Color, the system's color well, which draws its own wheel and needs 28 points.
        var otherColorWidth: Double { max(swatchPitch, 28) }
        /// The side of a tool's or a size's selected fill: the pitch, at most the 36-point button.
        var toolSide: Double { min(toolPitch, 36) }
        var sizeSide: Double { min(sizePitch, 36) }
    }

    /// What a folded form puts behind the bar's More control, least used first: each stage folds everything the one
    /// before it folds, and more (HUNT-317's order).
    enum FoldStage: Int, Comparable, CaseIterable {
        /// The laser pointer, the text highlighter and the text tool: presenting, marking and typing, not
        /// writing.
        case occasionalTools
        /// Also the tool's own choices (the eraser's kind, the lasso's type), Other Color with its plus, and Shapes, which
        /// is switched once for a session.
        case choicesAndShapes
        /// Also Add Image, used once a page: only where every color would not fit beside it.
        case addImage

        static func < (earlierStage: FoldStage, laterStage: FoldStage) -> Bool { earlierStage.rawValue < laterStage.rawValue }
    }

    /// One form of the bar.
    enum Arrangement: Hashable {
        /// Everything on the bar: every tool, the tool's own choices and sizes, every color with Other Color and the
        /// plus, Shapes, Ruler and Add Image. Nothing is behind a menu.
        case whole(Density)
        /// The whole row at the mini density with what `FoldStage` names behind one More control. The ink presets, the
        /// eraser, the lasso, the tool in use, the sizes, every color and the ruler stay on the bar at every stage.
        case folded(FoldStage)
        /// The last stage with its colors in a strip narrower than `maximumVisibleSwatchCount`, as wide as
        /// `visibleSwatchCount` whole colors, so none is ever cut in half: only where that many do not fit even at the
        /// mini size.
        case compactWithScrollingColors(visibleSwatchCount: Int)
        /// Fewer tools, with the rest, the colors and the toggles behind one control: a window too narrow for any other.
        case condensed
    }

    /// The forms the bar tries, widest first, before the scrolling colors and the condensed form; the first that fits
    /// is shown. The gaps and button widths shrink first, then the color dots (to 16 points), and only then do the
    /// least used controls move into the More control, a stage at a time.
    static let preferredArrangements: [Arrangement] = [.whole(.regular), .whole(.tight), .whole(.tightest)]
        + FoldStage.allCases.map { foldStage in Arrangement.folded(foldStage) }

    /// What a form shows on the bar and what it puts behind its More control: the decision the bar builds its row from.
    struct Placement: Equatable {
        var density: Density
        var shownTools: [Tool]
        /// The tools behind the More control: none on the whole bar.
        var foldedTools: [Tool]
        var showsToolChoices: Bool
        var showsSizes: Bool
        /// Whether black and every favorite color, or the highlighter's colors, are on the bar, in their strip.
        var showsSwatches: Bool
        /// How many colors the strip shows at once when it shows fewer than it holds (the rest scroll sideways inside
        /// it); nil where every color shows.
        var scrollingSwatchCount: Int?
        /// The plus that saves a color as a swatch, after the strip: on the bar in every form that shows the colors.
        var showsAddColor: Bool
        var showsOtherColor: Bool
        var showsShapes: Bool
        var showsAddImage: Bool
        var hasMoreControl: Bool
        /// The Ruler is on the bar in every form but the condensed one.
        var showsRuler: Bool { true }
    }

    /// What `arrangement` shows for `contents`; nil for the condensed form, which keeps the rest behind its one control
    /// and picks its tools by the room left (`split`).
    static func placement(of arrangement: Arrangement, holding contents: Contents) -> Placement? {
        let foldStage: FoldStage?
        let density: Density
        var scrollingSwatchCount: Int?
        switch arrangement {
        case .whole(let wholeDensity): (foldStage, density) = (nil, wholeDensity)
        case .folded(let stage): (foldStage, density) = (stage, .tightest)
        case .compactWithScrollingColors(let visibleSwatchCount): (foldStage, density, scrollingSwatchCount) = (.addImage, .tightest, visibleSwatchCount)
        case .condensed: return nil
        }
        let tools = foldStage == nil ? (shown: contents.tools, folded: []) : compactSplit(contents.tools, toolInUse: contents.toolInUse)
        /// Whether the form keeps on the bar what `stage` folds.
        func keepsWhat(_ stage: FoldStage) -> Bool { foldStage.map { foldStage in foldStage < stage } ?? true }
        let showsSwatches = contents.offersColors && contents.swatchCount > 0
        if scrollingSwatchCount == nil, contents.swatchCount > maximumVisibleSwatchCount { scrollingSwatchCount = maximumVisibleSwatchCount }
        return Placement(density: density, shownTools: tools.shown, foldedTools: tools.folded, showsToolChoices: keepsWhat(.choicesAndShapes),
                         showsSizes: contents.sizeCount > 0, showsSwatches: showsSwatches, scrollingSwatchCount: scrollingSwatchCount,
                         showsAddColor: contents.offersColors && contents.showsAddColor, showsOtherColor: contents.offersColors && keepsWhat(.choicesAndShapes),
                         showsShapes: keepsWhat(.choicesAndShapes), showsAddImage: contents.offersImages && keepsWhat(.addImage),
                         hasMoreControl: foldStage != nil)
    }

    /// The fewest colors a scrolling strip shows; narrower than that the colors go behind the condensed form's control.
    static let minimumVisibleSwatchCount = 3
    /// The most colors the strip shows at once: black and the eight default favorite colors, the reported set on
    /// 2026-11-14. A color saved past them scrolls inside the strip, so the bar stays as wide as it was (section 3 of
    /// Docs/PDF-annotation-todo.md).
    static let maximumVisibleSwatchCount = 9

    /// What a bar holds, counted for its widths.
    struct Contents: Equatable {
        /// Every tool of the row, in order (`tools(presetCount:offersTextMarking:offersTextBoxes:)`).
        var tools: [Tool]
        var toolInUse: Tool?
        /// Three for an ink or the eraser; none for the other tools, which have no width.
        var sizeCount: Int
        /// Whether the tool in use takes a color: not the laser pointer, the text tool or the text highlighter.
        var offersColors: Bool
        /// Black and the favorite colors, or the highlighter's colors; none for a tool that takes no color.
        var swatchCount: Int
        /// Whether the plus that saves a color as a swatch shows: wherever the colors do.
        var showsAddColor: Bool
        /// Whether Add Image is on the bar.
        var offersImages: Bool
        /// The width of the tool's own choices on the whole form (the eraser's kind, the lasso's type), which the system
        /// draws and only the bar measures; none for an ink.
        var toolChoicesWidth: Double = 0
    }

    /// How wide the bar is in `arrangement` holding `contents`; nil for the condensed form, the last resort.
    static func width(of arrangement: Arrangement, holding contents: Contents) -> Double? {
        guard let placement = placement(of: arrangement, holding: contents) else { return nil }
        let density = placement.density
        let swatchCount = placement.scrollingSwatchCount ?? contents.swatchCount
        let colors = (placement.showsSwatches ? Double(swatchCount) * density.swatchPitch : 0)
            + (placement.showsAddColor ? density.swatchPitch : 0) + (placement.showsOtherColor ? density.otherColorWidth : 0)
        let toggleCount = [placement.showsShapes, placement.showsRuler, placement.showsAddImage, placement.hasMoreControl].filter { isShown in isShown }.count
        let choicesAndSizes = (placement.showsToolChoices ? contents.toolChoicesWidth : 0) + Double(contents.sizeCount) * density.sizePitch
        return rowWidth([Double(placement.shownTools.count) * density.toolPitch, choicesAndSizes, colors, Double(toggleCount) * density.toolPitch],
                        density: density)
    }

    /// The row's sections side by side, a separator between each two that show, inside the row's ends.
    private static func rowWidth(_ sectionWidths: [Double], density: Density) -> Double {
        let shownSections = sectionWidths.filter { sectionWidth in sectionWidth > 0 }
        return 2 * density.edgeInset + shownSections.reduce(0, +) + Double(max(shownSections.count - 1, 0)) * density.separatorWidth
    }

    /// The last fold stage with scrolling colors for a bar `availableWidth` wide: as many whole colors as fit beside the
    /// rest. Nil where the strip's whole width fits (a folded form is then shown) or fewer than
    /// `minimumVisibleSwatchCount` would.
    static func scrollingColorsArrangement(forWidth availableWidth: Double, holding contents: Contents) -> Arrangement? {
        let density = Density.tightest
        guard contents.swatchCount > minimumVisibleSwatchCount else { return nil }
        // One color shown, less its width: the section, its separator and the plus stay counted.
        let widthWithoutColors = (width(of: .compactWithScrollingColors(visibleSwatchCount: 1), holding: contents) ?? .infinity) - density.swatchPitch
        let fittingCount = Int(((availableWidth - widthWithoutColors) / density.swatchPitch).rounded(.down))
        guard fittingCount >= minimumVisibleSwatchCount, fittingCount < min(contents.swatchCount, maximumVisibleSwatchCount) else { return nil }
        return .compactWithScrollingColors(visibleSwatchCount: fittingCount)
    }

    /// The forms worth building for a bar `availableWidth` wide: those of `preferredArrangements` that may fit. A form
    /// holds a button for every tool and color, and a side of a split is too narrow for most of them, so building each
    /// one to find that out was most of the work of choosing a pen there, once for every bar on screen. All of them
    /// while the width is not known yet. The tool's own choices, which only the bar measures, count for nothing here
    /// (`Contents.toolChoicesWidth`), so a form that fits is never left out.
    static func arrangementsThatMayFit(_ availableWidth: Double, holding contents: Contents) -> [Arrangement] {
        guard availableWidth > 0 else { return preferredArrangements }
        return preferredArrangements.filter { arrangement in (width(of: arrangement, holding: contents) ?? .infinity) <= availableWidth + 0.5 }
    }

    /// The form a bar `availableWidth` wide shows: the first of `preferredArrangements` that fits, else the compact form
    /// with scrolling colors, else the condensed one. The bar decides with `ViewThatFits` in the same order, measuring
    /// the views built at these widths (`arrangementsThatMayFit`).
    static func arrangement(forWidth availableWidth: Double, holding contents: Contents) -> Arrangement {
        let fitting = preferredArrangements.first { arrangement in
            (width(of: arrangement, holding: contents) ?? .infinity) <= availableWidth + 0.5
        }
        return fitting ?? scrollingColorsArrangement(forWidth: availableWidth, holding: contents) ?? .condensed
    }
}

// MARK: What a toolbox puts on the bar

extension PencilToolRowLayout {
    /// The row's tool for the toolbox's tool in use; nil for tape, which has no button on the bar.
    @MainActor static func toolInUse(of toolbox: PencilToolbox) -> Tool? {
        switch toolbox.toolInUse {
        case .ink: .preset(index: toolbox.presetInUseIndex)
        case .eraser: .eraser
        case .lasso: .lasso
        case .laser: .laser
        case .text: .text
        case .textHighlighter: .textHighlighter
        case .tape: nil
        }
    }

    /// Whether the colors follow the tool's own controls: not for the laser pointer, which points in its own red, nor for
    /// the text tool, the text highlighter or tape, which have their own (the text highlighter's styles
    /// stand beside it, `PDFTextHighlighterStyleChoices`).
    static func offersColors(toolInUse: PencilToolKind) -> Bool {
        switch toolInUse {
        case .ink, .eraser, .lasso: true
        case .laser, .text, .textHighlighter, .tape: false
        }
    }

    /// Whether the bar shows the highlighter's colors rather than black and the favorite colors.
    @MainActor static func editsHighlighterColors(_ toolbox: PencilToolbox) -> Bool { toolbox.presetInUse.ink == .highlighter }

    /// Whether the plus that saves a color as a swatch shows: wherever the strip of colors does, so the bar keeps its
    /// width as the tool changes. It saves the color in use when the strip does not have it, and otherwise opens the
    /// color picker for a new one (`FavoriteColorEditing.additionStep`).
    @MainActor static func showsAddColor(_ toolbox: PencilToolbox) -> Bool { offersColors(toolInUse: toolbox.toolInUse) }

    /// What the bar holds for `toolbox` with these colors from Settings › Colors: the row's tools, the tool in use, its
    /// sizes, black and the favorite colors (or the highlighter's) and the plus, and Add Image where `offersImages`.
    @MainActor static func contents(of toolbox: PencilToolbox, favorites: [PaletteColor], highlighterColors: [PaletteColor],
                                    offersTextMarking: Bool, offersTextBoxes: Bool, offersImages: Bool) -> Contents {
        let offersColors = offersColors(toolInUse: toolbox.toolInUse)
        let swatchCount = editsHighlighterColors(toolbox) ? highlighterColors.count : 1 + favorites.count
        return Contents(tools: tools(presetCount: toolbox.presets.count, offersTextMarking: offersTextMarking, offersTextBoxes: offersTextBoxes),
                        toolInUse: toolInUse(of: toolbox), sizeCount: toolbox.toolInUse == .ink || toolbox.toolInUse == .eraser ? 3 : 0,
                        offersColors: offersColors, swatchCount: offersColors ? swatchCount : 0,
                        showsAddColor: showsAddColor(toolbox), offersImages: offersImages)
    }
}
