/**
 * File: FileListDrawnInsideANoticeTests.swift
 * -------------------------------------------
 * Layer: Tests
 * Description: A view SwiftUI first draws from inside the notice of a change is not left behind: it learns the file
 *              list's new rows, the folder just opened and the file to reveal.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Observation
import XCTest
import GraphiteCore
@testable import GraphiteUI

/// 2026-12-23: Observation tells of a change before the property holds it, and SwiftUI can draw the views an earlier change
/// asked for from inside that notice. One that had not read the property before read the old value there and was not told
/// again: a folder's row stayed closed and never listed its contents, and Reveal in Sidebar was not heard by a sidebar just
/// shown. Seen in a list of SwiftUI's own; here a stand-in reads at exactly that moment.
@MainActor
final class FileListDrawnInsideANoticeTests: XCTestCase {
    /// Reads as a view drawn from inside the next notice does, and again after the change when it was told of one.
    @MainActor private final class ViewDrawnInsideANotice<Value: Sendable> {
        private let read: @MainActor @Sendable () -> Value
        private(set) var valuesDrawn: [Value] = []
        private var needsDrawing = false

        init(reading read: @escaping @MainActor @Sendable () -> Value) {
            self.read = read
            withObservationTracking { _ = read() } onChange: { MainActor.assumeIsolated { self.draw() } }
        }

        private func draw() {
            needsDrawing = false
            let value = withObservationTracking(read) { MainActor.assumeIsolated { self.needsDrawing = true } }
            valuesDrawn.append(value)
        }

        /// The next update draws the view when it was told of a change since it was drawn.
        func nextUpdate() { if needsDrawing { draw() } }
    }

    private func entry(_ path: String, isDirectory: Bool = false) throws -> VaultEntry {
        VaultEntry(path: try VaultPath(path), isDirectory: isDirectory, size: 0, modified: .distantPast)
    }

    func testAViewThatFirstReadsTheRowsInsideTheirNoticeIsToldOfTheNewOnes() throws {
        let contents = FileTreeContents(clock: LiveApplicationClock())
        let folder = try VaultPath("Folder")
        contents.apply(rootEntries: [try entry("Folder", isDirectory: true)], expandedFolders: [folder])
        let view = ViewDrawnInsideANotice { contents.rows.map(\.id) }

        contents.setChildren([try entry("Folder/A.md")], of: folder)
        view.nextUpdate()

        XCTAssertEqual(view.valuesDrawn, [["Folder"], ["Folder", "Folder/A.md"]],
                       "It draws the rows the list still shows, then the new ones in the update the list draws them in.")
    }

    func testAFolderRowFirstDrawnInsideTheNoticeOfItsOpeningIsOpen() throws {
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        let folder = try VaultPath("Folder")
        let row = ViewDrawnInsideANotice { workspace.expandedFolders.contains(folder) }

        workspace.expandedFolders.insert(folder)

        // Open from its first drawing: a list's row told only afterwards was drawn open but still listed nothing.
        XCTAssertEqual(row.valuesDrawn, [true])
    }

    func testASidebarFirstDrawnInsideTheNoticeOfARevealHearsOfItAfterwards() throws {
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        let note = try VaultPath("Folder/Note.md")
        let sidebar = ViewDrawnInsideANotice { workspace.fileRevealRequest?.path }

        workspace.revealInSidebar(note)
        sidebar.nextUpdate()

        XCTAssertEqual(sidebar.valuesDrawn, [nil, note], "Not before the root view, which shows a hidden sidebar for it.")
    }
}
