/**
 * File: DragThatAlwaysEndsTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: A drag with the mouse is told to be over once, also when the button's release never reached the window:
 *              the canvas and the graph then went on with the card or node of the drag before.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class DragThatAlwaysEndsTests: XCTestCase {
    private enum Step: Equatable {
        case moved(from: CGFloat)
        case released
        case lost
    }

    @MainActor private final class Record {
        var steps: [Step] = []
        var clickCount = 0
    }

    /// A click in the key window reaches its views at once. One that made the window key would be spent on that, and would
    /// bring the test process in front of the person's app.
    private final class AlwaysKeyWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var canBecomeKey: Bool { false }
    }

    private var pressNumber = 0

    private func show(_ record: Record) -> NSWindow {
        show(Color.gray.frame(width: 400, height: 400).contentShape(Rectangle())
            .dragThatAlwaysEnds(minimumDistance: 4, changed: { drag in record.steps.append(.moved(from: drag.startLocation.x)) },
                                ended: { drag in record.steps.append(drag == nil ? .lost : .released) })
            .onTapGesture { record.clickCount += 1 })
    }

    private func show(_ view: some View) -> NSWindow {
        NSApplication.shared.setActivationPolicy(.accessory)
        let window = AlwaysKeyWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.showInvisibly()
        window.layoutIfNeeded()
        addTeardownBlock { @MainActor in
            window.close()
            NSApp.discardEvents(matching: .any, before: nil)
        }
        return window
    }

    /// SwiftUI's gestures take the mouse only from the application's own event queue.
    private func send(_ type: NSEvent.EventType, atHorizontal horizontal: CGFloat, vertical: CGFloat = 200, in window: NSWindow) throws {
        if type == .leftMouseDown { pressNumber += 1 }
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: CGPoint(x: horizontal, y: vertical), modifierFlags: [],
                                                     timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                                                     eventNumber: pressNumber, clickCount: 1, pressure: 1))
        NSApp.postEvent(event, atStart: false)
        while let next = NSApp.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: true) { NSApp.sendEvent(next) }
    }

    func testADragWhoseReleaseIsLostEndsBeforeTheNextOneBegins() async throws {
        let record = Record()
        let window = show(record)
        try send(.leftMouseDown, atHorizontal: 100, in: window)
        try send(.leftMouseDragged, atHorizontal: 130, in: window)
        try await waitUntil("the drag is under way") { record.steps.last == .moved(from: 100) }
        try send(.leftMouseUp, atHorizontal: 130, in: window)
        try await waitUntil("the drag ends") { record.steps.last == .released }

        try send(.leftMouseDown, atHorizontal: 100, in: window)
        try send(.leftMouseDragged, atHorizontal: 130, in: window)
        try await waitUntil("the second drag is under way") { record.steps.last == .moved(from: 100) }
        XCTAssertFalse(record.steps.contains(.lost), "A drag released is not told to be lost as well.")
        // The release goes to another app. The next press is elsewhere.
        try send(.leftMouseDown, atHorizontal: 300, in: window)
        try await waitUntil("the lost drag ends") { record.steps.last == .lost }
        try send(.leftMouseDragged, atHorizontal: 330, in: window)
        try await waitUntil("the next drag is under way") { record.steps.last == .moved(from: 300) }
        try send(.leftMouseUp, atHorizontal: 330, in: window)
        try await waitUntil("the next drag ends") { record.steps.last == .released }
        XCTAssertEqual(record.steps.filter { step in step == .lost }.count, 1)
        XCTAssertEqual(record.steps.filter { step in step == .released }.count, 2)
    }

    func testAClickAfterALostReleaseEndsTheDragToo() async throws {
        let record = Record()
        let window = show(record)
        try send(.leftMouseDown, atHorizontal: 100, in: window)
        try send(.leftMouseDragged, atHorizontal: 130, in: window)
        try await waitUntil("the drag is under way") { record.steps.last == .moved(from: 100) }
        try send(.leftMouseDown, atHorizontal: 300, in: window)
        try send(.leftMouseUp, atHorizontal: 300, in: window)
        try await waitUntil("the lost drag ends") { record.steps.last == .lost }
    }

    /// The line that shows where a table's row or column would go stayed until a grip was pressed again.
    func testThePointerMovingWithNoButtonHeldEndsALostDrag() async throws {
        let record = Record()
        let window = show(record)
        try send(.leftMouseDown, atHorizontal: 100, in: window)
        try send(.leftMouseDragged, atHorizontal: 130, in: window)
        try await waitUntil("the drag is under way") { record.steps.last == .moved(from: 100) }
        // The release goes to another app, and the pointer comes back over the window.
        try send(.mouseMoved, atHorizontal: 300, in: window)
        XCTAssertEqual(record.steps.last, .lost)
        // The gesture's own state is put back by the next press, which tells nothing twice.
        try send(.leftMouseDown, atHorizontal: 300, in: window)
        try send(.leftMouseUp, atHorizontal: 300, in: window)
        try send(.leftMouseDown, atHorizontal: 200, in: window)
        try send(.leftMouseDragged, atHorizontal: 230, in: window)
        try await waitUntil("the next drag is under way") { record.steps.last == .moved(from: 200) }
        XCTAssertEqual(record.steps.filter { step in step == .lost }.count, 1)
        // A drag that is released is not lost, however soon the pointer moves on.
        try send(.leftMouseUp, atHorizontal: 230, in: window)
        try send(.mouseMoved, atHorizontal: 300, in: window)
        try await waitUntil("the next drag ends") { record.steps.last == .released }
        XCTAssertEqual(record.steps.filter { step in step == .lost }.count, 1)
    }

    /// A drag told as lost whose release comes after all moved a card or a column that had been given up.
    func testADragToldAsLostIsNotToldAgainWhenItsReleaseComesAfterAll() async throws {
        let record = Record()
        let window = show(record)
        try send(.leftMouseDown, atHorizontal: 100, in: window)
        try send(.leftMouseDragged, atHorizontal: 130, in: window)
        try await waitUntil("the drag is under way") { record.steps.last == .moved(from: 100) }
        try send(.mouseMoved, atHorizontal: 131, in: window)
        try send(.leftMouseUp, atHorizontal: 131, in: window)
        try send(.leftMouseDown, atHorizontal: 200, in: window)
        try send(.leftMouseDragged, atHorizontal: 230, in: window)
        try send(.leftMouseUp, atHorizontal: 230, in: window)
        try await waitUntil("the next drag ends") { record.steps.last == .released }
        XCTAssertEqual(record.steps, [.moved(from: 100), .lost, .moved(from: 200), .released])
    }

    func testADragEndsWhenItsViewGoes() async throws {
        let record = Record()
        let draggedView = DraggedView()
        let window = show(PassingView(draggedView: draggedView, record: record))
        try send(.leftMouseDown, atHorizontal: 100, in: window)
        try send(.leftMouseDragged, atHorizontal: 130, in: window)
        try await waitUntil("the drag is under way") { record.steps.last == .moved(from: 100) }
        draggedView.isShown = false
        try await waitUntil("the drag ends") { window.layoutIfNeeded(); return record.steps.last == .lost }
        try send(.leftMouseUp, atHorizontal: 130, in: window)
        XCTAssertEqual(record.steps, [.moved(from: 100), .lost])
    }

    func testAPressBesideTheDraggedViewEndsALostDrag() async throws {
        let record = Record()
        let window = show(HStack(spacing: 0) {
            Color.gray.frame(width: 200, height: 400).contentShape(Rectangle())
                .dragThatAlwaysEnds(minimumDistance: 4, changed: { drag in record.steps.append(.moved(from: drag.startLocation.x)) },
                                    ended: { drag in record.steps.append(drag == nil ? .lost : .released) })
            Color.blue.frame(width: 200, height: 400)
        })
        try send(.leftMouseDown, atHorizontal: 100, in: window)
        try send(.leftMouseDragged, atHorizontal: 130, in: window)
        try await waitUntil("the drag is under way") { record.steps.last == .moved(from: 100) }
        try send(.leftMouseDown, atHorizontal: 300, in: window)
        XCTAssertEqual(record.steps.last, .lost)
        try send(.leftMouseUp, atHorizontal: 300, in: window)
    }

    /// After a column's grip was dragged and its release lost, another column's grip dropped where that drag had been moved
    /// the first column there (HUNT-938).
    func testATableGripMovesItsOwnColumnAfterTheReleaseOfAnotherWasLost() async throws {
        let table = "| A | B | C |\n| --- | --- | --- |\n| 1 | 2 | 3 |\n"
        let written = WrittenTable(table)
        let editor = LivePreviewTableEditor()
        func viewUpdates() {
            editor.update(source: written.source, textSize: 17, sourceEditing: RenderedBlockSourceEditing(replaceSource: { _, transform in
                written.source = transform(written.source) ?? written.source
                viewUpdates()
            }, setIsEditingInView: { _, _ in }))
        }
        viewUpdates()
        // Three columns of 100 points and two rows of 40, with room around them for the grips.
        let layout = TableCellGrid(rowBounds: (0..<2).map { row in CGRect(x: 0, y: row * 40, width: 300, height: 40) },
                                   columnBounds: (0..<3).map { column in CGRect(x: column * 100, y: 0, width: 100, height: 80) },
                                   bounds: CGRect(x: 0, y: 0, width: 300, height: 80))
        let origin = CGPoint(x: 50, y: 160)
        editor.layout = layout
        editor.tablePlacement = TablePlacementInBlock(origin: origin, blockSize: CGSize(width: 400, height: 400))
        // The edited cell's column and the pointer's cell's show their grips.
        editor.beginEditing(TableCellPosition(row: 1, column: 0))
        let firstGrip = TableGripsGeometry(tableBounds: layout.bounds, placement: editor.tablePlacement).columnGrip(for: layout.columnBounds(0))
        let window = show(LivePreviewTableGrips(layout: layout, editor: editor, hoveredCell: TableCellPosition(row: 1, column: 2))
            .frame(width: 300, height: 80, alignment: .topLeading)
            .coordinateSpace(.named(TableCellSelectionGesture.coordinateSpaceName))
            .offset(x: origin.x, y: origin.y)
            .frame(width: 400, height: 400, alignment: .topLeading))
        let gripHeight = 400 - (origin.y + firstGrip.midY)

        try send(.leftMouseDown, atHorizontal: 100, vertical: gripHeight, in: window)
        try send(.leftMouseDragged, atHorizontal: 200, vertical: gripHeight, in: window)
        try send(.leftMouseDragged, atHorizontal: 300, vertical: gripHeight, in: window)
        try await waitUntil("the first column's grip is dragged") { editor.selectedRange?.columns == 0...0 }
        // The release goes to another app, and SwiftUI spends the next press on that.
        try send(.leftMouseDown, atHorizontal: 300, vertical: gripHeight, in: window)
        try send(.leftMouseUp, atHorizontal: 300, vertical: gripHeight, in: window)
        try send(.leftMouseDown, atHorizontal: 300, vertical: gripHeight, in: window)
        try send(.leftMouseDragged, atHorizontal: 310, vertical: gripHeight, in: window)
        try send(.leftMouseUp, atHorizontal: 310, vertical: gripHeight, in: window)
        // Dropped on its own column, the third one stays; then it is dropped on the second.
        try send(.leftMouseDown, atHorizontal: 300, vertical: gripHeight, in: window)
        try send(.leftMouseDragged, atHorizontal: 200, vertical: gripHeight, in: window)
        try send(.leftMouseUp, atHorizontal: 200, vertical: gripHeight, in: window)
        try await waitUntil("a column moves") { written.source != table }
        XCTAssertEqual(written.source, "| A | C | B |\n| --- | --- | --- |\n| 1 | 3 | 2 |\n", "Only the dragged column moves.")
    }

    /// A picture resized by its corner goes on from the width it shows after a drag whose release was lost (HUNT-941).
    func testAPicturesNextResizeGoesOnFromTheWidthItShowsAfterALostRelease() async throws {
        let resized = ResizedPicture()
        let window = show(ResizablePicture(resized: resized).frame(width: 400, height: 400, alignment: .topLeading))
        try await waitUntil("the picture is drawn") { resized.drawnWidth == 200 }
        try send(.leftMouseDown, atHorizontal: 190, vertical: 310, in: window)
        try send(.leftMouseDragged, atHorizontal: 240, vertical: 310, in: window)
        try await waitUntil("the picture follows the drag") { resized.drawnWidth == 250 }
        // The release goes to another app, and SwiftUI spends the next press on that.
        try send(.leftMouseDown, atHorizontal: 240, vertical: 310, in: window)
        try send(.leftMouseUp, atHorizontal: 240, vertical: 310, in: window)
        try send(.leftMouseDown, atHorizontal: 240, vertical: 310, in: window)
        try send(.leftMouseDragged, atHorizontal: 250, vertical: 310, in: window)
        try send(.leftMouseUp, atHorizontal: 250, vertical: 310, in: window)
        try await waitUntil("the width is written") { !resized.committedWidths.isEmpty }
        XCTAssertEqual(resized.committedWidths, [260])
    }

    /// A cover being repositioned and the camera's preview, moved or resized, jumped back to where the drag before had begun
    /// when that one's release was lost (HUNT-911). What they remember of a drag is tested, without the camera.
    func testADragGoesOnFromWhatIsShownWhenTheEndOfTheOneBeforeWasNeverTold() {
        var widthAtDragStart = DragStartValue<CGFloat>()
        XCTAssertFalse(widthAtDragStart.isDragging)
        let firstStart = CGPoint(x: 200, y: 100)
        XCTAssertEqual(widthAtDragStart.value(ofDragFrom: firstStart, shownValue: 240), 240)
        XCTAssertEqual(widthAtDragStart.value(ofDragFrom: firstStart, shownValue: 300), 240, "One drag keeps the width it began with.")
        XCTAssertTrue(widthAtDragStart.isDragging)
        // No end is told; the next drag begins at the corner where the first one left it.
        let nextStart = CGPoint(x: 260, y: 100)
        XCTAssertEqual(widthAtDragStart.value(ofDragFrom: nextStart, shownValue: 300), 300)
        XCTAssertEqual(widthAtDragStart.value(ofDragFrom: nextStart, shownValue: 320), 300)
        widthAtDragStart.end()
        XCTAssertFalse(widthAtDragStart.isDragging)
        XCTAssertEqual(widthAtDragStart.value(ofDragFrom: nextStart, shownValue: 320), 320, "A drag told to be over is not gone on with.")
    }

    /// The divider of a split went on from where the drag before had begun when that one's release was lost, and the place it
    /// was left at was not kept (HUNT-911).
    func testTheDividerOfASplitIsLetGoWhenItsReleaseIsLost() async throws {
        let divided = DividedPanes()
        let window = show(HStack(spacing: 0) {
            Color.gray.frame(width: 200)
            SplitDivider(direction: .sideBySide, fraction: 0.5, isHeldByFold: false, drag: { translation in divided.translations.append(translation) },
                         endDrag: { _ in divided.endCount += 1 }, setFraction: { _ in })
            Color.gray
        }.frame(width: 400, height: 400).coordinateSpace(.named(SplitDivider.coordinateSpaceName)))
        try send(.leftMouseDown, atHorizontal: 202, in: window)
        try send(.leftMouseDragged, atHorizontal: 232, in: window)
        try await waitUntil("the divider is dragged") { divided.translations.last == 30 }
        XCTAssertEqual(divided.endCount, 0)
        // The release goes to another app; the divider of this test stays where it is, so the next press is on it again.
        try send(.leftMouseDown, atHorizontal: 202, in: window)
        try await waitUntil("the lost drag ends") { divided.endCount == 1 }
        try send(.leftMouseUp, atHorizontal: 202, in: window)
    }

    @MainActor @Observable fileprivate final class DraggedView {
        var isShown = true
    }

    /// A view that can be dragged until it is taken away.
    private struct PassingView: View {
        let draggedView: DraggedView
        let record: Record

        var body: some View {
            ZStack {
                if draggedView.isShown {
                    Color.gray.contentShape(Rectangle())
                        .dragThatAlwaysEnds(minimumDistance: 4, changed: { drag in record.steps.append(.moved(from: drag.startLocation.x)) },
                                            ended: { drag in record.steps.append(drag == nil ? .lost : .released) })
                }
            }
            .frame(width: 400, height: 400)
        }
    }

    @MainActor private final class DividedPanes {
        var translations: [CGFloat] = []
        var endCount = 0
    }

    @MainActor private final class ResizedPicture {
        var drawnWidth: CGFloat = 0
        var committedWidths: [Int] = []
    }

    /// A picture of 200 by 100 points, drawn at the width its corner is dragged to.
    private struct ResizablePicture: View {
        let resized: ResizedPicture
        @State private var draggedWidth: CGFloat?

        var body: some View {
            Color.gray.frame(width: draggedWidth ?? 200, height: 100)
                .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.width } action: { width in resized.drawnWidth = width }
                .modifier(EmbeddedImageResizeHandle(commitWidth: { width in resized.committedWidths.append(width) }, isPointerOver: false,
                                                    columnWidth: 400, draggedWidth: $draggedWidth))
        }
    }

    @MainActor private final class WrittenTable {
        var source: String

        init(_ source: String) { self.source = source }
    }
}
#endif
