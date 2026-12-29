/**
 * File: MacPolishWindowTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The Mac's polish items seen in invisible windows: keys pressed in an open palette, the quick switcher's
 *              first lookup, the split's divider, the file tree's folder slide, the tab row under a resize, the PDF's
 *              page strip and the motion's length.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */
#if os(macOS)
import AppKit
import PDFKit
import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// Takes the first click in a window that is not the key window, which AppKit otherwise keeps for itself: a test's
/// invisible window never becomes the key window.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class MacPolishWindowTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func setUp() async throws {
        _ = NSApplication.shared
    }

    override func tearDown() async throws {
        windows.forEach { window in window.close() }
        windows = []
    }

    private func show(_ view: some View, width: CGFloat, height: CGFloat) -> NSWindow {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: width, height: height), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = FirstClickHostingView(rootView: view.frame(width: width, height: height))
        window.showInvisibly()
        windows.append(window)
        return window
    }

    private func press(_ keyCode: UInt16, _ characters: String, modifiers: NSEvent.ModifierFlags = [], unmodified: String? = nil,
                       in window: NSWindow) throws {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let event = try XCTUnwrap(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: window.windowNumber, context: nil, characters: characters,
                                                       charactersIgnoringModifiers: unmodified ?? characters, isARepeat: false, keyCode: keyCode))
            window.sendEvent(event)
        }
    }

    /// Lets the window update and animate for a while: what it shows then has no condition to wait for.
    private func turnRunLoop(seconds: TimeInterval = 0.05) async throws {
        let end = ContinuousClock.now + .seconds(seconds)
        try await waitUntil("the time has passed", pollingIntervalSeconds: 0.005) { ContinuousClock.now >= end }
    }

    /// The character AppKit gives a key that types nothing, such as an arrow.
    private func functionKey(_ code: Int) -> String { String(utf16CodeUnits: [unichar(code)], count: 1) }

    private func subviews<ViewType: NSView>(of type: ViewType.Type, in view: NSView) -> [ViewType] {
        var found = (view as? ViewType).map { match in [match] } ?? []
        for subview in view.subviews { found += subviews(of: type, in: subview) }
        return found
    }

    // MARK: - Palette keys (MAC-18)

    @Observable fileprivate final class Chosen {
        var identifiers: [String] = []
        var query = ""
    }

    private struct Palette: View {
        @Bindable var chosen: Chosen

        var body: some View {
            QuickPalette(prompt: "Find…", query: $chosen.query,
                         items: (0..<30).map { number in
                             PaletteItem(id: "\(number)", title: "Row \(number)", systemImage: "doc", run: { chosen.identifiers.append("\(number)") })
                         },
                         emptyMessage: "No rows", close: {})
        }
    }

    func testTheKeysMoveThePalettesSelectionAndStopAtItsEnds() async throws {
        let chosen = Chosen()
        let window = show(Palette(chosen: chosen), width: 700, height: 600)
        try await waitUntil("the palette's field has the keyboard") { (window.firstResponder as? NSTextView)?.isFieldEditor == true }

        func selected(after presses: () throws -> Void) async throws -> String? {
            try presses()
            try await turnRunLoop()
            let count = chosen.identifiers.count
            try press(36, "\r", in: window)
            try await waitUntil("Return runs the selected row", timeoutSeconds: 3) { chosen.identifiers.count > count }
            return chosen.identifiers.last
        }
        var row = try await selected { try press(45, "\u{0E}", modifiers: .control, unmodified: "n", in: window) }
        XCTAssertEqual(row, "1", "⌃N goes down")
        row = try await selected { try press(35, "\u{10}", modifiers: .control, unmodified: "p", in: window) }
        XCTAssertEqual(row, "0", "⌃P goes up")
        row = try await selected { try press(126, functionKey(NSUpArrowFunctionKey), modifiers: [.numericPad, .function], in: window) }
        XCTAssertEqual(row, "0", "Up stops at the first row")
        row = try await selected { try press(119, functionKey(NSEndFunctionKey), modifiers: .function, in: window) }
        XCTAssertEqual(row, "29", "End goes to the last row")
        row = try await selected { try press(125, functionKey(NSDownArrowFunctionKey), modifiers: [.numericPad, .function], in: window) }
        XCTAssertEqual(row, "29", "Down stops at the last row")
        row = try await selected { try press(115, functionKey(NSHomeFunctionKey), modifiers: .function, in: window) }
        XCTAssertEqual(row, "0", "Home goes to the first row")
        row = try await selected { try press(121, functionKey(NSPageDownFunctionKey), modifiers: .function, in: window) }
        XCTAssertEqual(row, "\(PaletteKeyMove.rowsPerPage)", "Page Down goes a page of rows down")
        row = try await selected { try press(116, functionKey(NSPageUpFunctionKey), modifiers: .function, in: window) }
        XCTAssertEqual(row, "0", "Page Up moves it back")
        XCTAssertEqual(chosen.query, "", "No key was typed into the field.")
    }

    /// The field kept the actions it was given before the results came in: Return waited for results that were there.
    func testReturnAndTheArrowsActOnTheResultsThatCameInAfterTheLetter() async throws {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let workspace = device.makeWorkspace()
        let files = ["Zebra crossing.md": "stripes", "Zebra herd.md": "grass"]
        try await workspace.openFolderAsVault(try TemporaryVault.make(prefix: "SwitcherKeys", files: files, for: self).root)
        try await waitUntil("the vault is indexed") { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        let window = show(QuickSwitcher(workspace: workspace, close: {}), width: 700, height: 600)
        try await waitUntil("the switcher's field has the keyboard") { (window.firstResponder as? NSTextView)?.isFieldEditor == true }
        try press(6, "z", in: window)
        try await turnRunLoop(seconds: 0.5)
        try press(36, "\r", in: window)
        try await waitUntil("Return opens the first match", timeoutSeconds: 5) { workspace.selection != nil }
        let first = workspace.selection
        try press(125, functionKey(NSDownArrowFunctionKey), modifiers: [.numericPad, .function], in: window)
        try press(36, "\r", in: window)
        try await waitUntil("Down and Return pressed at once open the second", timeoutSeconds: 5) { workspace.selection != first }
        XCTAssertTrue(files.keys.contains(workspace.selection?.rawValue ?? ""), "Return opened a note found, and made none: \(workspace.selection?.rawValue ?? "none")")
    }

    // MARK: - The quick switcher's first lookup (MAC-28)

    func testTheQuickSwitcherLooksUpTheFirstLetterWithoutAWait() async throws {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let clock = ManualClock()
        let workspace = device.makeWorkspace(clock: clock)
        let vault = try TemporaryVault.make(prefix: "Switcher", files: ["Zebra crossing.md": "stripes", "Other.md": "other"], for: self).root
        try await workspace.openFolderAsVault(vault)
        try await waitUntil("the vault is indexed") { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        let window = show(QuickSwitcher(workspace: workspace, close: {}), width: 700, height: 600)
        try await waitUntil("the switcher's field has the keyboard") { (window.firstResponder as? NSTextView)?.isFieldEditor == true }
        try await turnRunLoop(seconds: 0.2)
        // A person's first letter comes later than the switcher's opening, itself a first lookup.
        clock.advance(by: .seconds(1))
        try await turnRunLoop(seconds: 0.2)
        let sleepsBeforeTyping = clock.pendingSleepDurations

        try press(6, "z", in: window)
        try await turnRunLoop(seconds: 0.3)
        XCTAssertEqual(clock.pendingSleepDurations, sleepsBeforeTyping, "The first letter waits for nothing.")
        try press(36, "\r", in: window)
        try await waitUntil("Return opens the match found while the clock stood still", timeoutSeconds: 5) {
            workspace.selection?.rawValue == "Zebra crossing.md"
        }

        try press(14, "e", in: window)
        try await waitUntil("a letter typed at once after it waits for the typing to pause", timeoutSeconds: 5) {
            clock.pendingSleepDurations.contains(.milliseconds(60))
        }
    }

    // MARK: - The sidebar's first search (MAC-29)

    func testTheSidebarSearchesTheFirstLetterWithoutAWait() async throws {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let clock = ManualClock()
        let workspace = device.makeWorkspace(clock: clock)
        let vault = try TemporaryVault.make(prefix: "SidebarSearch", files: ["Zebra crossing.md": "stripes", "Other.md": "other"], for: self).root
        try await workspace.openFolderAsVault(vault)
        try await waitUntil("the vault is indexed") { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        let sidebar = VaultSidebar(workspace: workspace, creation: .constant(nil), showsSettings: .constant(false), showsVaultManager: .constant(false))
        _ = show(NavigationStack { sidebar }, width: 300, height: 600)
        try await turnRunLoop(seconds: 0.2)
        clock.advance(by: .seconds(1))

        workspace.sidebarSearch.query = "stripes"
        try await waitUntil("the note is found while the clock stands still", timeoutSeconds: 5) { !workspace.sidebarSearch.results.isEmpty }
        workspace.sidebarSearch.query = "stripes z"
        try await waitUntil("what is typed at once after it waits for the typing to pause", timeoutSeconds: 5) {
            clock.pendingSleepDurations.contains(.milliseconds(180))
        }
    }

    // MARK: - The split's divider (MAC-13)

    private final class Measured { var firstSideMaximumX: CGFloat = 0, secondSideMinimumX: CGFloat = 0, finishedDragCount = 0 }

    func testTheSplitsDividerIsAThinLineWithoutAHandleAndTakesAPointerBesideIt() async throws {
        let measured = Measured()
        let sides = HStack(spacing: 0) {
            Color.white.frame(width: 200)
                .onGeometryChange(for: CGFloat.self) { geometry in geometry.frame(in: .global).maxX } action: { maximumX in measured.firstSideMaximumX = maximumX }
            SplitDivider(direction: .sideBySide, fraction: 0.5, isHeldByFold: false, drag: { _ in },
                         endDrag: { _ in measured.finishedDragCount += 1 }, setFraction: { _ in })
            Color.white
                .onGeometryChange(for: CGFloat.self) { geometry in geometry.frame(in: .global).minX } action: { minimumX in measured.secondSideMinimumX = minimumX }
        }
        let window = show(sides.background(Color.white), width: 405, height: 200)
        try await waitUntil("the sides are laid out") { measured.secondSideMinimumX > 0 }
        XCTAssertEqual(measured.secondSideMinimumX - measured.firstSideMaximumX, 5, accuracy: 0.5)

        let contentView = try XCTUnwrap(window.contentView)
        let picture = try XCTUnwrap(contentView.bitmapImageRepForCachingDisplay(in: contentView.bounds))
        contentView.cacheDisplay(in: contentView.bounds, to: picture)
        if let folder = ProcessInfo.processInfo.environment["GRAPHITE_PICTURES"] {
            try picture.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("mac-13-divider.png"))
        }
        let scale = CGFloat(picture.pixelsWide) / contentView.bounds.width
        for pointX in stride(from: CGFloat(200), to: 205, by: 0.5) {
            let pixelX = Int(pointX * scale)
            XCTAssertEqual(picture.colorAt(x: pixelX, y: picture.pixelsHigh / 2), picture.colorAt(x: pixelX, y: 4),
                           "The middle of the divider looks as its end does: no handle at \(pointX).")
        }

        func drag(fromX pointX: CGFloat) async throws {
            let steps: [(NSEvent.EventType, CGFloat)] = [(.leftMouseDown, 0), (.leftMouseDragged, 6), (.leftMouseDragged, 12), (.leftMouseUp, 12)]
            for (type, distance) in steps {
                window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(with: type, location: CGPoint(x: pointX + distance, y: 100), modifierFlags: [],
                                                                  timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                                  context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
                try await turnRunLoop()
            }
        }
        try await drag(fromX: 202.5)
        XCTAssertEqual(measured.finishedDragCount, 1, "The divider itself takes hold.")
        try await drag(fromX: 198.5)
        XCTAssertEqual(measured.finishedDragCount, 2, "1.5 points before the divider still takes hold of it.")
        try await drag(fromX: 206.5)
        XCTAssertEqual(measured.finishedDragCount, 3, "1.5 points after it does too.")
        try await drag(fromX: 209)
        XCTAssertEqual(measured.finishedDragCount, 3, "4 points beside it does not.")
    }

    // MARK: - The file tree's folders (MAC-06)

    func testAFolderOfTheFileTreeSlidesOpenAndShut() async throws {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let workspace = device.makeWorkspace()
        workspace.store = VaultStore(root: try TemporaryVault.make(prefix: "Slide", files: ["Course/Week 1.md": "1", "Course/Week 2.md": "2",
                                                                                         "Course/Week 3.md": "3", "Zeta.md": "z"], for: self).root)
        let controller = FileTreeController(workspace: workspace)
        let scrollView = controller.makeScrollView()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = scrollView
        window.showInvisibly()
        windows.append(window)
        controller.update(FileTreeController.State(rootEntries: try ["Course", "Zeta.md"].map { name in
            VaultEntry(path: try VaultPath(name), isDirectory: name == "Course", size: 1, modified: .distantPast)
        }))
        let outlineView = try XCTUnwrap(controller.outlineView)
        XCTAssertTrue(window.makeFirstResponder(outlineView))
        outlineView.selectRowIndexes([0], byExtendingSelection: false)
        try await turnRunLoop(seconds: 0.3)

        /// Where the row under the folder's notes is drawn, sampled while the folder opens or shuts.
        func drawnPositions(after change: () throws -> Void) async throws -> [CGFloat] {
            let row = try XCTUnwrap(outlineView.rowView(atRow: outlineView.numberOfRows - 1, makeIfNecessary: true))
            var positions: [CGFloat] = [row.frame.minY]
            try change()
            for _ in 0..<60 {
                try await turnRunLoop(seconds: 0.008)
                positions.append(row.layer?.presentation()?.frame.minY ?? row.frame.minY)
            }
            return positions
        }
        func betweenTheEnds(_ positions: [CGFloat]) -> [CGFloat] {
            guard let first = positions.first, let last = positions.last else { return [] }
            return positions.filter { position in position > min(first, last) + 1 && position < max(first, last) - 1 }
        }

        let right = functionKey(NSRightArrowFunctionKey)
        let left = functionKey(NSLeftArrowFunctionKey)
        let firstOpening = try await drawnPositions { try press(124, right, modifiers: [.numericPad, .function], in: window) }
        try await waitUntil("the folder's notes are listed") { outlineView.numberOfRows == 5 }
        try await turnRunLoop(seconds: 0.4)
        let shutting = try await drawnPositions { try press(123, left, modifiers: [.numericPad, .function], in: window) }
        try await turnRunLoop(seconds: 0.4)
        XCTAssertEqual(outlineView.numberOfRows, 2)
        let secondOpening = try await drawnPositions { try press(124, right, modifiers: [.numericPad, .function], in: window) }
        print("MAC-06 first opening \(firstOpening.map { position in Int(position) })")
        print("MAC-06 shutting \(shutting.map { position in Int(position) })")
        print("MAC-06 second opening \(secondOpening.map { position in Int(position) })")
        // With Reduce Motion on, the rows are at their new places at once.
        XCTAssertEqual(betweenTheEnds(shutting).isEmpty, GraphiteMotion.isReduced, "The rows under a folder slide up as it shuts.")
        XCTAssertEqual(betweenTheEnds(secondOpening).isEmpty, GraphiteMotion.isReduced, "They slide down as it opens.")
    }

    // MARK: - The window's tab row and page strip (MAC-22, MAC-25)

    private func showWindow(files: [String], preparing: (URL) throws -> Void = { _ in }) async throws -> (WorkspaceModel, NSWindow) {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let workspace = device.makeWorkspace()
        let vault = try TemporaryVault.make(prefix: "Polish",
                                            files: Dictionary(uniqueKeysWithValues: files.map { name in (name, "Text of \(name)") }), for: self).root
        try preparing(vault)
        try await workspace.openFolderAsVault(vault)
        let window = try ViewSwitchingWindow.host(GraphiteRootView(workspace: workspace), for: self)
        try await turnRunLoop(seconds: 0.5)
        return (workspace, window)
    }

    func testResizingTheWindowLeavesTheTabRowWhereItIsWhileTheActiveTabFits() async throws {
        let names = (1...16).map { number in "Lecture number \(number).md" }
        let (workspace, window) = try await showWindow(files: names)
        for (position, name) in names.enumerated() {
            await workspace.open(try VaultPath(name), placement: position == 0 ? .currentTab : .newTab)
        }
        try await turnRunLoop(seconds: 1)
        let contentView = try XCTUnwrap(window.contentView)
        let tabRow = try XCTUnwrap(subviews(of: NSScrollView.self, in: contentView).first { scrollView in
            scrollView.frame.height < 100 && (scrollView.documentView?.frame.width ?? 0) > scrollView.contentView.bounds.width
        }, "A row of 16 tabs scrolls: \(subviews(of: NSScrollView.self, in: contentView).map { view in "\(view.frame) \(view.documentView?.frame.width ?? 0)" })")
        func offset() -> CGFloat { tabRow.contentView.bounds.minX }
        // The last tab is active and shown at the row's end. The row is moved a little, the tab staying whole in it.
        workspace.chooseTab(try XCTUnwrap(workspace.layout.allTabs.dropFirst(7).first).id)
        try await turnRunLoop(seconds: 0.5)
        tabRow.contentView.scroll(to: CGPoint(x: offset() - 40, y: 0))
        tabRow.reflectScrolledClipView(tabRow.contentView)
        try await turnRunLoop(seconds: 0.5)
        let kept = offset()
        for width in stride(from: CGFloat(1_430), through: 1_390, by: -10) {
            window.setContentSize(NSSize(width: width, height: 900))
            try await turnRunLoop(seconds: 0.1)
            XCTAssertEqual(offset(), kept, accuracy: 0.5, "The row does not move at width \(width).")
        }
    }

    func testThePDFsPageStripOpensAndShutsAtOnce() async throws {
        let (workspace, window) = try await showWindow(files: ["Note.md"]) { vault in
            let document = PDFDocument()
            for number in 0..<3 {
                let image = NSImage(size: CGSize(width: 612, height: 792), flipped: false) { area in
                    NSColor.white.setFill()
                    area.fill()
                    return true
                }
                document.insert(try XCTUnwrap(PDFPage(image: image)), at: number)
            }
            XCTAssertTrue(document.write(to: vault.appendingPathComponent("Slides.pdf")))
        }
        await workspace.open(try VaultPath("Slides.pdf"), placement: .currentTab)
        let contentView = try XCTUnwrap(window.contentView)
        try await waitUntil("the PDF is shown") { self.subviews(of: PDFView.self, in: contentView).contains { view in view.frame.width > 300 } }
        try await turnRunLoop(seconds: 1)
        func pageViewWidth() -> CGFloat {
            contentView.layoutSubtreeIfNeeded()
            return subviews(of: PDFView.self, in: contentView).map(\.frame.width).max() ?? 0
        }
        let items = try XCTUnwrap(window.toolbar).items
        let labels = items.map(\.label)
        let item = try XCTUnwrap(items.first { item in item.label == "Show Pages" || item.label == "Hide Pages" }, "Toolbar: \(labels)")
        let buttonView = try XCTUnwrap(item.view)
        func clickTheButton() throws {
            let center = buttonView.convert(CGPoint(x: buttonView.bounds.midX, y: buttonView.bounds.midY), to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(with: type, location: center, modifierFlags: [],
                                                                  timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                                  context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
            }
        }

        for turn in ["first", "second"] {
            let start = pageViewWidth()
            var widths: [CGFloat] = []
            try clickTheButton()
            for _ in 0..<50 {
                try await turnRunLoop(seconds: 0.008)
                widths.append(pageViewWidth())
            }
            let end = try XCTUnwrap(widths.last)
            print("MAC-25 \(turn) toggle from \(Int(start)): \(widths.map { width in Int(width) })")
            XCTAssertNotEqual(start, end, accuracy: 20, "The \(turn) click changed the strip.")
            XCTAssertTrue(widths.allSatisfy { width in abs(width - start) < 1 || abs(width - end) < 1 }, "No width in between.")
        }
    }

    // MARK: - Motion (MAC-10)

    func testTheMacsMotionIsShortAndDoesNotBounce() {
        XCTAssertEqual(GraphiteMotion.spring(for: .control), .smooth(duration: 0.15))
        XCTAssertEqual(GraphiteMotion.spring(for: .surface), .smooth(duration: 0.2))
        XCTAssertEqual(GraphiteMotion.spring(for: .thrown), .spring(duration: 0.25, bounce: 0))
    }
}
#endif
