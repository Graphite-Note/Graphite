/**
 * File: LivePreviewTableGrips.swift
 * ---------------------------------
 * Layer: UI
 * Description: A Live Preview table's grips for its rows and columns, the outline of its selected cells, and selecting cells by dragging.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 30/12/2026
 */

import GraphiteCore
import SwiftUI

/// A grip being dragged: the row or column it moves, and where it would land.
private struct TableGripDrag: Equatable {
    enum Kind { case row, column }
    let kind: Kind
    let index: Int
    var target: Int
}

/// The grips of a table, as Obsidian's: one above a column and one left of a row, for the
/// pointer's cell and the edited cell (the edited cell's alone on the iPad and the iPhone,
/// where nothing hovers), and for each selected whole row or column. A click selects the row
/// or column; a drag moves it, its picture following as the others make room
/// (`TableLineDragPicture`); a secondary click or a long
/// press opens its menu (`LivePreviewTableEditor.gripMenuItems`). Drawn only while the "+"
/// strips show, in the table's editing layer, so they cost a table nothing otherwise.
struct LivePreviewTableGrips: View {
    let layout: TableCellGrid
    let editor: LivePreviewTableEditor
    let hoveredCell: TableCellPosition?
    @Environment(\.accent) private var accent
    @Environment(\.noteTheme) private var theme
    @State private var drag: TableGripDrag?
    @State private var linePicture = TableLineDragPicture()
    /// Where the finger or the pointer was as the drag of a grip began.
    @State private var dragStart = CGPoint.zero

