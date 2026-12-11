/**
 * File: NotebookCoverSettings.swift
 * ---------------------------------
 * Layer: UI
 * Description: The New Notebook sheet's Cover row: a switch for a cover, the colors to choose from, and the name of a
 *              cover chosen from the Templates folder.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 11/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

/// The New Notebook sheet's Cover row: a switch for a first page, the colors (a page of one color with the notebook's
/// name), and while a cover of the Templates folder is chosen, its name. The folder's covers are chosen in the sheet's
/// Covers section.
struct NotebookCoverSettings: View {
    @Binding var cover: NotebookCover?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Cover", isOn: Binding(get: { cover != nil }, set: { isOn in cover = isOn ? (cover ?? .color(.blue)) : nil }))
            if let cover {
                HStack(spacing: 12) {
                    ForEach(NotebookCoverColor.allCases) { color in swatch(color, isChosen: cover == .color(color)) }
                }
                .accessibilityElement(children: .contain)
                if case .template(let path) = cover {
                    Label(path.stem, systemImage: "book.closed").font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 10)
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
