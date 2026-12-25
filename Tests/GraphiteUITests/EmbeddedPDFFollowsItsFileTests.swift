/**
 * File: EmbeddedPDFFollowsItsFileTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: A PDF embedded in a note shows what was marked in it elsewhere: in its own tab, and by another program while
 *              the note is read.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

#if os(macOS)
import AppKit
import PDFKit
import SwiftUI
import XCTest
import GraphiteApple
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor @Observable
private final class ReadNoteConfiguration {
    var configuration = ReadingConfiguration()
}

@MainActor @Observable
private final class ShownEmbed {
    var isShown = true
}

private struct EmbedHost: View {
    let location: URL
    let embed: ShownEmbed

    var body: some View {
        if embed.isShown { EmbeddedPDFViewer(location: location, height: 300, openInPane: { _ in }) }
    }
}

private struct ReadNoteHost: View {
    let vault: URL
    let index: VaultIndex
    let note: ReadNoteConfiguration
    let sessions: EmbeddedPDFSessions
    let path: VaultPath

    var body: some View {
        MarkdownPreview(source: "![[Slides.pdf]]\n", path: path, root: vault, index: index, configuration: note.configuration,
                        headingScrollRequest: .constant(nil), handledScrollToken: .constant(nil),
                        navigate: { _, _ in }, openPDF: { _, _ in }, updateProperties: nil)
            .environment(\.embeddedPDFSessions, sessions)
            .frame(width: 700, height: 700)
    }
}

/// An embedded PDF stayed as it was when the note opened: Graphite's own saves were told to nobody, and the reading view did
/// not pass on that the file had changed.
@MainActor
final class EmbeddedPDFFollowsItsFileTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()
    private let slides = "Slides.pdf"
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        for window in windows { window.close() }
        windows = []
        testBed.tearDown()
    }

    private func show(_ view: some View) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false // Swift owns it.
        window.contentView = NSHostingView(rootView: view)
        window.showInvisibly()
        windows.append(window)
    }

    private func vaultWithSlides() throws -> (vault: URL, location: URL) {
        let vault = try testBed.makeVault(files: ["Note.md": "![[Slides.pdf]]\n"])
        let location = vault.appendingPathComponent(slides)
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 2).write(to: location)
        return (vault, location)
    }

    private func kindsOfMarks(in session: PDFSession?) -> [String?] {
        (session?.document.page(at: 0)?.annotations ?? []).map(\.type)
    }

    func testEmbedsShowWhatWasMarkedInTheTabOfThePDF() async throws {
        let (vault, location) = try vaultWithSlides()
        // The folder's own report, half a second later, never comes, as none comes for Graphite's own saves.
        let workspace = try testBed.isolatedDevice().makeWorkspace(clock: ManualClock())
        try await workspace.openFolderAsVault(vault)
        try await testBed.open(slides, in: workspace)
        let tab = try XCTUnwrap(workspace.pdfSession), sessions = workspace.embeddedPDFSessions
        show(VStack {
            EmbeddedPDFViewer(location: location, height: 300, openInPane: { _ in })
            EmbeddedPDFViewer(location: location, height: 300, openInPane: { _ in })
        }.environment(\.embeddedPDFSessions, sessions))
        func embeds() -> [PDFSession] { sessions.sessions(inside: nil).filter { session in session !== tab } }
        try await waitUntil("both embeds are shown") { embeds().count == 2 && embeds().allSatisfy { embed in embed.pdfView != nil } }

        try tab.apply(.addMarkup(page: 0, markup: PDFMarkup(name: UUID().uuidString, kind: .highlight, color: .yellow,
                                                            lineBounds: [CGRect(x: 40, y: 300, width: 100, height: 14)])))
        try await tab.save()

        try await waitUntil("both embeds show the highlight") { embeds().allSatisfy { embed in self.kindsOfMarks(in: embed) == ["Highlight"] } }
        XCTAssertTrue(workspace.pdfSession === tab, "The tab has what it saved and is not read again.")
        XCTAssertFalse(embeds().contains { embed in embed.hasExternalConflict || embed.hasUnsavedChanges })
    }

    func testAnEmbedInANoteThatIsReadShowsWhatAnotherProgramMarked() async throws {
        let (vault, location) = try vaultWithSlides()
        let index = try VaultIndex(databaseURL: vault.appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: vault)
        let sessions = EmbeddedPDFSessions(), note = ReadNoteConfiguration()
        show(ReadNoteHost(vault: vault, index: index, note: note, sessions: sessions, path: try VaultPath("Note.md")))
        try await waitUntil("the PDF is shown") { sessions.sessions(inside: nil).first?.pdfView != nil }

        let document = try XCTUnwrap(PDFDocument(url: location))
        let square = PDFAnnotation(bounds: CGRect(x: 100, y: 100, width: 50, height: 50), forType: .square, withProperties: nil)
        try XCTUnwrap(document.page(at: 0)).addAnnotation(square)
        XCTAssertTrue(document.write(to: location))
        note.configuration.embeddedFileChangeCounts = EmbeddedFileChangeCounts(changeCountsByName: [EmbeddedFileChanges.key(forName: slides): 1])

        try await waitUntil("the other program's mark is shown") { self.kindsOfMarks(in: sessions.sessions(inside: nil).first) == ["Square"] }
    }

    func testAnEmbedThatIsGoneLetsGoOfItsPDF() async throws {
        let location = try vaultWithSlides().location, sessions = EmbeddedPDFSessions(), embed = ShownEmbed()
        show(EmbedHost(location: location, embed: embed).environment(\.embeddedPDFSessions, sessions))
        try await waitUntil("the PDF is shown") { sessions.sessions(inside: nil).first?.pdfView != nil }
        weak let session = sessions.sessions(inside: nil).first
        XCTAssertNotNil(session?.lookAtFile)

        embed.isShown = false
        try await waitUntil("the PDF is let go") { session == nil }
    }

    func testAnEmbedOfAClosedWindowLetsGoOfItsPDF() async throws {
        let location = try vaultWithSlides().location, sessions = EmbeddedPDFSessions()
        show(EmbedHost(location: location, embed: ShownEmbed()).environment(\.embeddedPDFSessions, sessions))
        try await waitUntil("the PDF is shown") { sessions.sessions(inside: nil).first?.pdfView != nil }
        weak let session = sessions.sessions(inside: nil).first
        XCTAssertNotNil(session?.lookAtFile)

        let window = windows.removeLast()
        window.close()
        window.contentView = nil
        try await waitUntil("the PDF is let go") { session == nil }
    }
}
#endif