    private var geometry: TableGripsGeometry {
        TableGripsGeometry(layout: layout, placement: editor.tablePlacement)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            TableLineDragAnchor(picture: linePicture)
                .frame(width: max(layout.bounds.maxX, 0), height: max(layout.bounds.maxY, 0))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            ForEach(columns, id: \.self) { column in
                grip(.column, index: column, frame: geometry.columnGrip(for: layout.columnBounds(column)))
            }
            ForEach(rows, id: \.self) { row in
                grip(.row, index: row, frame: geometry.rowGrip(for: layout.rowBounds(row)))
            }
            // Without the line's picture, a line still shows where it lands.
            if let drag, drag.target != drag.index, !linePicture.isShown { dropLine(for: drag) }
        }
    }

    private var columns: [Int] {
        var columns = Set([hoveredCell?.column, editor.editingCell?.column, drag?.kind == .column ? drag?.index : nil].compactMap { $0 })
        if let range = editor.selectedRange, range.rows.count == layout.numberOfRows { columns.formUnion(range.columns) }
        return columns.filter { $0 < layout.numberOfColumns }.sorted()
    }

    private var rows: [Int] {
        var rows = Set([hoveredCell?.row, editor.editingCell?.row, drag?.kind == .row ? drag?.index : nil].compactMap { $0 })
        if let range = editor.selectedRange, range.columns.count == layout.numberOfColumns { rows.formUnion(range.rows) }
        return rows.filter { $0 < layout.numberOfRows }.sorted()
    }

    private func grip(_ kind: TableGripDrag.Kind, index: Int, frame: CGRect) -> some View {
        let title = kind == .column ? "Column \(index + 1)" : "Row \(index + 1)"
        let select = { if kind == .column { editor.selectColumn(index) } else { editor.selectRow(index) } }
        let isDragged = drag?.index == index && drag?.kind == kind
        // While a row or column is in the air, the grips of the places it left are not drawn; they still take the touch.
        let isHiddenUnderPicture = drag != nil && linePicture.isShown
        return TableGripShape(kind: kind)
            .fill(isDragged ? accent : Color.clear)
            .overlay(TableGripDots(kind: kind).fill(isDragged ? AnyShapeStyle(Color.white) : AnyShapeStyle(.tertiary))
                .frame(width: TableGripDots.iconSize, height: TableGripDots.iconSize))
            .opacity(isHiddenUnderPicture ? 0 : 1)
            .frame(width: frame.width, height: frame.height)
            // The rounded corners of a row's grip are away from the table.
            .scaleEffect(x: kind == .row && layout.runsRightToLeft ? -1 : 1)
            .contentShape(Rectangle())
            #if canImport(UIKit)
            // A view of UIKit's own, which the note's text view knows not to scroll for: a row's
            // grip is dragged up and down, the way the note scrolls.
            .overlay {
                TableGripTouchArea(tapped: select, changed: { location in
                    dragChanged(kind, index: index, to: CGPoint(x: frame.minX + location.x, y: frame.minY + location.y))
                }, ended: dragEnded, cancelled: { dragCancelled(kind, index: index) })
            }
            #else
            .onTapGesture(perform: select)
            .dragThatAlwaysEnds(minimumDistance: 3, coordinateSpace: .named(TableCellSelectionGesture.coordinateSpaceName), changed: { value in
                dragChanged(kind, index: index, to: value.location)
            }, ended: { value in
                if value == nil { dragCancelled(kind, index: index) } else { dragEnded() }
            })
            .dragCursor(isDragged ? .closedHand : .openHand)
            #endif
            .modifier(TableControlOutsideTextSelection())
            .help(kind == .column ? "Click to select the column, drag to move it" : "Click to select the row, drag to move it")
            .accessibilityElement()
            .accessibilityLabel(title)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, select)
            .offset(x: frame.minX, y: frame.minY)
    }

    /// The grip's row or column is lifted and selected as the drag starts; it follows `location`, in the table layer's
    /// coordinates, and lands beside the cell under it.
    private func dragChanged(_ kind: TableGripDrag.Kind, index: Int, to location: CGPoint) {
        if drag?.kind != kind || drag?.index != index { liftLine(kind, index: index, at: location) }
        linePicture.follow(CGSize(width: location.x - dragStart.x, height: location.y - dragStart.y))
        guard let cell = LivePreviewTableEditor.cell(at: location, in: layout) else { return }
        if drag == nil { if kind == .column { editor.selectColumn(index) } else { editor.selectRow(index) } }
        let target = kind == .column ? cell.column : cell.row
        linePicture.makeRoom(at: target)
        // The whole drag is compared: after one whose end was never told, the next grip's drag to the same place moved that
        // one's row or column again (HUNT-938).
        let currentDrag = TableGripDrag(kind: kind, index: index, target: target)
        if drag != currentDrag { drag = currentDrag }
    }

    /// Pictures the table before the drag selects the line, which opens a cell's editor in it.
    private func liftLine(_ kind: TableGripDrag.Kind, index: Int, at location: CGPoint) {
        dragStart = location
        let bounds = layout.bounds
        let lines = kind == .column
            ? layout.columnIndices.map { column in
                CGRect(x: layout.columnBounds(column).minX, y: bounds.minY, width: layout.columnBounds(column).width, height: bounds.height)
            }
            : layout.rowIndices.map { row in
                CGRect(x: bounds.minX, y: layout.rowBounds(row).minY, width: bounds.width, height: layout.rowBounds(row).height)
            }
        linePicture.lift(index, of: lines, areRows: kind == .row, tableBounds: bounds, pageColor: theme?.background)
    }

    /// A drag the system took away, or whose release was lost, moves nothing; another grip's drag goes on.
    private func dragCancelled(_ kind: TableGripDrag.Kind, index: Int) {
        if drag?.kind == kind, drag?.index == index {
            drag = nil
            linePicture.putBack()
        }
    }

    private func dragEnded() {
        guard let finished = drag else { return linePicture.putBack() }
        drag = nil
        // The picture lands over the table while the note writes the move under it.
        linePicture.drop()
        switch finished.kind {
        case .column: editor.moveColumn(finished.index, to: finished.target)
        case .row: editor.moveRow(finished.index, to: finished.target)
        }
    }

    /// Obsidian's drop indicator: twice its `--table-drop-indicator-half-width` of 2 px.
    private static let dropLineWidth: CGFloat = 4

    /// Where the dragged row or column lands: beside its target, on the side it comes from.
    @ViewBuilder private func dropLine(for drag: TableGripDrag) -> some View {
        let bounds = layout.bounds
        switch drag.kind {
        case .column:
            let target = layout.columnBounds(drag.target)
            let landsAtItsLeft = (drag.target < drag.index) != layout.runsRightToLeft
            RoundedRectangle(cornerRadius: 2).fill(accent).frame(width: Self.dropLineWidth, height: bounds.height)
                .offset(x: (landsAtItsLeft ? target.minX : target.maxX) - Self.dropLineWidth / 2, y: bounds.minY).allowsHitTesting(false)
        case .row:
            let target = layout.rowBounds(drag.target)
            RoundedRectangle(cornerRadius: 2).fill(accent).frame(width: bounds.width, height: Self.dropLineWidth)
                .offset(x: bounds.minX, y: (drag.target < drag.index ? target.minY : target.maxY) - Self.dropLineWidth / 2).allowsHitTesting(false)
        }
    }
}

