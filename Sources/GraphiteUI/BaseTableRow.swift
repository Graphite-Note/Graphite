/**
 * File: BaseTableRow.swift
 * ------------------------
 * Layer: UI
 * Description: A row of a base's table: its cells, the lines between the columns, its menus and the tint under the pointer.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// A row of a base's table. Each part a cell has is made again for every row a scroll brings, and dragging the scroll bar brings
/// a whole screen of rows at a time, so a cell has only what it can use.
struct BaseTableRow: View {
    let row: BaseResultRow
    let columns: [BaseColumn]
    let columnWidths: [CGFloat]
    /// The whole row's width: the columns', or the view's where they are narrower.
    let width: CGFloat
    let height: CGFloat
    let lineLimit: Int
    let pinsFirstColumn: Bool
    let actions: BaseViewActions
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(columns.enumerated()), id: \.element.id) { position, column in
                let editRequest = actions.editRequest(row.path, column.property, row.cells[position])
                if position == 0 {
                    firstCell(in: column, editRequest: editRequest)
                } else {
                    content(at: position, in: column, editRequest: editRequest)
                        .modifier(inPlaceEditing(in: column, editRequest: editRequest))
                        .modifier(BaseCellMenu(request: editRequest, actions: actions))
                }
            }
        }
        .frame(width: width, alignment: .leading)
        // Behind the cells, so a pinned first column covers the lines that pass under it.
        .background { BaseColumnLines(columnWidths: columnWidths, lineWidth: lineWidth).fill(.separator) }
        .modifier(BaseTableRowHover())
        .contentShape(Rectangle())
        .onTapGesture { actions.openPath(row.path) }
        .answersPress(.tint, in: Rectangle())
        // Of the cells that cannot be edited, and of the room beside the last column, where a click opens the note as well.
        .contextMenu {
            Button("Open", systemImage: "arrow.up.forward.square") { actions.openPath(row.path) }
        }
        .overlay(alignment: .bottom) { Divider().opacity(SettingsDevice.current == .mac ? 0.6 : 1) }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Open") { actions.openPath(row.path) }
    }

    /// The first column's cell: the one that can stay at the leading edge, and where the keyboard opens a row whose name does
    /// not show. Its line stays with it when it is pinned.
    private func firstCell(in column: BaseColumn, editRequest: BaseEditRequest?) -> some View {
        let showsFileNames = columns.contains { column in column.property == .file("name") }
        return content(at: 0, in: column, editRequest: editRequest)
            .opensFromKeyboardBehindValue(of: row.path, isOffered: !showsFileNames) { actions.openPath(row.path) }
            .modifier(inPlaceEditing(in: column, editRequest: editRequest))
            .overlay(alignment: .trailing) { if columns.count > 1 { HStack { Divider() } } }
            .pinnedToLeadingEdge(pinsFirstColumn, rowBackground: nil)
            .modifier(BaseCellMenu(request: editRequest, actions: actions))
    }

    /// A cell's value in its column's width.
    private func content(at position: Int, in column: BaseColumn, editRequest: BaseEditRequest?) -> some View {
        Group {
            if column.property == .file("name") {
                BaseTableFileName(path: row.path, lineLimit: lineLimit)
                    .opensFromKeyboard { actions.openPath(row.path) }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { actions.openPath(row.path) }
            } else {
                BaseCellView(cell: row.cells[position], lineLimit: lineLimit, actions: actions, editRequest: editRequest, holdsTags: column.property.holdsTags)
            }
        }
        .padding(.horizontal, BaseTableView.horizontalCellPadding)
        .frame(width: columnWidths[position], height: height, alignment: .leading)
        .clipped()
    }

    private func inPlaceEditing(in column: BaseColumn, editRequest: BaseEditRequest?) -> BaseInPlaceEditingModifier {
        BaseInPlaceEditingModifier(request: column.property == .file("name") ? nil : editRequest, actions: actions)
    }

    /// As wide as a `Divider`: a point on the Mac, a hairline on the iPhone and the iPad.
    private var lineWidth: CGFloat { SettingsDevice.current == .mac ? 1 : 1 / max(1, displayScale) }
}

/// A row's file: its kind's symbol and its name in the text colour, as Obsidian's table and the file list show a file,
/// rather than a column of link-blue names (seen on the Mac 2026-12-14). The symbol says the kind, so no name shows an
/// extension.
private struct BaseTableFileName: View {
    let path: VaultPath
    let lineLimit: Int

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: DocumentKind(path: path).listSymbol(fileExtension: path.fileExtension))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 16)
                .accessibilityHidden(true)
            Text(path.stem).lineLimit(lineLimit)
        }
    }
}

/// Open and Edit on a cell that can be edited, anywhere in it: also beside its value and where it has none yet, which is where
/// Edit is wanted most. Another cell has no menu of its own, as its row's says the same.
private struct BaseCellMenu: ViewModifier {
    let request: BaseEditRequest?
    let actions: BaseViewActions

    func body(content: Content) -> some View {
        if let request {
            content
                .contentShape(.interaction, Rectangle())
                .contextMenu {
                    Button("Open", systemImage: "arrow.up.forward.square") { actions.openPath(request.path) }
                    Button("Edit “\(request.displayName)”…", systemImage: "pencil") { actions.beginEditing(request) }
                }
        } else {
            content.contentShape(.interaction, Rectangle())
        }
    }
}

/// The lines at the trailing edges of a row's columns, but the first column's, which its cell draws, and the last's, which has
/// none: one drawing for the row rather than a view in every cell.
struct BaseColumnLines: Shape {
    let columnWidths: [CGFloat]
    let lineWidth: CGFloat

    /// Where each line begins, from the row's leading edge.
    var lineStarts: [CGFloat] {
        var trailingEdge = columnWidths.first ?? 0
        return columnWidths.dropFirst().dropLast().map { width in
            trailingEdge += width
            return trailingEdge - lineWidth
        }
    }

    func path(in rectangle: CGRect) -> Path {
        Path { path in
            for lineStart in lineStarts {
                path.addRect(CGRect(x: rectangle.minX + lineStart, y: rectangle.minY, width: lineWidth, height: rectangle.height))
            }
        }
    }
}

/// The row under the pointer tints, as Obsidian's and every Mac list's does; nothing changes under a finger.
private struct BaseTableRowHover: ViewModifier {
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .background(isHovered ? AnyShapeStyle(Color.primary.opacity(0.05)) : AnyShapeStyle(Color.clear))
            .onHover { isHovered in self.isHovered = isHovered }
    }
}
