/**
 * File: PDFExportCancelledMacTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: Pages exported from a PDF are let go of when the save panel is cancelled.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit
import ObjectiveC
import PDFKit
import SwiftUI
import XCTest
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class PDFExportCancelledMacTests: XCTestCase {
    private var cancelledPanelCount = 0

    /// Answers a save panel over a window as Cancel does, without showing it.
    private func cancelSavePanels() throws {
        let showsPanel = try XCTUnwrap(class_getInstanceMethod(NSSavePanel.self, #selector(NSSavePanel.beginSheetModal(for:completionHandler:))))
        let cancels: @convention(block) (NSSavePanel, NSWindow, @escaping @Sendable (Int) -> Void) -> Void = { [weak self] _, _, answer in
            self?.cancelledPanelCount += 1
            // Later, as the panel does: SwiftUI is still presenting it.
            RunLoop.main.perform { answer(NSApplication.ModalResponse.cancel.rawValue) }
        }
        let systemsPanel = method_setImplementation(showsPanel, imp_implementationWithBlock(cancels))
        addTeardownBlock { @MainActor in method_setImplementation(showsPanel, systemsPanel) }
    }

    func testCancellingTheSavePanelLetsGoOfTheExportedPages() async throws {
        try cancelSavePanels()
        let document = PDFDocument()
        document.insert(PDFPage(), at: 0)
        let location = try TemporaryVault.make(prefix: "PDFExportCancelled", for: self).location(of: "Lecture.pdf")
        XCTAssertTrue(document.write(to: location))
        let commands = PDFPageCommands(session: try await PDFSession.open(location))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = NSHostingView(rootView: Color.clear.modifier(PDFPageCommandDialogs(commands: commands)))
        window.showInvisibly()
        window.contentView?.layoutSubtreeIfNeeded()

        commands.export(pages: [0])

        try await waitUntil("the panel is asked for and cancelled", timeoutSeconds: 20) {
            window.contentView?.layoutSubtreeIfNeeded()
            return cancelledPanelCount == 1 && !commands.isExporting
        }
        XCTAssertNil(commands.exportDocument, "The pages would stay in memory until the PDF closes.")
    }
}
#endif