/// The room Live Preview keeps around a table for its grips and "+" strips, as Obsidian's
/// table widget has its handles' size as padding on every side and reaches that far into the
/// note's side margins (`.cm-table-widget`: `padding: var(--table-drag-handle-size)`,
/// `margin: 0 calc(-1 * var(--size-4-4))`), so a grip or a strip never covers a cell or a line.
enum RenderedBlockTableRoom {
    /// Past the column on either side, where the note has no text: a block holding a table.
    static func beside(_ block: LivePreviewBlock) -> CGFloat {
        block.holdsEditableTable ? TableGripsGeometry.thickness : 0
    }

    /// Above and below a table's own block; nil for others, a callout's tables having the
    /// callout's padding around them.
    static func aboveAndBelow(_ block: LivePreviewBlock) -> CGFloat? {
        block.kind == .table && block.holdsEditableTable ? TableGripsGeometry.thickness : nil
    }

    /// Above and below every other block's view, where a finger lifting a picture of a row finds its tiles.
    static let aroundOtherBlocks: CGFloat = 4
}

/// The outline of the selected cells, as Obsidian's: a 2 pt accent border with corners rounded
/// 4 pt over a 10 % accent fill (`--table-selection-border-width`, `-border-radius`, `--table-selection`).
struct TableCellSelectionOutline: View {
    let frame: CGRect
    @Environment(\.accent) private var accent

    var body: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(accent.opacity(0.1))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(accent, lineWidth: 2))
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX, y: frame.minY)
            .allowsHitTesting(false)
    }
}

/// A grip's ground, as Obsidian's: its outer corners rounded 4 pt (the top ones above a column,
/// the leading ones beside a row), its corners against the table square.
private struct TableGripShape: Shape {
    let kind: TableGripDrag.Kind

    func path(in rect: CGRect) -> Path {
        let radii = kind == .column
            ? RectangleCornerRadii(topLeading: 4, bottomLeading: 0, bottomTrailing: 0, topTrailing: 4)
            : RectangleCornerRadii(topLeading: 4, bottomLeading: 4, bottomTrailing: 0, topTrailing: 0)
        return UnevenRoundedRectangle(cornerRadii: radii).path(in: rect)
    }
}

/// Obsidian's grip icons, Lucide's `grip-horizontal` above a column and `grip-vertical` beside
/// a row: six dots on a 24-unit grid (at 5, 12 and 19 along, 9 and 15 across, 2 units wide
/// with their stroke), drawn 16 pt as its `--icon-s`.
private struct TableGripDots: Shape {
    static let iconSize: CGFloat = 16
    let kind: TableGripDrag.Kind

    func path(in rect: CGRect) -> Path {
        let unit = min(rect.width, rect.height) / 24
        var path = Path()
        for along in [5.0, 12.0, 19.0] {
            for across in [9.0, 15.0] {
                let center = kind == .column ? CGPoint(x: along, y: across) : CGPoint(x: across, y: along)
                path.addEllipse(in: CGRect(x: rect.minX + (center.x - 2) * unit, y: rect.minY + (center.y - 2) * unit,
                                           width: 4 * unit, height: 4 * unit))
            }
        }
        return path
    }
}

