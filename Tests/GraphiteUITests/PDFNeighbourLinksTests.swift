/**
 * File: PDFNeighbourLinksTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: Links on a PDF's pages to files beside the PDF open them in Graphite, each way a PDF writes such a link,
 *              at the page and place they name, from a tab and from a note the PDF is embedded in; a file outside the vault
 *              is never handed to the system; and web addresses written without a scheme are completed.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import XCTest
import PDFKit
@testable import GraphiteApple
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class PDFNeighbourLinksTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws {
        testBed.tearDown()
    }

    /// One page with a link for each of `actions`, written by hand: Core Graphics writes no link to another file.
    private static func pdf(linkingWith actions: [String]) -> Data {
        let links = actions.indices.map { index in "\(4 + index) 0 R" }.joined(separator: " ")
        return file(["<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Count 1 /Kids [3 0 R] >>",
                     "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 600] /Annots [\(links)] >>"]
            + actions.enumerated().map { index, action in
                "<< /Type /Annot /Subtype /Link /Rect [60 \(560 - index * 30) 200 \(580 - index * 30)] /A << \(action) >> >>"
            })
    }

    /// Three pages and the names LaTeX gives places in them, in the tree of names and in the older dictionary.
    private static let pdfWithNamedPlaces = file([
        "<< /Type /Catalog /Pages 2 0 R /Dests << /Early [4 0 R /FitH 250] >> /Names << /Dests << /Kids [6 0 R] >> >> >>",
        "<< /Type /Pages /Count 3 /Kids [3 0 R 4 0 R 5 0 R] >>",
        "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 600] >>", "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 600] >>",
        "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 600] >>",
        "<< /Limits [(section.1) (section.2)] /Names [(section.1) [3 0 R /Fit] (section.2) << /D [5 0 R /XYZ 72 400 null] >>] >>",
    ])

    private static func file(_ objects: [String]) -> Data {
        var text = "%PDF-1.7\n", offsets: [Int] = []
        for (index, object) in objects.enumerated() {
            offsets.append(text.utf8.count)
            text += "\(index + 1) 0 obj\n\(object)\nendobj\n"
        }
        let tableOffset = text.utf8.count
        text += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
        for offset in offsets { text += String(format: "%010d 00000 n \n", offset) }
        text += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(tableOffset)\n%%EOF\n"
        return Data(text.utf8)
    }

    func testLinksToFilesBesideThePDFOpenThem() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Course/Notes.md": "# Notes\n", "Sheet 2.pdf.md": "Not this one\n"])
        let actions = ["/S /Launch /F (Sheet 2.pdf)", "/S /GoToR /F (Sheet 2.pdf) /D [0 /Fit]", "/S /URI /URI (Sheet%202.pdf#page=1)",
                       "/S /URI /URI (Notes.md)", "/S /Launch /F (../Overview.pdf)"]
        try Self.pdf(linkingWith: actions).write(to: vault.appendingPathComponent("Course/Index.pdf"))
        try Self.pdf(linkingWith: []).write(to: vault.appendingPathComponent("Course/Sheet 2.pdf"))
        try Self.pdf(linkingWith: []).write(to: vault.appendingPathComponent("Overview.pdf"))
        let index = try VaultPath("Course/Index.pdf")
        let tabID = try await testBed.open("Course/Index.pdf", in: workspace)
        let session = try XCTUnwrap(workspace.document(for: tabID).pdfSession)
        let addresses = try addressesClicked(in: session.document)
        XCTAssertEqual(addresses, ["Sheet%202.pdf", "Sheet%202.pdf#page=1", "Sheet%202.pdf#page=1", "Notes.md", "../Overview.pdf"])

        for (address, expectedPath) in zip(addresses, ["Course/Sheet 2.pdf", "Course/Sheet 2.pdf", "Course/Sheet 2.pdf", "Course/Notes.md", "Overview.pdf"]) {
            await workspace.openNeighbour(at: address, ofPDF: index)
            XCTAssertNil(workspace.errorMessage, address)
            XCTAssertTrue(workspace.layout.allTabs.contains { tab in tab.path?.rawValue == expectedPath }, "\(address) opens \(expectedPath)")
            XCTAssertEqual(workspace.layout.tab(withID: tabID)?.path, index, "The PDF keeps its own tab.")
        }
    }

    /// A PDF read from a file, whose folder PDFKit completes the links with.
    private func document(linkingWith actions: [String]) throws -> PDFDocument {
        let location = try TemporaryVault.make(prefix: "PDFNeighbourLinks", for: self).location(of: "Index.pdf")
        try Self.pdf(linkingWith: actions).write(to: location)
        return try XCTUnwrap(PDFDocument(url: location))
    }

    /// The addresses handed over as each link of the first page is followed.
    private func addressesClicked(in document: PDFDocument) throws -> [String] {
        var addresses: [String] = []
        let clicks = PDFLinkClicks()
        clicks.sectionLinks = PDFSectionLinkActions(vaultRoot: nil, prepare: { _ in throw CancellationError() }, currentDigest: { _ in nil },
                                                    open: { _ in }, openAddress: { _ in }, openNeighbour: { address in addresses.append(address) })
        let view = PDFView(frame: CGRect(x: 0, y: 0, width: 400, height: 600))
        view.document = document
        view.layoutDocumentView()
        view.delegate = clicks
        for annotation in try XCTUnwrap(document.page(at: 0)).annotations { view.perform(try XCTUnwrap(annotation.action)) }
        return addresses
    }

    func testALinkToAPlaceInAnotherPDFKeepsItsPageAndItsPlace() throws {
        let actions = ["/S /GoToR /F (Sheet 2.pdf) /D [4 /XYZ 72 300 0]", "/S /GoToR /F (Sheet 2.pdf) /D [2 /Fit]", "/S /GoToR /F (Sheet 2.pdf) /D (section.2)",
                       "/S /GoToR /F (C# 100%.pdf) /D [0 /FitH 80.5]", "/S /GoToR /F << /F (Ubung.pdf) /UF <FEFF00DC00620075006E0067002E007000640066> >> /D /Early",
                       "/S /Launch /F (\\334bung.pdf)"]
        let document = try document(linkingWith: actions)
        XCTAssertEqual(try addressesClicked(in: document),
                       ["Sheet%202.pdf#page=5&offset=72.0,300.0,0", "Sheet%202.pdf#page=3", "Sheet%202.pdf#nameddest=section%2E2",
                        "C%23%20100%25.pdf#page=1&offset=0.0,80.5,0", "%C3%9Cbung.pdf#nameddest=Early", "%C3%9Cbung.pdf"])
    }

    func testAPlaceIsFoundByItsNameInTheOtherPDF() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Course/Notes.md": "# Notes\n"])
        let location = vault.appendingPathComponent("Course/Paper.pdf")
        try Self.pdfWithNamedPlaces.write(to: location)

        XCTAssertEqual(PDFLinkedFile.fragment(ofPlaceNamed: "section.2", inFileAt: location), "page=3&offset=72.0,400.0,0")
        XCTAssertEqual(PDFLinkedFile.fragment(ofPlaceNamed: "section.1", inFileAt: location), "page=1")
        XCTAssertEqual(PDFLinkedFile.fragment(ofPlaceNamed: "Early", inFileAt: location), "page=2&offset=0.0,250.0,0")
        XCTAssertNil(PDFLinkedFile.fragment(ofPlaceNamed: "gone", inFileAt: location))
        XCTAssertNil(PDFLinkedFile.placeName(inFragment: "page=3"))

        for address in ["Paper.pdf#nameddest=section%2E2", "Paper.pdf#section.2"] {
            await workspace.openNeighbour(at: address, ofPDF: try VaultPath("Course/Index.pdf"))
            let tab = try XCTUnwrap(workspace.layout.allTabs.first { tab in tab.path?.rawValue == "Course/Paper.pdf" })
            let document = workspace.document(for: tab.id)
            XCTAssertEqual(document.pdfPageIndex, 2, address)
            document.pdfSession?.go(to: 0, in: document.pdfViewer)
        }
        await workspace.openNeighbour(at: "Paper.pdf#gone", ofPDF: try VaultPath("Course/Index.pdf"))
        XCTAssertNil(workspace.errorMessage, "A name that is gone leaves the PDF as it opens.")
    }

    /// HUNT-1485: a damaged tree of names whose branches name each other many times is given up after as many branches as names
    /// are looked at.
    func testADamagedListOfNamedPlacesIsReadOnlyAsFarAsItsLimit() throws {
        let ownBranches = Array(repeating: "4 0 R", count: 400).joined(separator: " "), missingBranches = Array(repeating: "null", count: 400).joined(separator: " ")
        for branches in [ownBranches, ownBranches + " " + missingBranches, "5 0 R " + ownBranches] {
            let data = Self.file(["<< /Type /Catalog /Pages 2 0 R /Names << /Dests 4 0 R >> >>", "<< /Type /Pages /Count 1 /Kids [3 0 R] >>",
                                  "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 600] >>", "<< /Kids [\(branches)] >>",
                                  "<< /Names [(section.1) [3 0 R /Fit]] >>"])
            let document = try XCTUnwrap(CGPDFDocument(try XCTUnwrap(CGDataProvider(data: data as CFData))))
            var names: CGPDFDictionaryRef?, root: CGPDFDictionaryRef?
            XCTAssertTrue(CGPDFDictionaryGetDictionary(try XCTUnwrap(document.catalog), "Names", &names))
            XCTAssertTrue(CGPDFDictionaryGetDictionary(try XCTUnwrap(names), "Dests", &root))
            let search = PDFLinkedFile.search(forPlaceNamed: "gone", inTreeFrom: try XCTUnwrap(root), maximumNameCount: 1_000)
            XCTAssertNil(search.place)
            XCTAssertEqual(search.readBranchCount, 1_000, "Each of the 1,000 names looked at would add 400 branches or more.")
        }
    }

    func testAFileOutsideTheVaultIsNotOpenedByTheSystem() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Course/Notes.md": "# Notes\n"])
        let index = try VaultPath("Course/Index.pdf")
        // An app that is not there: were the address handed to the system after all, nothing would start.
        let document = try document(linkingWith: ["/S /URI /URI (file:///nowhere/Harmful.app)"])
        XCTAssertEqual(try addressesClicked(in: document), ["file:///nowhere/Harmful.app"], "Graphite takes the address, not the system.")

        await workspace.openNeighbour(at: "file:///nowhere/Harmful.app", ofPDF: index)
        XCTAssertEqual(workspace.errorMessage, "“/nowhere/Harmful.app”, which “Index.pdf” links to, is not in this vault.")
        for address in ["../../Outside.pdf", "%2E%2E/%2E%2E/Outside.pdf", "/etc/hosts"] {
            workspace.errorMessage = nil
            await workspace.openNeighbour(at: address, ofPDF: index)
            XCTAssertNotNil(workspace.errorMessage, address)
        }

        workspace.errorMessage = nil
        await workspace.openNeighbour(at: vault.appendingPathComponent("Course/Notes.md").absoluteString, ofPDF: index)
        XCTAssertNil(workspace.errorMessage)
        XCTAssertTrue(workspace.layout.allTabs.contains { tab in tab.path?.rawValue == "Course/Notes.md" }, "One in the vault opens, by its whole path too.")
    }

    func testALinkOfAPDFEmbeddedInANoteOpensTheFileToo() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Course/Notes.md": "![[Index.pdf]]\n"])
        let location = vault.appendingPathComponent("Course/Index.pdf")
        try Self.pdf(linkingWith: ["/S /GoToR /F (Paper.pdf) /D [1 /Fit]"]).write(to: location)
        try Self.pdfWithNamedPlaces.write(to: vault.appendingPathComponent("Course/Paper.pdf"))
        let session = try await workspace.embeddedPDFSessions.openSession(at: location)
        // The view's delegate, as `GraphitePDFView` makes it for an embed, which has no pane's actions.
        let clicks = PDFLinkClicks(session: session)

        clicks.pdfViewWillClick(onLink: PDFView(), with: try XCTUnwrap(URL(string: "Paper.pdf#page=2")))

        try await waitUntil("The other PDF opens.") { workspace.layout.allTabs.contains { tab in tab.path?.rawValue == "Course/Paper.pdf" } }
    }

    func testALinkToAFileThatIsNotThereSaysSoAndMakesNoNote() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Other.pdf.md": "At the vault's root\n"])
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("Course"), withIntermediateDirectories: true)

        await workspace.openNeighbour(at: "Other.pdf", ofPDF: try VaultPath("Course/Index.pdf"))

        XCTAssertEqual(workspace.errorMessage, "“Other.pdf”, which “Index.pdf” links to, is not in this vault.")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: vault.appendingPathComponent("Course").path), [])
    }

    func testAWebAddressWithoutItsSchemeIsCompletedAndOthersAreLeft() throws {
        let addresses = ["www.example.org/a?b=1": "http://www.example.org/a?b=1", "WWW.example.org": "http://WWW.example.org",
                         "https://www.example.org": "https://www.example.org", "mailto:someone@example.org": "mailto:someone@example.org"]
        for (written, expected) in addresses {
            let url = try XCTUnwrap(URL(string: written))
            XCTAssertEqual(PDFLinkClicks.completeWebAddress(url).absoluteString, expected)
            XCTAssertNil(PDFLinkClicks.addressOfFile(url, of: nil), written)
        }
    }
}
#endif
