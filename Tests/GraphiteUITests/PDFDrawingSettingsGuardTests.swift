/**
 * File: PDFDrawingSettingsGuardTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: A PDF given to a view while its pages are drawn does not stop the app, and draws with that view's settings.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(macOS)
import PDFKit
import XCTest
@testable import GraphiteUI

/// Runs PDFKit's own document on the Mac, whose PDFKit keeps the two methods as the iPad's does. Without the guard,
/// `testSettingsReadWhileTheyAreReplacedDoNotStopTheApp` stops the test process with SIGSEGV, as PDFKit's drawing does.
@MainActor
final class PDFDrawingSettingsGuardTests: XCTestCase {
    private func makeDocument() -> PDFDocument {
        let document = PDFDocument()
        document.insert(PDFPage(), at: 0)
        return document
    }

    private func settings(of object: NSObject) -> AnyObject? {
        object.perform(PDFDrawingSettingsGuard.readingSelector)?.takeUnretainedValue()
    }

    func testTheGuardIsAroundThisPDFKitsDrawingSettings() {
        XCTAssertTrue(PDFDrawingSettingsGuard.install(), "PDFKit's document no longer has the two methods the guard uses.")
    }

    func testSettingsReadWhileTheyAreReplacedDoNotStopTheApp() throws {
        PDFDrawingSettingsGuard.install()
        let document = makeDocument()
        let views = [PDFView(), PDFView()]
        let settingsOfViews = try views.map { view in try XCTUnwrap(settings(of: view)) }
        // Reads as PDFKit's queues do for every page they draw; PDFKit's own reading is safe on any thread with the guard.
        nonisolated(unsafe) let documentRead = document
        let readingEnded = expectation(description: "The other thread has read the settings.")
        Thread.detachNewThread {
            for _ in 0..<300_000 { autoreleasepool { _ = documentRead.perform(PDFDrawingSettingsGuard.readingSelector) } }
            readingEnded.fulfill()
        }
        for replacement in 0..<300_000 {
            document.perform(PDFDrawingSettingsGuard.replacingSelector, with: settingsOfViews[replacement % 2])
        }
        wait(for: [readingEnded], timeout: 60)
        XCTAssertTrue(settings(of: document) === settingsOfViews[1])
        withExtendedLifetime(views) {}
    }

    func testAPDFDrawsWithTheSettingsOfTheViewItWasGivenToLast() {
        PDFDrawingSettingsGuard.install()
        let document = makeDocument()
        let leftView = PDFView()
        let rightView = PDFView()
        leftView.document = document
        XCTAssertTrue(settings(of: document) === settings(of: leftView))
        rightView.document = document
        XCTAssertTrue(settings(of: document) === settings(of: rightView))
        leftView.document = nil
        leftView.document = document
        XCTAssertTrue(settings(of: document) === settings(of: leftView))
    }
}
#endif
