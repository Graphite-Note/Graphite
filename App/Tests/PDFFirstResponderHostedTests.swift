/**
 * File: PDFFirstResponderHostedTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: A PDF in a note leaves the keyboard to the note as it comes on screen, and has the keys once it is tapped.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 26/12/2026
 */

#if os(iOS)
import XCTest
import PDFKit
import GraphiteApple
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class PDFFirstResponderHostedTests: XCTestCase {
    private static func slides() throws -> Data {
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .ruled), pageCount: 2)
    }

    private static func descendants<Match: UIView>(of view: UIView, matching type: Match.Type) -> [Match] {
        view.subviews.flatMap { child in ((child as? Match).map { match in [match] } ?? []) + descendants(of: child, matching: type) }
    }

    /// The PDF of a note, once its pages are on screen; the note is scrolled down to it.
    private func shownPDF(in hosted: HostedNoteEditor) async throws -> GraphitePDFDisplayView {
        var shown: GraphitePDFDisplayView?
        let editor = hosted.editor
        try await waitUntil("the note's PDF is on screen", timeoutSeconds: 10) {
            let lowestOffset = editor.contentSize.height + editor.adjustedContentInset.bottom - editor.bounds.height
            if shown == nil, editor.contentOffset.y < lowestOffset {
                editor.setContentOffset(CGPoint(x: editor.contentOffset.x, y: min(editor.contentOffset.y + 300, lowestOffset)), animated: false)
            }
            hosted.window.layoutIfNeeded()
            shown = Self.descendants(of: hosted.window, matching: GraphitePDFDisplayView.self).first { view in
                view.window != nil && view.documentView != nil && view.convert(view.bounds, to: hosted.window).intersects(hosted.window.bounds)
            }
            return shown != nil
        }
        return try XCTUnwrap(shown)
    }

    func testAPDFInANoteTakesTheKeysOnlyOnceItIsTapped() async throws {
        let hosted = try await HostedNoteEditor.open("# Week 1\n\n![[Slides.pdf]]\n\nThe end.\n", pictures: ["Slides.pdf": Self.slides()], for: self)
        let pdfView = try await shownPDF(in: hosted)
        try await expectThroughout(seconds: 0.5, "nothing has the keyboard") {
            hosted.window.layoutIfNeeded()
            return FileUndoKeyResponder.firstResponder(in: hosted.window) == nil
        }
        let shownPart = pdfView.convert(pdfView.bounds, to: hosted.window)
            .intersection(hosted.window.bounds.inset(by: hosted.editor.adjustedContentInset))
        XCTAssertFalse(shownPart.isEmpty, "Part of the PDF shows between the bars.")
        let place = CGPoint(x: shownPart.midX, y: shownPart.midY)
        await SynthesizedTouches(window: hosted.window).drag(from: place, to: place, steps: 2, holdSeconds: 0)
        try await waitUntil("the tapped PDF has the keys") { pdfView.documentView?.isFirstResponder == true }
        let zoomBefore = pdfView.scaleFactor
        let zoomIn = try XCTUnwrap(pdfView.keyCommands?.first { command in command.propertyList as? String == PDFKeyAction.zoomIn.rawValue })
        XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(zoomIn.action), to: nil, from: zoomIn, for: nil))
        XCTAssertGreaterThan(pdfView.scaleFactor, zoomBefore, "Command-+ reaches the tapped PDF.")
    }

    func testTypingGoesOnWhenAPDFFurtherDownComesOnScreen() async throws {
        let text = "# Week 1\n\n" + String(repeating: "A line of the note to type in.\n\n", count: 80) + "![[Slides.pdf]]\n\nThe end.\n"
        let hosted = try await HostedNoteEditor.open(text, pictures: ["Slides.pdf": Self.slides()], for: self)
        hosted.editor.selectedRange = NSRange(location: 14, length: 0)
        hosted.editor.beginEditing()
        XCTAssertTrue(hosted.editor.isFirstResponder)
        _ = try await shownPDF(in: hosted)
        try await expectThroughout(seconds: 0.5, "the note keeps the keyboard") {
            hosted.window.layoutIfNeeded()
            return hosted.editor.isFirstResponder
        }
    }
}
#endif