/// Selecting cells by dragging across them: at once with the Mac's pointer, after a press held
/// a fifth of a second with a finger while a cell of the table is edited, as on Obsidian's
/// mobile apps, so a quick swipe still scrolls the note.
struct TableCellSelectionGesture: ViewModifier {
    /// The table layer's coordinate space, in which the layout's cells are.
    static let coordinateSpaceName = "LivePreviewTableEditingLayer"
    let layout: TableCellGrid
    let editor: LivePreviewTableEditor

    func body(content: Content) -> some View {
        #if canImport(UIKit)
        content.gesture(LongPressGesture(minimumDuration: 0.2)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.coordinateSpaceName)))
            .onChanged { value in
                guard case .second(true, let drag?) = value else { return }
                select(from: drag.startLocation, to: drag.location)
            }, including: editor.editingCell != nil ? .all : .subviews)
        #else
        content.gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.coordinateSpaceName))
            .onChanged { value in select(from: value.startLocation, to: value.location) })
        #endif
    }

    private func select(from start: CGPoint, to end: CGPoint) {
        guard let anchor = LivePreviewTableEditor.cell(at: start, in: layout), let head = LivePreviewTableEditor.cell(at: end, in: layout) else { return }
        if anchor == head, !editor.hasCellSelection { return }
        editor.selectCells(from: anchor, to: head)
    }
}

#if canImport(UIKit)
/// Takes a finger's tap and drag on a table's grip with recognizers of its own. The note's text
/// view scrolls for a drag over any other part of a rendered block; it leaves this view's touches
/// alone (`TableGripTouchView`), so dragging a row's grip moves the row instead of the note.
private struct TableGripTouchArea: UIViewRepresentable {
    let tapped: () -> Void
    let changed: (CGPoint) -> Void
    let ended: () -> Void
    let cancelled: () -> Void

    func makeUIView(context: Context) -> TableGripTouchView {
        let view = TableGripTouchView()
        view.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:))))
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ view: TableGripTouchView, context: Context) {
        context.coordinator.tapped = tapped
        context.coordinator.changed = changed
        context.coordinator.ended = ended
        context.coordinator.cancelled = cancelled
    }

    func makeCoordinator() -> Coordinator { Coordinator(tapped: tapped, changed: changed, ended: ended, cancelled: cancelled) }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var tapped: () -> Void
        var changed: (CGPoint) -> Void
        var ended: () -> Void
        var cancelled: () -> Void

        init(tapped: @escaping () -> Void, changed: @escaping (CGPoint) -> Void, ended: @escaping () -> Void, cancelled: @escaping () -> Void) {
            self.tapped = tapped
            self.changed = changed
            self.ended = ended
            self.cancelled = cancelled
        }

        @objc func tap(_ recognizer: UITapGestureRecognizer) { tapped() }

        /// A finger that rests on a grip before it moves still drags it. The block's long-press menu, which also gives the
        /// grip's own menu, starts lifting after about a quarter second and took the touch: a column or row held that long
        /// was not moved (seen on the iPad simulator, 2026-12-19). The drag now runs beside it and closes it once the
        /// finger moves; a press held without moving still opens the menu.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            true
        }

        /// The finger's place in the grip's own view.
        @objc func pan(_ recognizer: UIPanGestureRecognizer) {
            switch recognizer.state {
            case .began:
                Self.dismissContextMenus(around: recognizer.view)
                changed(recognizer.location(in: recognizer.view))
            case .changed: changed(recognizer.location(in: recognizer.view))
            case .ended: ended()
            case .cancelled, .failed: cancelled()
            case .possible: break
            @unknown default: break
            }
        }
    }
}

extension TableGripTouchArea.Coordinator {
    /// Closes the long-press menu of the grip's block, and of any view around it, that a held finger began to lift.
    static func dismissContextMenus(around view: UIView?) {
        var current = view
        while let ancestor = current {
            for case let interaction as UIContextMenuInteraction in ancestor.interactions { interaction.dismissMenu() }
            current = ancestor.superview
        }
    }
}

/// The view a table's grip takes touches with on iOS: the note's scrolling and the block handles' long press leave its
/// touches to it.
final class TableGripTouchView: UIView {}
#endif
