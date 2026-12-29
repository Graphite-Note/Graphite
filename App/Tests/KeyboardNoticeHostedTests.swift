/**
 * File: KeyboardNoticeHostedTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: Hosted tests of which focus makes the system's notice that the keyboard is coming up count: a note being
 *              typed in and the system's find bar over a note or a PDF, not a page nobody types on.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

#if os(iOS)
import PDFKit
import XCTest
@testable import GraphiteUI

@MainActor
final class KeyboardNoticeHostedTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
    }

    private func show(_ view: UIView) throws {
        let windowScene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let controller = UIViewController()
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        view.frame = controller.view.bounds
        controller.view.addSubview(view)
        self.window = window
    }

    func testANoteBeingTypedInCountsAndOneBeingReadDoesNot() throws {
        let textView = UITextView()
        textView.text = "A note"
        try show(textView)
        XCTAssertFalse(KeyboardNotice.isOfAKeyboardInUse, "Nothing has the focus.")
        XCTAssertTrue(textView.becomeFirstResponder())
        XCTAssertTrue(KeyboardNotice.isOfAKeyboardInUse)
        textView.isEditable = false
        XCTAssertFalse(KeyboardNotice.isOfAKeyboardInUse)
    }

    func testTheFindBarOverANoteCounts() async throws {
        let textView = UITextView()
        textView.text = "A note to find in"
        textView.isEditable = false
        textView.isFindInteractionEnabled = true
        try show(textView)
        let findInteraction = try XCTUnwrap(textView.findInteraction)
        findInteraction.presentFindNavigator(showingReplace: false)
        defer { findInteraction.dismissFindNavigator() }
        try await waitUntil("the find bar's field counts", timeoutSeconds: 10) { KeyboardNotice.isOfAKeyboardInUse }
    }

    /// PDFKit's view of the pages says it takes keys. Counted, it kept the phone's bottom bar away on iOS 26 after a PDF was
    /// opened from Find.
    func testAPageOfAPDFDoesNotCount() throws {
        let document = PDFDocument()
        document.insert(PDFPage(), at: 0)
        let view = PDFView()
        view.document = document
        try show(view)
        let pages = try XCTUnwrap(view.documentView)
        XCTAssertTrue(pages is any UIKeyInput, "The reason it is left out by name.")
        XCTAssertFalse(KeyboardNotice.takesText(pages))
        XCTAssertTrue(pages.becomeFirstResponder())
        XCTAssertFalse(KeyboardNotice.isOfAKeyboardInUse)
    }

    func testTheFindBarOverAPDFCounts() async throws {
        let document = PDFDocument()
        document.insert(PDFPage(), at: 0)
        let view = PDFView()
        view.document = document
        view.isFindInteractionEnabled = true
        try show(view)
        view.findInteraction.presentFindNavigator(showingReplace: false)
        defer { view.findInteraction.dismissFindNavigator() }
        try await waitUntil("the find bar's field counts", timeoutSeconds: 10) { KeyboardNotice.isOfAKeyboardInUse }
    }
}
#endif
