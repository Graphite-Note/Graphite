/**
 * File: PDFAddPageMenuHostedTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: Add Page in the bar of a PDF on the iPad: the papers for a page after this one, the submenu with those for
 *              a page before it, the import, and that a paper chosen there adds its page.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI

@MainActor
final class PDFAddPageMenuHostedTests: XCTestCase {
    private let menuReader = MoreMenuReader()

    func testAddPageListsThePapersAfterAndBeforeThisPageAndAddsOne() async throws {
        let location = try makeHostedBlankNotebook(named: "AddPageMenu", pageCount: 2)
        addTeardownBlock { try? FileManager.default.removeItem(at: location) } // A file left in the temporary folder harms nothing.
        let session = try await PDFSession.open(location)
        let controller = UIHostingController(rootView: NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) })
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = controller
        window.makeKeyAndVisible()
        addTeardownBlock { window.isHidden = true; window.rootViewController = nil }

        var entries: [(path: [String], action: UIAction)] = []
        try await waitUntil("Add Page is in the bar with its entries") {
            entries = self.menuReader.entries(ofBarButton: "Add Page", in: controller)
            return !entries.isEmpty
        }
        let papers = PaperTemplate.allCases.map(\.title)
        func titles(under group: String) -> [String] { entries.filter { entry in entry.path.last == group }.map(\.action.title) }
        XCTAssertEqual(Array(titles(under: "After This Page").prefix(papers.count)), papers)
        XCTAssertEqual(Array(titles(under: "Before This Page").prefix(papers.count)), papers)
        XCTAssertTrue(entries.contains { entry in entry.action.title == "Import Pages from PDF…" })

        let firstPaper = try XCTUnwrap(entries.first { entry in entry.path.last == "After This Page" && entry.action.title == papers.first })
        firstPaper.action.performWithSender(nil, target: nil)
        try await waitUntil("the page is added") { session.pageCount == 3 }
    }
}
#endif
