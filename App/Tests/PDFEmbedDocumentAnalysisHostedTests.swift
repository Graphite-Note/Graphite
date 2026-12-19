/**
 * File: PDFEmbedDocumentAnalysisHostedTests.swift
 * -----------------------------------------------
 * Layer: Tests
 * Description: A PDF embedded in a note is shown without PDFKit's page analysis (HUNT-366); the PDF opened in its own
 *              tab has it only when it is a scan or Settings asks for it in every PDF.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 19/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import PDFKit
import GraphiteApple
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI

/// HUNT-366: the iPhone froze for good during the release pass's embeds part, with dozens of PDFKit's page analyses
/// (Vision's text and form recognition, one per page of every embedded PDF view on screen) waiting on each other and on
/// a layer the main thread was committing. Embedded PDF views now leave the analysis off (`PDFViewDocumentAnalysis`).
@MainActor
final class PDFEmbedDocumentAnalysisHostedTests: XCTestCase {
    func testAnEmbeddedPDFIsNotAnalysedAndATypedPDFInItsOwnTabOnlyWhenSettingsAsks() async throws {
        let directory = try TemporaryVault.make(prefix: "PDFEmbedAnalysis", for: self).root
        try Self.threePagePDF().write(to: directory.appendingPathComponent("Slides.pdf"))
        try Data("# Week 1\n\n![[Slides.pdf]]\n\nThe end.\n".utf8).write(to: directory.appendingPathComponent("Week 1.md"))
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: directory)
        workspace.store = VaultStore(root: directory)
        // The reading view shows a note only with the vault's index.
        let index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        workspace.index = index
        _ = try await index.reconcile(root: directory)
        await workspace.open(try VaultPath("Week 1.md"), placement: .currentTab)
        let session = try XCTUnwrap(workspace.markdownSession)
        let preferences = try IsolatedDeviceState.make(prefix: "PDFEmbedAnalysis", for: self).preferences
        let window = try show(workspace, preferences: preferences)
        defer { window.isHidden = true; window.rootViewController = nil }

        for viewMode in [NoteViewMode.livePreview, .reading] {
            session.viewMode = viewMode
            var embeddedViews: [PDFView] = []
            try await waitUntil("the note shows its PDF in \(viewMode)") {
                window.layoutIfNeeded()
                embeddedViews = Self.descendants(of: window, matching: PDFView.self).filter { view in view.document != nil }
                return !embeddedViews.isEmpty
            }
            for view in embeddedViews {
                XCTAssertEqual(PDFViewDocumentAnalysis.isOn(in: view), false, "\(viewMode): the embedded PDF view does not analyse its pages")
            }
        }

        await workspace.open(try VaultPath("Slides.pdf"), placement: .currentTab)
        let pdfSession = try XCTUnwrap(workspace.pdfSession)
        try await waitUntil("the PDF's own tab shows it") {
            window.layoutIfNeeded()
            return pdfSession.pdfView != nil
        }
        let tabView = try XCTUnwrap(pdfSession.pdfView as? GraphitePDFDisplayView)
        let pageAnalysis = try XCTUnwrap(tabView.annotationCoordinator?.pageAnalysis)
        await pageAnalysis.waitForTextLayerCheck()
        XCTAssertEqual(pageAnalysis.documentHasTextLayer, true)
        XCTAssertEqual(PDFViewDocumentAnalysis.isOn(in: tabView), false, "A PDF with its own text is not analysed in its tab")

        // Settings › General › Live Text in Every PDF reaches the open tab, and turned off again, leaves it.
        preferences.set(true, forKey: PDFPageAnalysisPreference.key)
        try await waitUntil("the open tab analyses its pages") {
            window.layoutIfNeeded()
            return PDFViewDocumentAnalysis.isOn(in: tabView) == true
        }
        preferences.removeObject(forKey: PDFPageAnalysisPreference.key)
        try await waitUntil("the open tab stops analysing its pages") {
            window.layoutIfNeeded()
            return PDFViewDocumentAnalysis.isOn(in: tabView) == false
        }
    }

    /// A scan has no text of its own: its tab keeps the analysis that makes the text of its pictures selectable.
    func testAScannedPDFInItsOwnTabIsAnalysed() async throws {
        let directory = try TemporaryVault.make(prefix: "PDFScanAnalysis", for: self).root
        try Self.scannedPDF().write(to: directory.appendingPathComponent("Scan.pdf"))
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: directory)
        workspace.store = VaultStore(root: directory)
        await workspace.open(try VaultPath("Scan.pdf"), placement: .currentTab)
        let pdfSession = try XCTUnwrap(workspace.pdfSession)
        let window = try show(workspace, preferences: try IsolatedDeviceState.make(prefix: "PDFScanAnalysis", for: self).preferences)
        defer { window.isHidden = true; window.rootViewController = nil }
        try await waitUntil("the scan's tab shows it") {
            window.layoutIfNeeded()
            return pdfSession.pdfView != nil
        }
        let tabView = try XCTUnwrap(pdfSession.pdfView)
        try await waitUntil("the scan's tab analyses its pages") { PDFViewDocumentAnalysis.isOn(in: tabView) == true }
    }

    /// Shows the workspace with `preferences` as the settings its views read (`@AppStorage`).
    private func show(_ workspace: WorkspaceModel, preferences: UserDefaults) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = UIHostingController(rootView: AnyView(NavigationStack {
            WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
        }.defaultAppStorage(preferences)))
        window.makeKeyAndVisible()
        return window
    }

    private static func threePagePDF() -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { context in
            for pageNumber in 1...3 {
                context.beginPage()
                ("Page \(pageNumber)" as NSString).draw(at: CGPoint(x: 72, y: 72), withAttributes: [.font: UIFont.systemFont(ofSize: 36)])
            }
        }
    }

    /// Pages that are only pictures, as a scanner without text recognition makes.
    private static func scannedPDF() -> Data {
        let pagePicture = UIGraphicsImageRenderer(size: CGSize(width: 60, height: 80)).image { context in
            UIColor(white: 0.9, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 60, height: 80))
            UIColor(white: 0.2, alpha: 1).setFill()
            for row in 0..<10 { context.fill(CGRect(x: 8, y: 8 + row * 7, width: 44, height: 2)) }
        }
        return UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { context in
            for _ in 1...3 {
                context.beginPage()
                pagePicture.draw(in: CGRect(x: 0, y: 0, width: 595, height: 842))
            }
        }
    }

    private static func descendants<Found: UIView>(of parent: UIView, matching type: Found.Type) -> [Found] {
        parent.subviews.flatMap { child in ((child as? Found).map { [$0] } ?? []) + descendants(of: child, matching: type) }
    }
}
#endif
