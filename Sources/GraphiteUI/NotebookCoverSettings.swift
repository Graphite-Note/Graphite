/**
 * File: NotebookCoverSettings.swift
 * ---------------------------------
 * Layer: UI
 * Description: The New Notebook sheet's Cover row: a switch for a first page of one color with the notebook's name, the
 *              colors offered, a color picked before, and any color through the rainbow swatch.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 11/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

/// The New Notebook sheet's Cover row: a switch for a first page of one color with the notebook's
/// name, and the colors to choose from while it is on: the offered colors, the color picked when it is none of them,
/// and the rainbow swatch for any color (asked 2026-12-11).
struct NotebookCoverSettings: View {
    @Binding var cover: NotebookCoverColor?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Cover", isOn: Binding(get: { cover != nil }, set: { isOn in cover = isOn ? (cover ?? .blue) : nil }))
            if let cover {
                HStack(spacing: 12) {
                    // Ten swatches with a picked color are wider than a phone's row: the colors scroll, the rainbow stays.
                    ScrollView(.horizontal) {
                        HStack(spacing: 12) {
                            ForEach(Self.shownColors(chosen: cover)) { color in swatch(color, isChosen: color == cover) }
                        }
                    }
                    .scrollIndicators(.hidden)
                    OtherColorSwatch(title: "Other Color…", startingHex: cover.colorHex, diameter: 26) { hex in
                        if let picked = NotebookCoverColor(hex: hex) { self.cover = picked }
                    }
                    .frame(minWidth: 32, minHeight: 32)
                }
                .accessibilityElement(children: .contain)
            }
        }
        .padding(.vertical, 10)
    }

    /// The offered colors, then the chosen color when it is none of them.
    static func shownColors(chosen: NotebookCoverColor) -> [NotebookCoverColor] {
        NotebookCoverColor.presets.contains(chosen) ? NotebookCoverColor.presets : NotebookCoverColor.presets + [chosen]
    }

    private func swatch(_ color: NotebookCoverColor, isChosen: Bool) -> some View {
        Button {
            cover = color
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
