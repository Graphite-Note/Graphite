/**
 * File: BaseMapMarkerCard.swift
 * -----------------------------
 * Layer: UI
 * Description: The card a base's map shows for its selected marker: the note's name and first values, Open Note, and
 *              Icon… or where the map's icons come from. Several notes at one place page through it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 11/12/2026
 */

import SwiftUI
import GraphiteCore

/// The selected marker's card over a base's map. A marker that stands for several notes at one place pages through
/// them, a swipe or an arrow at a time, with "2 of 3" and Close above the pages.
struct BaseMapMarkerCard: View {
    /// What the card offers for the note's icon.
    enum IconChoice {
        /// Nothing: the base cannot write the note, or the map is on paper.
        case none
        /// Icon…, which opens the icon picker.
        case choose(() -> Void)
        /// The map's icons come from a formula or a file property, named here, which the note does not set.
        case derived(fromColumnNamed: String)
    }

    /// The notes at the marker's place, in the base's order.
    let rows: [BaseResultRow]
    /// The note shown, from 0.
    @Binding var pageNumber: Int
    let columns: [BaseColumn]
    let actions: BaseViewActions
    let accent: Color
    /// What the card offers for the icon of the note on a page.
    let iconChoice: (Int) -> IconChoice
    let close: () -> Void

    var body: some View {
        MapPlaceCardPager(count: rows.count, pageNumber: $pageNumber, close: rows.count > 1 ? close : nil) { number in
            page(row: rows[number], iconChoice: iconChoice(number))
        }
        .padding(14)
        .frame(maxWidth: 360, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
    }

    /// One note's name, values and buttons. Close is on the page itself when the place holds only this note.
    private func page(row: BaseResultRow, iconChoice: IconChoice) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Button {
                    actions.openPath(row.path)
                } label: {
                    Text(BaseValue.file(row.path).displayText).font(.headline).foregroundStyle(.tint).lineLimit(2)
                }
                .buttonStyle(.plain)
                Spacer(minLength: 12)
                if rows.count == 1 {
                    Button("Close", systemImage: "xmark.circle.fill", action: close)
                        .help("Close")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.secondary)
                        .buttonStyle(.borderless)
                }
            }
            // The values line up after the longest name, as in a form, rather than each
            // starting where its name ends.
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 6) {
                ForEach(Array(columns.enumerated().filter { _, column in column.property != .file("name") }.prefix(5)), id: \.element.id) { position, column in
                    if !(row.cells[position].value?.isEmptyValue ?? false) {
                        GridRow {
                            Text(column.displayName).font(.caption).foregroundStyle(.secondary)
                            BaseCellView(cell: row.cells[position], lineLimit: 2, actions: actions, holdsTags: column.property.holdsTags).font(.callout)
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                Button("Open Note", systemImage: "arrow.up.forward.square") { actions.openPath(row.path) }
                    .buttonStyle(.borderedProminent)
                    .tint(accent)
                iconControl(iconChoice)
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func iconControl(_ iconChoice: IconChoice) -> some View {
        switch iconChoice {
        case .none:
            EmptyView()
        case .choose(let choose):
            Button("Icon…", systemImage: "face.smiling", action: choose)
                .buttonStyle(.bordered)
                .help("Choose the icon this note shows on the map")
        case .derived(let columnName):
            Text("Icons come from “\(columnName)”")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }
}
