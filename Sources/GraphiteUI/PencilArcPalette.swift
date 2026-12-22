/**
 * File: PencilArcPalette.swift
 * ----------------------------
 * Layer: UI
 * Description: The palette Apple Pencil's squeeze opens with the fixed bar: the bar's tools on an arc around the
 *              Pencil's tip, the sizes, colors, Undo and Redo on an arc outside it, shown over the window without
 *              taking the touches around it.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 21/12/2026
 */

#if canImport(UIKit)
import SwiftUI
import UIKit
import GraphiteCore

/// One item of the squeeze palette.
enum PencilArcPaletteItem: Hashable {
    case preset(index: Int)
    case tool(PencilToolKind)
    case size(choiceIndex: Int)
    case color(name: String, hex: String)
    case undo
    case redo

    /// The palette's arcs, innermost first: the bar's inks, eraser, lasso and laser; then,
    /// while an ink is in use, its three sizes and its colors (the highlighter's own while a
    /// highlighter is in use), and Undo and Redo where the document has a history.
    @MainActor
    static func rings(of toolbox: PencilToolbox, favoriteColors: [PaletteColor], highlighterColors: [PaletteColor], offersUndo: Bool) -> [[PencilArcPaletteItem]] {
        let tools = toolbox.presets.indices.map { presetIndex in PencilArcPaletteItem.preset(index: presetIndex) }
            + [.tool(.eraser), .tool(.lasso), .tool(.laser)]
        var outer: [PencilArcPaletteItem] = []
        if toolbox.toolInUse == .ink {
            outer += toolbox.presetInUse.widthChoices.indices.map { choiceIndex in .size(choiceIndex: choiceIndex) }
            if toolbox.presetInUse.ink == .highlighter {
                outer += highlighterColors.prefix(7).map { color in .color(name: color.name, hex: color.hex) }
            } else {
                outer.append(.color(name: "black", hex: PencilInk.pen.defaultColorHex))
                outer += favoriteColors.prefix(6).map { color in .color(name: color.name, hex: color.hex) }
            }
        }
        if offersUndo { outer += [.undo, .redo] }
        return [tools, outer].filter { ring in !ring.isEmpty }
    }
}

/// The squeeze palette over a window. It takes touches only on its items: a stroke or a tap
/// anywhere else reaches the page as if the palette were not there, and closes it. A
/// presented popover took that first touch only to close, so the Pencil's next stroke drew
/// nothing (HUNT-405).
@MainActor
final class PencilArcPaletteOverlay: UIView {
    let layout: PencilArcPaletteLayout
    private var hostingController: UIHostingController<PencilArcPalette>?
    private let outsideTouches = PencilArcPaletteOutsideTouchRecognizer()
    private var isClosing = false

    /// The palette shown over `window`, if any.
    static func shown(in window: UIWindow) -> PencilArcPaletteOverlay? {
        window.subviews.lazy.compactMap { subview in subview as? PencilArcPaletteOverlay }.first { overlay in !overlay.isClosing }
    }

    /// Shows the palette around `tip`, in `window`'s coordinates.
    @discardableResult
    static func show(in window: UIWindow, toolbox: PencilToolbox, undoAvailability: UndoAvailability?, tip: CGPoint,
                     barrelDirection: CGVector?, preferredOpeningAngle: CGFloat?) -> PencilArcPaletteOverlay {
        let rings = PencilArcPaletteItem.rings(of: toolbox, favoriteColors: GraphitePreferences.storedColorPalette(),
                                               highlighterColors: GraphitePreferences.storedHighlighterPalette(), offersUndo: undoAvailability != nil)
        let layout = PencilArcPaletteLayout.layout(ringItemCounts: rings.map(\.count), tip: tip, barrelDirection: barrelDirection,
                                                   preferredOpeningAngle: preferredOpeningAngle, bounds: window.bounds)
        let overlay = PencilArcPaletteOverlay(frame: window.bounds, layout: layout)
        overlay.showItems(rings, toolbox: toolbox, undoAvailability: undoAvailability)
        window.addSubview(overlay)
        overlay.outsideTouches.overlay = overlay
        window.addGestureRecognizer(overlay.outsideTouches)
        overlay.alpha = 0
        // The items spread from the Pencil's tip to their places on the arcs, or only fade in under Reduce Motion.
        if !GraphiteMotion.isReduced { overlay.transform = Self.gathered(towards: tip, in: window.bounds) }
        UIView.animate(GraphiteMotion.spring(for: .control)) {
            overlay.alpha = 1
            overlay.transform = .identity
        }
        UIAccessibility.post(notification: .screenChanged, argument: overlay.hostingController?.view)
        return overlay
    }

    /// The overlay drawn smaller around `tip`, which stays where it is.
    static func gathered(towards tip: CGPoint, in bounds: CGRect) -> CGAffineTransform {
        let scale = 0.8
        let fromCenter = CGPoint(x: tip.x - bounds.midX, y: tip.y - bounds.midY)
        return CGAffineTransform(translationX: fromCenter.x * (1 - scale), y: fromCenter.y * (1 - scale)).scaledBy(x: scale, y: scale)
    }

