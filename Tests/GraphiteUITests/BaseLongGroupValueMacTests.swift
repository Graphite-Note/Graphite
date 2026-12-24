/**
 * File: BaseLongGroupValueMacTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: The heading of a base's group shows its count beside a value longer than the view, also in a table wider
 *              than the view.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class BaseLongGroupValueMacTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        for window in windows { window.close() }
        windows = []
    }

    /// A table of six columns, about twice as wide as the view, with `noteCount` notes of one long status.
    private func table(noteCount: Int) throws -> some View {
        let definition = try BaseDefinition.parse("views:\n  - type: table\n    name: Notes\n    groupBy:\n      property: status\n"
            + "      direction: ASC\n    order: [file.name, note.a, note.b, note.c, note.d, note.e]\n")
        let status = Array(repeating: "waiting for an answer", count: 40).joined(separator: " and ")
        let records = try (1...noteCount).map { number in
            BaseFileRecord(path: try VaultPath("Note \(number).md"), size: 1, createdDate: .now, modifiedDate: .now,
                           properties: try XCTUnwrap(BaseFrontmatter.entries(fromYAML: "status: \(status)")))
        }
        let result = BaseQueryEngine(definition: definition, environment: BaseEvaluationEnvironment(), thisRecord: nil).run(viewIndex: 0, records: records)
        let actions = BaseViewActions(openPath: { _ in }, openLink: { _ in }, editRequest: { _, _, _ in nil }, beginEditing: { _ in }, toggleCheckbox: { _, _ in },
                                      requestedCheckboxValue: { _ in nil }, thumbnails: BaseThumbnailStore(), vaultRoot: URL(filePath: "/Long group vault"),
                                      contentVersion: 0) // No picture is read.
        return BaseTableView(result: result, sortKeys: [], actions: actions, sort: { _, _ in })
    }

    private func show(_ content: some View) -> NSView {
        let size = CGSize(width: 600, height: 300)
        let hostingView = NSHostingView(rootView: content.frame(width: size.width, height: size.height).background(.white).environment(\.colorScheme, .light))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        window.setFrameOrigin(CGPoint(x: -30_000, y: -30_000))
        window.showInvisibly()
        windows.append(window)
        return hostingView
    }

    /// The darkness of each pixel of the group's heading, which stands under the table's header.
    private func heading(in view: NSView) throws -> [Int] {
        view.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsHigh) / view.bounds.height
        return (Int(36 * scale)..<Int(64 * scale)).flatMap { row in
            (0..<bitmap.pixelsWide).map { column in
                Int(((bitmap.colorAt(x: column, y: row)?.usingColorSpace(.deviceGray)?.whiteComponent ?? 1) * 10).rounded())
            }
        }
    }

    /// The two headings differ in their count alone: they are the same picture where the value pushes it out of sight.
    func testTheCountStandsBesideAValueLongerThanTheView() async throws {
        let twoNotes = show(try table(noteCount: 2)), eightNotes = show(try table(noteCount: 8))
        try await waitUntil("the headings are drawn", timeoutSeconds: 10) {
            try heading(in: twoNotes).contains { white in white < 5 } && heading(in: eightNotes).contains { white in white < 5 }
        }
        try await waitUntil("the headings show their counts, 2 and 8", timeoutSeconds: 10) {
            try zip(heading(in: twoNotes), heading(in: eightNotes)).filter { white, otherWhite in white != otherWhite }.count > 5
        }
    }
}
#endif
