/**
 * File: MacChangesAtOnceWindowTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: What a key or a command changes in the Mac's window is there at once: the list of suggestions, the quick
 *              switcher, the template list and Focus Mode, seen in pictures of an invisible window; the tab overview fades
 *              in at its own size.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */
#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// The commands are chosen as slash commands typed in the note, so they come from the window itself, without a menu bar.
@MainActor
final class MacChangesAtOnceWindowTests: XCTestCase {
    /// Set it to a folder to keep the pictures, for a look at them.
    private static let folderVariable = "GRAPHITE_CHANGES_AT_ONCE_PICTURES"

    override func setUp() async throws {
        _ = NSApplication.shared
    }

    private func showWindow() async throws -> (WorkspaceModel, NSWindow, MarkdownMacTextView) {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let workspace = device.makeWorkspace()
        workspace.preferences.library.presentation = .list
        let files = ["Optics.md": "# Optics\n\nLight bends at a surface.\n\n", "Lenses/Thin lens.md": "# Thin lens\n", "Lenses/Thick lens.md": "# Thick lens\n",
                     "Templates/Lecture.md": "# {{title}}\n", "Templates/Exercise.md": "# {{title}}\n"]
        try await workspace.openFolderAsVault(try TemporaryVault.make(prefix: "ChangesAtOnce", files: files, for: self).root)
        try await waitUntil("the vault is indexed", timeoutSeconds: 60) { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        await workspace.open(try VaultPath("Lenses/Thin lens.md"), placement: .currentTab)
        await workspace.open(try VaultPath("Optics.md"), placement: .newTab)
        let window = try ReleaseVaultWindow.show(GraphiteRootView(workspace: workspace), for: self)
        let quietWatch = MainThreadQuietWatch(window: window, quietStepsToStop: 100)
        _ = try await quietWatch.measure({}, until: { self.editor(in: window) != nil })
        let editor = try XCTUnwrap(self.editor(in: window))
        window.makeFirstResponder(editor)
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        _ = try await quietWatch.measure({})
        return (workspace, window, editor)
    }

    private func editor(in window: NSWindow) -> MarkdownMacTextView? {
        func search(_ view: NSView) -> MarkdownMacTextView? {
            if let editor = view as? MarkdownMacTextView { return editor }
            for subview in view.subviews { if let editor = search(subview) { return editor } }
            return nil
        }
        return window.contentView.flatMap(search)
    }

    private func type(_ text: String, in editor: NSTextView) throws {
        for character in text {
            let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: editor.window?.windowNumber ?? 0, context: nil, characters: String(character),
                                                       charactersIgnoringModifiers: String(character), isARepeat: false, keyCode: character == " " ? 49 : 0))
            editor.keyDown(with: event)
        }
    }

    /// Types `/query` and waits until the command called `title` is listed; choosing it is left to the test.
    private func list(_ title: String, query: String, workspace: WorkspaceModel, editor: NSTextView) async throws -> Int {
        let completion = try XCTUnwrap(workspace.markdownSession).completion
        try type("/" + query, in: editor)
        try await waitUntil("\(title) is listed") { completion.isVisible && completion.items.contains { item in item.title == title } }
        return try XCTUnwrap(completion.items.firstIndex { item in item.title == title })
    }

    private func picture(of window: NSWindow, named name: String) throws -> Data {
        let picture = try XCTUnwrap(ReleaseVaultWindow.screenshot(of: window))
        if let folder = ProcessInfo.processInfo.environment[Self.folderVariable] {
            let output = URL(fileURLWithPath: folder, isDirectory: true)
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            try picture.write(to: output.appendingPathComponent("\(name).png"))
        }
        return picture
    }

    /// The window's points, sampled every fourth.
    private struct Samples {
        let bytes: [UInt8]
        let width: Int
        let height: Int
        var count: Int { width * height }
    }

    private func samples(of picture: Data, reducedBy factor: Int = 4) throws -> Samples {
        let image = try XCTUnwrap(NSBitmapImageRep(data: picture)?.cgImage)
        let width = image.width / factor, height = image.height / factor
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return Samples(bytes: bytes, width: width, height: height)
    }

    /// Of the window's points, how many differ between two pictures of it, from 0 to 1.
    private func differingShare(of first: Data, and second: Data) throws -> Double {
        let first = try samples(of: first), second = try samples(of: second)
        XCTAssertEqual(first.count, second.count)
        let differing = (0..<first.count).filter { point in
            (0..<3).contains { channel in abs(Int(first.bytes[point * 4 + channel]) - Int(second.bytes[point * 4 + channel])) > 12 }
        }
        return Double(differing.count) / Double(first.count)
    }

    /// The frame of the shown tab's card, as shares of the window's sides, found by its blue border: beside the sidebar's
    /// icons and above the list of commands, nothing else is blue. Nil while the overview is not seen.
    private func shownCardFrame(in picture: Data) throws -> CGRect? {
        let samples = try samples(of: picture)
        let bluePoints = (0..<samples.count).filter { point in
            Double(point % samples.width) > 0.2 * Double(samples.width) && Double(point / samples.width) < 0.32 * Double(samples.height)
                && Int(samples.bytes[point * 4 + 2]) - Int(samples.bytes[point * 4]) > 30
        }
        let columns = bluePoints.map { point in Double(point % samples.width) / Double(samples.width) }
        let rows = bluePoints.map { point in Double(point / samples.width) / Double(samples.height) }
        guard let left = columns.min(), let right = columns.max(), let top = rows.min(), let bottom = rows.max(),
              right - left > 0.05, bottom - top > 0.05 else { return nil }
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    /// How many bluish points the card holds inside its border: the chosen row of a list of suggestions is some of them.
    private func bluishPointCount(inside card: CGRect, of picture: Data) throws -> Int {
        let samples = try samples(of: picture)
        let inside = card.insetBy(dx: 0.02, dy: 0.03)
        return (0..<samples.count).filter { point in
            inside.contains(CGPoint(x: Double(point % samples.width) / Double(samples.width), y: Double(point / samples.width) / Double(samples.height)))
                && Int(samples.bytes[point * 4 + 2]) - Int(samples.bytes[point * 4]) > 12
        }.count
    }

    /// How many dark points the card holds under Add Property and left of its close button: the note's title and text.
    private func darkPointCount(inside card: CGRect, of picture: Data) throws -> Int {
        let samples = try samples(of: picture, reducedBy: 1)
        let text = CGRect(x: card.minX + card.width * 0.05, y: card.minY + card.height * 0.085, width: card.width * 0.6, height: card.height * 0.8)
        return (0..<samples.count).filter { point in
            text.contains(CGPoint(x: Double(point % samples.width) / Double(samples.width), y: Double(point / samples.width) / Double(samples.height)))
                && (0..<3).allSatisfy { channel in samples.bytes[point * 4 + channel] < 170 }
        }.count
    }

    /// Makes a change and takes the window's pictures from the first one that shows it until it is still.
    /// The change shows once one point in a hundred differs, or as `isShown` tells from the picture.
    private func pictures(of window: NSWindow, named name: String, isShown: ((Data) throws -> Bool)? = nil,
                          change: () -> Void) async throws -> (first: Data, settled: Data) {
        let before = try picture(of: window, named: "\(name)-0-before")
        change()
        var first = before
        try await waitUntil("the change shows", timeoutSeconds: 10, pollingIntervalSeconds: 0.005) {
            window.contentView?.layoutSubtreeIfNeeded()
            first = try picture(of: window, named: "\(name)-1-first")
            if let isShown { return try isShown(first) }
            return try differingShare(of: before, and: first) > 0.01
        }
        _ = try await MainThreadQuietWatch(window: window, quietStepsToStop: 100).measure({})
        return (first, try picture(of: window, named: "\(name)-2-settled"))
    }

    func testTheSuggestionsAreThereAtOnce() async throws {
        let (workspace, window, editor) = try await showWindow()
        let completion = try XCTUnwrap(workspace.markdownSession).completion
        try type("[[Thi", in: editor)
        try await waitUntil("the notes are listed") { completion.isVisible }
        let first = try picture(of: window, named: "suggestions-1-first")
        _ = try await MainThreadQuietWatch(window: window, quietStepsToStop: 100).measure({})
        let settled = try picture(of: window, named: "suggestions-2-settled")
        XCTAssertLessThan(try differingShare(of: first, and: settled), 0.01, "The list does not grow in.")
    }

    func testTheQuickSwitcherAndFocusModeAreThereAtOnce() async throws {
        let (workspace, window, editor) = try await showWindow()
        let completion = try XCTUnwrap(workspace.markdownSession).completion
        let focusMode = try await list(GraphiteCommand.toggleFocusMode.title, query: "focus", workspace: workspace, editor: editor)
        let focus = try await pictures(of: window, named: "focus-mode") { completion.accept(focusMode) }
        XCTAssertLessThan(try differingShare(of: focus.first, and: focus.settled), 0.02, "The panels do not slide out.")

        let switcher = try await list(GraphiteCommand.quickSwitcher.title, query: "switcher", workspace: workspace, editor: editor)
        let palette = try await pictures(of: window, named: "quick-switcher") { completion.accept(switcher) }
        XCTAssertLessThan(try differingShare(of: palette.first, and: palette.settled), 0.05, "The switcher does not slide in; its recent files may come later.")
    }

    func testTheTemplateListTakesThePaletteOfCommandsPlaceWithoutAWait() async throws {
        let (workspace, window, editor) = try await showWindow()
        let completion = try XCTUnwrap(workspace.markdownSession).completion
        let templates = try await list("Template…", query: "template", workspace: workspace, editor: editor)
        let picker = try await pictures(of: window, named: "template-list") { completion.accept(templates) }
        XCTAssertLessThan(try differingShare(of: picker.first, and: picker.settled), 0.05)
    }

    func testTheTabOverviewOnlyFadesIn() async throws {
        let (workspace, window, editor) = try await showWindow()
        let completion = try XCTUnwrap(workspace.markdownSession).completion
        let overview = try await list(GraphiteCommand.showTabOverview.title, query: "tab", workspace: workspace, editor: editor)
        let shown = try await pictures(of: window, named: "tab-overview", isShown: { picture in try self.shownCardFrame(in: picture) != nil },
                                       change: { completion.accept(overview) })
        let first = try XCTUnwrap(shownCardFrame(in: shown.first)), settled = try XCTUnwrap(shownCardFrame(in: shown.settled))
        XCTAssertGreaterThan(settled.width, 0.1, "The card is seen: \(settled).")
        XCTAssertEqual(try bluishPointCount(inside: settled, of: shown.settled), 0, "The list the command was chosen from is not in the note's picture.")
        XCTAssertGreaterThan(try darkPointCount(inside: settled, of: shown.settled), 0, "The note's title and text are in its picture.")
        for (atFirst, atLast) in [(first.minX, settled.minX), (first.minY, settled.minY), (first.maxX, settled.maxX), (first.maxY, settled.maxY)] {
            XCTAssertEqual(atFirst, atLast, accuracy: 0.01, "It has its whole size at once: \(first), then \(settled).")
        }
    }
}
#endif
