/**
 * File: PlainTextReaderTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: A long older version of a note shows its text from start to end before it is restored.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

#if canImport(AppKit) && !canImport(UIKit)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// A note of 700 KB, drawn as one picture, was an empty page in File recovery and beside a
/// conflict: the copy looked empty, and was not worth restoring.
@MainActor
final class PlainTextReaderTests: XCTestCase {
    private var windows: [NSWindow] = []
    private static let noteName = "Lecture.md"
    private static let longText = (1...9_000).map { number in "Line \(number) of a long lecture, with enough words that it wraps in the sheet." }.joined(separator: "\n")

    override func tearDown() async throws {
        for window in windows { window.orderOut(nil) }
        windows = []
    }

    func testALongRecoveryCopyShowsItsTextFromStartToEnd() async throws {
        let (workspace, _) = try await makeWorkspace()
        let note = try VaultPath(Self.noteName)
        let fileRecovery = try XCTUnwrap(workspace.fileRecovery)
        try fileRecovery.takeSnapshot(of: Self.longText, for: note, minimumInterval: 0)
        let snapshot = try XCTUnwrap(try fileRecovery.snapshots(for: note).first)

        let window = show(SnapshotPreview(workspace: workspace, path: note, snapshot: snapshot, close: {}))

        try await assertTheLongTextIsShown(in: window)
    }

    func testALongConflictingVersionShowsItsTextFromStartToEnd() async throws {
        let (workspace, noteLocation) = try await makeWorkspace()
        let store = try FakeConflictVersionStore()
        workspace.conflictVersions.store = store
        let version = try store.addVersion(of: noteLocation, contents: Data(Self.longText.utf8), deviceName: "MacBook", modified: .now)

        // Too many lines differ to compare them, so the version is shown whole.
        let model = ConflictVersionsModel(path: try VaultPath(Self.noteName), workspace: workspace)
        let window = show(ConflictVersionPreview(workspace: workspace, model: model, version: version, close: {}))

        try await assertTheLongTextIsShown(in: window)
    }

    func testAnotherTextReplacesTheOneShown() async throws {
        let window = show(PlainTextReader(text: "First version", padding: 20))
        try await waitUntil("the first text is shown") { Self.textView(in: window.contentView)?.string == "First version" }

        let hosting = try XCTUnwrap(window.contentView as? NSHostingView<PlainTextReader>)
        let textView = try XCTUnwrap(Self.textView(in: hosting))

        hosting.rootView = PlainTextReader(text: "Second version", padding: 20)

        try await waitUntil("the second text is shown") { textView.string == "Second version" }
    }

    // MARK: Support

    private func makeWorkspace() async throws -> (workspace: WorkspaceModel, noteLocation: URL) {
        let vault = try TemporaryVault.make(prefix: "PlainTextReader", for: self).root
        // Shares no line with the long text.
        let currentText = (1...9_000).map { number in "Current \(number)" }.joined(separator: "\n")
        let noteLocation = vault.appendingPathComponent(Self.noteName)
        try Data(currentText.utf8).write(to: noteLocation)
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        return (workspace, noteLocation)
    }

    private func show(_ view: some View) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 560), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        windows.append(window)
        window.contentView = NSHostingView(rootView: view)
        window.showInvisibly()
        return window
    }

    private func assertTheLongTextIsShown(in window: NSWindow, file: StaticString = #filePath, line: UInt = #line) async throws {
        try await waitUntil("the text is read") { Self.textView(in: window.contentView)?.string == Self.longText }
        let textView = try XCTUnwrap(Self.textView(in: window.contentView), file: file, line: line)
        XCTAssertFalse(textView.isEditable, file: file, line: line)
        XCTAssertTrue(textView.isSelectable, file: file, line: line)
        XCTAssertGreaterThan(try darkPixelCount(in: textView), 0, "The start of the text is drawn.", file: file, line: line)

        textView.scrollToEndOfDocument(nil)
        window.contentView?.layoutSubtreeIfNeeded()

        XCTAssertGreaterThan(textView.visibleRect.minY, 50_000, "The view is at the end of the text.", file: file, line: line)
        XCTAssertGreaterThan(try darkPixelCount(in: textView), 0, "The end of the text is drawn.", file: file, line: line)
    }

    /// The dark pixels of what is on screen, looked at three pixels apart.
    private func darkPixelCount(in textView: NSTextView) throws -> Int {
        let area = textView.visibleRect
        let bitmap = try XCTUnwrap(textView.bitmapImageRepForCachingDisplay(in: area))
        textView.cacheDisplay(in: area, to: bitmap)
        var count = 0
        for row in stride(from: 0, to: bitmap.pixelsHigh, by: 3) {
            for column in stride(from: 0, to: bitmap.pixelsWide, by: 3) {
                guard let color = bitmap.colorAt(x: column, y: row)?.usingColorSpace(.sRGB) else { continue }
                if color.alphaComponent > 0.5, color.brightnessComponent < 0.5 { count += 1 }
            }
        }
        return count
    }

    private static func textView(in view: NSView?) -> NSTextView? {
        guard let view else { return nil }
        if let textView = view as? NSTextView { return textView }
        for subview in view.subviews { if let found = textView(in: subview) { return found } }
        return nil
    }
}
#endif
