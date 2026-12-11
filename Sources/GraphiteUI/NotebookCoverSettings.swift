/**
 * File: NotebookCoverSettings.swift
 * ---------------------------------
 * Layer: UI
 * Description: The New Notebook sheet's Cover row: a switch for a first page of one color with the notebook's name, the
 *              colors offered, a color picked before, any color through the rainbow swatch, and the name of a cover
 *              chosen from the Templates folder.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 11/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

/// The New Notebook sheet's Cover row: a switch for a first page of one color with the notebook's name, and the colors to
/// choose from while it is on: the offered colors, the color picked when it is none of them, and the rainbow swatch for any
/// color (asked 2026-12-11). While a cover of the Templates folder is chosen, its name; the folder's covers are chosen in
/// the sheet's Covers section.
struct NotebookCoverSettings: View {
    @Binding var cover: NotebookCover?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Cover", isOn: Binding(get: { cover != nil }, set: { isOn in cover = isOn ? (cover ?? .color(.blue)) : nil }))
            if let cover {
                HStack(spacing: 12) {
                    // Ten swatches with a picked color are wider than a phone's row: the colors scroll, the rainbow stays.
                    ScrollView(.horizontal) {
                        HStack(spacing: 12) {
                            ForEach(Self.shownColors(chosen: chosenColor)) { color in swatch(color, isChosen: cover == .color(color)) }
                        }
                    }
                    .scrollIndicators(.hidden)
                    OtherColorSwatch(title: "Other Color…", startingHex: (chosenColor ?? .blue).colorHex, diameter: 26) { hex in
                        if let picked = NotebookCoverColor(hex: hex) { self.cover = .color(picked) }
                    }
                    .frame(minWidth: 32, minHeight: 32)
                }
                .accessibilityElement(children: .contain)
                if case .template(let path) = cover {
                    Label(path.stem, systemImage: "book.closed").font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 10)
    }

    /// The color of the cover chosen; none while a cover of the Templates folder is chosen.
    private var chosenColor: NotebookCoverColor? {
        if case .color(let color)? = cover { return color }
        return nil
    }

    /// The offered colors, then the chosen color when it is none of them.
    static func shownColors(chosen: NotebookCoverColor?) -> [NotebookCoverColor] {
        guard let chosen, !NotebookCoverColor.presets.contains(chosen) else { return NotebookCoverColor.presets }
        return NotebookCoverColor.presets + [chosen]
    }

    private func swatch(_ color: NotebookCoverColor, isChosen: Bool) -> some View {
        Button {
            cover = .color(color)
        } label: {
            Circle()
                .fill(Color(graphiteHex: color.colorHex) ?? .blue)
                .frame(width: 26, height: 26)
                .padding(3)
                .overlay { if isChosen { Circle().strokeBorder(Color.accentColor, lineWidth: 2) } }
                .frame(minWidth: 32, minHeight: 32)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(color.title)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
