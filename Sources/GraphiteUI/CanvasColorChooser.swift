/**
 * File: CanvasColorChooser.swift
 * ------------------------------
 * Layer: UI
 * Description: The canvas's Color popover: the six colors of JSON Canvas, the favorite colors of Settings › Colors and
 *              a card's own color, any color through the rainbow swatch (kept with the favorite colors), and No Color.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// The colors a canvas offers besides the format's six: the favorite colors of Settings › Colors, which the Pencil bar and
/// the notes' Color menus show too, then the selection's own color when it is none of them, so a color chosen once can be
/// chosen again with a tap. A favorite that is one of the six as a light board draws it is left out: six of the eight
/// favorite colors Graphite starts with are, and the popover showed them twice (seen on an iPad simulator, 2026-12-11).
enum CanvasKeptColors {
    /// A kept color and what it is called: a favorite color's name, else the canvas color's own.
    struct KeptColor: Hashable {
        let color: CanvasColor
        let name: String
    }

    static func offered(favorites: [PaletteColor], current: CanvasColor?) -> [KeptColor] {
        let presetHexes = Set(CanvasColor.presets.compactMap { preset in CanvasPalette.color(preset, colorScheme: .light).sRGBHex })
        var kept: [KeptColor] = []
        for favorite in favorites {
            guard let color = CanvasColor(text: favorite.hex), !presetHexes.contains(color.text.lowercased()),
                  !kept.contains(where: { keptColor in keptColor.color == color }) else { continue }
            kept.append(KeptColor(color: color, name: favorite.displayName))
        }
        if case .custom? = current, let current, !kept.contains(where: { keptColor in keptColor.color == current }) {
            kept.append(KeptColor(color: current, name: current.name))
        }
        return kept
    }
}

/// The six colors of the format by name, the kept colors, any color, and no color. The current choice carries a check
/// mark, so it is not told by its ring alone. A color chosen with the rainbow swatch colors the selection and joins the
/// favorite colors (asked 2026-12-11: any color, kept as swatches, without the Apply step the custom color took before).
struct CanvasColorChooser: View {
    let currentColor: CanvasColor?
    let choose: (CanvasColor?) -> Void
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(GraphitePreferences.colorPaletteKey) private var storedColorPalette: Data?

    private static let swatchDiameter: CGFloat = 36

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ForEach(CanvasColor.presets, id: \.self) { preset in swatch(preset, name: preset.name) }
            }
            keptColorsRow
            Button { choose(nil) } label: {
                Label("No Color", systemImage: currentColor == nil ? "checkmark.circle" : "circle.slash")
            }
            .accessibilityAddTraits(currentColor == nil ? .isSelected : [])
        }
        .padding(16)
        .frame(minWidth: 300)
        .presentationCompactAdaptation(.popover)
    }

    /// The kept colors, in a strip that scrolls sideways when they are more than fit, then the rainbow swatch, always in
    /// view at the row's end, under the presets' last.
    private var keptColorsRow: some View {
        let favorites = GraphitePreferences.colorPalette(decoding: storedColorPalette)
        return HStack(spacing: 10) {
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(CanvasKeptColors.offered(favorites: favorites, current: currentColor), id: \.self) { kept in swatch(kept.color, name: kept.name) }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
            .frame(width: 5 * Self.swatchDiameter + 4 * 10, alignment: .leading)
            OtherColorSwatch(title: "Other Color…", startingHex: currentColorHex,
                             diameter: Self.swatchDiameter) { [storedPalette = $storedColorPalette] hex in
                guard let color = CanvasColor(text: hex) else { return }
                Self.keep(hex: hex, in: storedPalette)
                choose(color)
            }
        }
    }

    /// Keeps a color chosen among the favorite colors as they are by then: the Mac's color panel stays open and hands
    /// back one color after another.
    static func keep(hex: String, in storedPalette: Binding<Data?>) {
        let kept = FavoriteColorEditing.adding(hex: hex, to: GraphitePreferences.colorPalette(decoding: storedPalette.wrappedValue))
        storedPalette.wrappedValue = (try? JSONEncoder().encode(kept)) ?? storedPalette.wrappedValue // A list of names and hexes always encodes.
    }

    private var currentColorHex: String? {
        guard case .custom? = currentColor else { return nil }
        return currentColor?.text
    }

    private func swatch(_ color: CanvasColor, name: String) -> some View {
        let isCurrent = currentColor == color
        return Button { choose(color) } label: {
            Circle().fill(CanvasPalette.color(color, colorScheme: colorScheme))
                .frame(width: Self.swatchDiameter, height: Self.swatchDiameter)
                // The check grows onto the color chosen and the ring thickens around it.
                .overlay {
                    Image(systemName: "checkmark").font(.body.weight(.bold)).foregroundStyle(.white)
                        .scaleEffect(isCurrent ? 1 : 0.5)
                        .opacity(isCurrent ? 1 : 0)
                }
                .overlay { Circle().strokeBorder(.primary.opacity(isCurrent ? 0.9 : 0.15), lineWidth: isCurrent ? 3 : 1) }
                .animation(GraphiteMotion.animation(for: .control), value: isCurrent)
        }
        .buttonStyle(.plain)
        .pointerHoverHighlight(in: Circle())
        .accessibilityLabel(name)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}