    private init(frame: CGRect, layout: PencilArcPaletteLayout) {
        self.layout = layout
        super.init(frame: frame)
        backgroundColor = .clear
        accessibilityViewIsModal = false
    }

    required init?(coder: NSCoder) { fatalError("PencilArcPaletteOverlay is created in code.") }

    private func showItems(_ rings: [[PencilArcPaletteItem]], toolbox: PencilToolbox, undoAvailability: UndoAvailability?) {
        let palette = PencilArcPalette(toolbox: toolbox, undoAvailability: undoAvailability, rings: rings, layout: layout) { [weak self] in
            self?.close()
        }
        let hostingController = UIHostingController(rootView: palette)
        // The items are placed in the window's coordinates, which the safe area would shift.
        hostingController.safeAreaRegions = []
        hostingController.view.backgroundColor = .clear
        hostingController.view.frame = bounds
        hostingController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(hostingController.view)
        self.hostingController = hostingController
    }

    /// Only the items take touches.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isClosing, layout.isOnItem(point) else { return nil }
        return super.hitTest(point, with: event)
    }

    /// A window made another size, as by a rotation, no longer has the tip where it was.
    override func layoutSubviews() {
        super.layoutSubviews()
        if let window, window.bounds.size != bounds.size { close() }
    }

    /// A touch landed off the items: the palette closes and the touch goes on to the page.
    func touchBeganOutside() {
        // Closed after the touch is delivered, never while UIKit is handing it to recognizers.
        DispatchQueue.main.async { [weak self] in self?.close() }
    }

    func close() {
        guard !isClosing else { return }
        isClosing = true
        outsideTouches.view?.removeGestureRecognizer(outsideTouches)
        UIView.animate(GraphiteMotion.spring(for: .control), changes: { self.alpha = 0 }, completion: { self.removeFromSuperview() })
    }

    override func accessibilityPerformEscape() -> Bool {
        close()
        return true
    }
}

/// Hears every touch on the window while the palette is shown, to close it on one that lands
/// off its items. It never recognizes, cancels, delays or prevents a touch, so the page draws
/// and scrolls as if it were not there.
final class PencilArcPaletteOutsideTouchRecognizer: UIGestureRecognizer {
    weak var overlay: PencilArcPaletteOverlay?

    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        requiresExclusiveTouchType = false
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let overlay, touches.contains(where: { touch in !overlay.layout.isOnItem(touch.location(in: overlay)) }) {
            overlay.touchBeganOutside()
        }
        state = .failed
    }
}

/// The squeeze palette's items at their places on the arcs. Choosing a tool, a size or a color
/// closes it; Undo and Redo leave it open.
struct PencilArcPalette: View {
    let toolbox: PencilToolbox
    let undoAvailability: UndoAvailability?
    let rings: [[PencilArcPaletteItem]]
    let layout: PencilArcPaletteLayout
    let close: () -> Void

    var body: some View {
        let buttons = PencilToolButtons(toolbox: toolbox, rowHeight: PencilArcPaletteLayout.itemSide)
        ZStack(alignment: .topLeading) {
            ForEach(Array(rings.enumerated()), id: \.offset) { ringIndex, ring in
                ForEach(Array(ring.enumerated()), id: \.offset) { itemIndex, item in
                    if layout.itemCenters.indices.contains(ringIndex), layout.itemCenters[ringIndex].indices.contains(itemIndex) {
                        // A plain fill rather than a material: over a material, the secondary style of the laser's
                        // outline is drawn with vibrancy and vanished. The tool in use's fill is cut to the circle.
                        itemView(item, buttons: buttons)
                            .frame(width: PencilArcPaletteLayout.itemSide, height: PencilArcPaletteLayout.itemSide)
                            .background(Color(uiColor: .systemBackground))
                            .clipShape(Circle())
                            .overlay { Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5) }
                            .contentShape(Circle())
                            .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
                            .position(layout.itemCenters[ringIndex][itemIndex])
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .tint(.primary)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Pencil Palette")
        .onChange(of: toolbox.selection) { _, _ in close() }
    }

    @ViewBuilder
    private func itemView(_ item: PencilArcPaletteItem, buttons: PencilToolButtons) -> some View {
        switch item {
        case .preset(let presetIndex):
            if toolbox.presets.indices.contains(presetIndex) {
                buttons.presetButton(toolbox.presets[presetIndex], at: presetIndex, tapOnPresetInUse: close)
            }
        case .tool(let kind):
            buttons.toolButton(kind)
        case .size(let choiceIndex):
            if toolbox.presetInUse.widthChoices.indices.contains(choiceIndex) {
                let width = toolbox.presetInUse.widthChoices[choiceIndex]
                buttons.sizeButton(choiceIndex: choiceIndex, width: width, isChosen: toolbox.presetInUse.width == width) {
                    toolbox.useWidthChoice(at: choiceIndex)
                }
            }
        case .color(let name, let hex):
            buttons.colorButton(name: name, hex: hex)
        case .undo, .redo:
            // The toolbar's own button: a long press offers Move Through Changes….
            if let undoAvailability {
                UndoRedoButton(direction: item == .undo ? .undo : .redo, availability: undoAvailability)
                    .labelStyle(.iconOnly)
                    .font(.system(size: 17))
            }
        }
    }
}
#endif
