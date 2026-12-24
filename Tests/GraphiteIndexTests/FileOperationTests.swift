import XCTest
@testable import GraphiteIndex
import GraphiteCore
import GraphiteTestSupport

final class FileOperationTests: XCTestCase {
    private var vault: URL!
    private var store: VaultStore!
    private var index: VaultIndex!
    private var operations: VaultFileOperations!

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "Vault", for: self).root
        for folder in ["Notes", "Other"] { try FileManager.default.createDirectory(at: vault.appendingPathComponent(folder), withIntermediateDirectories: true) }
        try write("Notes/Old name.md", "# Heading\n![](pic.png) [[Sibling]] [[./Sibling]]")
        try write("Notes/Sibling.md", "sibling")
        try write("Notes/pic.png", "not really a picture")
        try write("Notes/Linker.md", "[[Old name]] [[Old name#Heading|alias]] ![[Old name]] [x](Old%20name.md) [y](../Notes/Old%20name.md#Heading) [[Notes/Old name]] `[[Old name]]`")
        try write("Other/Deep.md", "[[Old name.md]] and [text](<../Notes/Old name.md>)\n\n| a | [[Old name\\|table alias]] |")
        try write("Other/Props.md", "---\nrelated: \"[[Old name]]\"\n---\nBody")
        store = VaultStore(root: vault)
        index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: vault)
        operations = VaultFileOperations(store: store, index: index)
    }

    private func write(_ relativePath: String, _ text: String) throws {
        try Data(text.utf8).write(to: vault.appendingPathComponent(relativePath))
    }

    private func read(_ relativePath: String) throws -> String {
        try String(contentsOf: vault.appendingPathComponent(relativePath), encoding: .utf8)
    }

    private func move(_ source: String, _ destination: String) async throws -> MoveReport {
        let plan = try await operations.linkUpdates(forMoving: VaultPath(source), to: VaultPath(destination))
        return try await operations.move(VaultPath(source), to: VaultPath(destination), applying: plan)
    }

    func testRenameRewritesEveryLinkInItsOwnStyle() async throws {
        let report = try await move("Notes/Old name.md", "Notes/New name.md")
        XCTAssertEqual(Set(report.updatedNotes.map(\.rawValue)), ["Notes/Linker.md", "Other/Deep.md", "Other/Props.md"])
        XCTAssertEqual(try read("Notes/Linker.md"),
                       "[[New name]] [[New name#Heading|alias]] ![[New name]] [x](New%20name.md) [y](New%20name.md#Heading) [[Notes/New name]] `[[Old name]]`")
        XCTAssertEqual(try read("Other/Deep.md"), "[[New name.md]] and [text](<../Notes/New name.md>)\n\n| a | [[New name\\|table alias]] |")
        XCTAssertEqual(try read("Other/Props.md"), "---\nrelated: \"[[New name]]\"\n---\nBody")
        XCTAssertEqual(try read("Notes/New name.md"), "# Heading\n![](pic.png) [[Sibling]] [[./Sibling]]", "Its own links still work from the same folder.")
    }

    func testMovingToAnotherFolderRewritesPathsAndTheNotesOwnRelativeLinks() async throws {
        _ = try await move("Notes/Old name.md", "Other/Old name.md")
        XCTAssertEqual(try read("Notes/Linker.md"),
                       "[[Old name]] [[Old name#Heading|alias]] ![[Old name]] [x](../Other/Old%20name.md) [y](../Other/Old%20name.md#Heading) [[Other/Old name]] `[[Old name]]`")
        XCTAssertEqual(try read("Other/Old name.md"), "# Heading\n![](../Notes/pic.png) [[Sibling]] [[../Notes/Sibling]]")
        XCTAssertEqual(try read("Other/Deep.md"), "[[Old name.md]] and [text](<Old name.md>)\n\n| a | [[Old name\\|table alias]] |")
    }

    func testRenamingAFolderMovesEveryLinkIntoIt() async throws {
        _ = try await move("Notes", "Lectures")
        XCTAssertEqual(try read("Lectures/Linker.md"),
                       "[[Old name]] [[Old name#Heading|alias]] ![[Old name]] [x](Old%20name.md) [y](Old%20name.md#Heading) [[Lectures/Old name]] `[[Old name]]`")
        XCTAssertEqual(try read("Other/Deep.md"), "[[Old name.md]] and [text](<../Lectures/Old name.md>)\n\n| a | [[Old name\\|table alias]] |")
    }

    func testANameThatBecomesAmbiguousGetsAPath() async throws {
        try write("Other/New name.md", "another note with the same name")
        _ = try await index.reconcile(root: vault)
        _ = try await move("Notes/Old name.md", "Notes/New name.md")
        XCTAssertTrue(try read("Notes/Linker.md").hasPrefix("[[Notes/New name]] [[Notes/New name#Heading|alias]]"))
    }

    func testANameThatDiffersFromAnotherFileOnlyByANonASCIICapitalGetsAPath() async throws {
        try write("Other/éclair.md", "another note whose name differs only in the case of É")
        _ = try await index.reconcile(root: vault)
        _ = try await move("Notes/Old name.md", "Notes/Éclair.md")
        XCTAssertTrue(try read("Notes/Linker.md").hasPrefix("[[Notes/Éclair]] [[Notes/Éclair#Heading|alias]]"))
    }

    /// `[[Topic]]` reached `Course/Topic.md`; a file given that name at the vault's root would take the link over.
    func testAFileTakingANameLinkedElsewhereDoesNotTakeTheLinks() async throws {
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("Course"), withIntermediateDirectories: true)
        try write("Course/Topic.md", "the topic")
        try write("Inbox.md", "a note to rename")
        try write("Other/Reader.md", "[[Topic]] [[Topic#Part|shown]] [[Sibling]]")
        _ = try await index.reconcile(root: vault)
        _ = try await move("Inbox.md", "Topic.md")
        XCTAssertEqual(try read("Other/Reader.md"), "[[Course/Topic]] [[Course/Topic#Part|shown]] [[Sibling]]")
        let target = try await index.resolve("Course/Topic", from: VaultPath("Other/Reader.md"))
        XCTAssertEqual(target.first?.rawValue, "Course/Topic.md")
    }

    /// A Markdown link beside the note, `[x](Old.md)`, is read from the vault's root first: with a file of the new name
    /// there, it names the whole path.
    func testALinkBesideTheNoteDoesNotReachAFileOfTheNewNameAtTheRoot() async throws {
        try write("Topic.md", "at the root")
        _ = try await index.reconcile(root: vault)
        _ = try await move("Notes/Old name.md", "Notes/Topic.md")
        _ = try await index.reconcile(root: vault)
        let written = try read("Notes/Linker.md")
        XCTAssertFalse(written.contains("[x](Topic.md)"), written)
        for link in try NoteLinkScanner.links(in: written) where link.target.contains("Topic") {
            let reached = try await index.resolve(link.target, from: VaultPath("Notes/Linker.md"), isWiki: link.isWiki)
            XCTAssertEqual(reached.first?.rawValue, "Notes/Topic.md", link.target)
        }
    }

    /// A vault set to paths from its root or relative to the note writes links that name one file whatever else has its
    /// name: a file taking that name changes none of them, whichever note they are in.
    func testLinksThatStillReachTheirNoteAreNotRewritten() async throws {
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("Course"), withIntermediateDirectories: true)
        try write("Course/Topic.md", "the topic")
        try write("Inbox.md", "a note to rename")
        let fromTheRoot = "[[Course/Topic]] [[Course/Topic#Part|shown]] ![[Course/Topic]] [text](Course/Topic.md)"
        let relative = "[[../Course/Topic]] [text](../Course/Topic.md#Part)"
        try write("Other/Root links.md", fromTheRoot)
        try write("Other/Relative links.md", relative)
        try write("Course/Neighbour.md", "[[Sibling]] and [[./Topic]]")
        _ = try await index.reconcile(root: vault)
        let report = try await move("Inbox.md", "Topic.md")
        XCTAssertEqual(try read("Other/Root links.md"), fromTheRoot)
        XCTAssertEqual(try read("Other/Relative links.md"), relative)
        XCTAssertEqual(try read("Course/Neighbour.md"), "[[Sibling]] and [[./Topic]]")
        XCTAssertEqual(report.updatedNotes, [], "No note needs a change.")
    }

    /// Renamed back, every link reaches the note it reached before.
    func testRenamingBackLeavesEveryLinkReachingItsNote() async throws {
        try write("Other/New name.md", "another note with the same name")
        try write("Other/Reader.md", "[[New name]] [[Old name#Heading|shown]]")
        _ = try await index.reconcile(root: vault)
        _ = try await move("Notes/Old name.md", "Notes/New name.md")
        _ = try await index.reconcile(root: vault)
        _ = try await move("Notes/New name.md", "Notes/Old name.md")
        _ = try await index.reconcile(root: vault)
        let reader = try VaultPath("Other/Reader.md")
        let reached = try await reachedFiles(of: try read("Other/Reader.md"), in: reader)
        XCTAssertEqual(reached, ["Other/New name.md", "Notes/Old name.md"])
        XCTAssertTrue(try read("Other/Reader.md").contains("#Heading|shown]]"), "The heading and the shown text stay.")
    }

    /// A folder moved to where one of its notes gets the path another note's link names.
    func testMovingAFolderKeepsLinksToNotesOfTheSameNameElsewhere() async throws {
        for folder in ["Drafts", "Archive/Drafts"] {
            try FileManager.default.createDirectory(at: vault.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        try write("Drafts/Sibling.md", "a draft with another note's name")
        try write("Other/Reader.md", "[[Notes/Sibling]] [[Drafts/Sibling|draft]] [d](../Drafts/Sibling.md)")
        _ = try await index.reconcile(root: vault)
        let reader = try VaultPath("Other/Reader.md")
        _ = try await move("Drafts", "Other/Drafts")
        _ = try await index.reconcile(root: vault)
        let reached = try await reachedFiles(of: try read("Other/Reader.md"), in: reader)
        XCTAssertEqual(reached, ["Notes/Sibling.md", "Other/Drafts/Sibling.md", "Other/Drafts/Sibling.md"])
    }

    /// Two notes have the alias `Nick`; the one moved beside the reader would be the closest and take the link over.
    func testANoteMovedCloserDoesNotTakeTheLinksOfAnotherNoteWithItsAlias() async throws {
        for folder in ["Course", "Far"] {
            try FileManager.default.createDirectory(at: vault.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        try write("Course/Long name.md", "---\naliases: [Nick]\n---\n")
        try write("Far/Away.md", "---\naliases: [Nick]\n---\n")
        try write("Course/Reader.md", "[[Nick]]")
        _ = try await index.reconcile(root: vault)
        _ = try await move("Far/Away.md", "Course/Away.md")
        _ = try await index.reconcile(root: vault)
        let reached = try await reachedFiles(of: try read("Course/Reader.md"), in: VaultPath("Course/Reader.md"))
        XCTAssertEqual(reached, ["Course/Long name.md"])
    }

    /// The index keeps a Markdown link's path decoded; the `#` of `Figure #2.png` then read as the start of a heading, so the
    /// link had no backlink and stayed as it was when the picture was renamed.
    func testAMarkdownLinkToAFileWithANumberSignIsFoundAndRenamed() async throws {
        try write("Notes/Figure #2.png", "not really a picture")
        try write("Notes/100% done.pdf", "not really a PDF")
        try write("Notes/Reader.md", "![](Figure%20%232.png) [report](100%25%20done.pdf)")
        _ = try await index.reconcile(root: vault)
        let reader = try VaultPath("Notes/Reader.md")
        let picture = try VaultPath("Notes/Figure #2.png")
        let backlinks = try await index.backlinks(to: picture)
        XCTAssertEqual(backlinks, [reader])
        let backlinksOfReport = try await index.backlinks(to: VaultPath("Notes/100% done.pdf"))
        XCTAssertEqual(backlinksOfReport, [reader])
        let graph = try await index.graphLinkResolver()
        XCTAssertEqual(graph.backlinkDestinations(ofTarget: "Figure #2.png", from: reader, isWiki: false), [picture.rawValue])
        _ = try await move("Notes/Figure #2.png", "Notes/Plot.png")
        XCTAssertEqual(try read("Notes/Reader.md"), "![](Plot.png) [report](100%25%20done.pdf)")
    }

    /// A Markdown link in a property, as a note's cover is written when its picture's name holds a `#`, was cut there.
    func testAMarkdownLinkInAPropertyToAFileWithANumberSignIsFoundAndRenamed() async throws {
        try write("Notes/Photo #3.png", "not really a picture")
        try write("Notes/Reader.md", "---\nbanner: \"![](Photo%20%233.png)\"\n---\n")
        _ = try await index.reconcile(root: vault)
        let linkingNotes = try await index.linkingNotes(to: VaultPath("Notes/Photo #3.png"))
        XCTAssertEqual(linkingNotes, [try VaultPath("Notes/Reader.md")])
        _ = try await move("Notes/Photo #3.png", "Notes/Photo #4.png")
        XCTAssertEqual(try read("Notes/Reader.md"), "---\nbanner: \"![](Photo%20%234.png)\"\n---\n")
    }

    /// `[[Report.pdf]]` is the PDF first: the note `Report.pdf.md` keeps its links only by the ending they are written with.
    func testANoteNamedAsAPDFAndThatPDFKeepTheirOwnLinks() async throws {
        try write("Notes/Report.pdf", "not really a PDF")
        try write("Notes/Draft.pdf", "not really a PDF")
        try write("Notes/Reader.md", "[[Old name]] [text](Old%20name.md) [[Report.pdf]]")
        _ = try await index.reconcile(root: vault)
        _ = try await move("Notes/Old name.md", "Notes/Report.pdf.md")
        _ = try await index.reconcile(root: vault)
        let reader = try VaultPath("Notes/Reader.md")
        let reached = try await reachedFiles(of: try read("Notes/Reader.md"), in: reader)
        XCTAssertEqual(reached, ["Notes/Report.pdf.md", "Notes/Report.pdf.md", "Notes/Report.pdf"])

        // Without that PDF the short name is the note's, until another PDF takes the name.
        try await store.move(VaultPath("Notes/Report.pdf"), to: VaultPath("Notes/Other.pdf"))
        try write("Notes/Reader.md", "[[Report.pdf]]")
        _ = try await index.reconcile(root: vault)
        _ = try await move("Notes/Draft.pdf", "Notes/Report.pdf")
        _ = try await index.reconcile(root: vault)
        let reachedAfter = try await reachedFiles(of: try read("Notes/Reader.md"), in: reader)
        XCTAssertEqual(reachedAfter, ["Notes/Report.pdf.md"])
    }

    /// No Wikilink can name the folder `C#`. A rename there that needed more than the note's name was refused; the links are
    /// written without that folder, or else as Markdown links.
    func testANoteInAFolderNoWikilinkCanNameIsRenamed() async throws {
        for folder in ["C#", "C#/Course", "Java"] {
            try FileManager.default.createDirectory(at: vault.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        try write("Other/Topic.md", "beside the reader")
        try write("C#/Draft.md", "# Part")
        try write("C#/Course/Sketch.md", "of the course")
        try write("C#/Beside.md", "[[Draft]] ![[Draft#Part]]")
        let reader = "---\nup: [[Draft]]\nlist:\n  - \"[[Draft|the draft]]\"\n---\n[[Draft#Part]] ![[Draft]] [[Sketch|shown]] [x](../C%23/Draft.md)\n\n| a | [[Draft\\|cell]] |\n"
        try write("Other/Reader.md", reader)
        _ = try await index.reconcile(root: vault)
        let plan = try await operations.linkUpdates(forMoving: VaultPath("C#/Draft.md"), to: VaultPath("C#/Topic.md"))
        XCTAssertFalse(plan.hasNameThatBreaksWikilinks)
        _ = try await operations.move(VaultPath("C#/Draft.md"), to: VaultPath("C#/Topic.md"), applying: plan)
        _ = try await index.reconcile(root: vault)
        try write("Java/Lab.md", "of Java")
        _ = try await index.reconcile(root: vault)
        _ = try await move("C#/Course/Sketch.md", "C#/Course/Lab.md")
        _ = try await index.reconcile(root: vault)

        XCTAssertEqual(try read("C#/Beside.md"), "[[Topic]] ![[Topic#Part]]")
        XCTAssertEqual(try read("Other/Reader.md"), """
            ---
            up: "[Topic](C%23/Topic.md)"
            list:
              - "[the draft](C%23/Topic.md)"
            ---
            [Topic > Part](C%23/Topic.md#Part) ![](C%23/Topic.md) [[Course/Lab|shown]] [x](../C%23/Topic.md)

            | a | [cell](C%23/Topic.md) |

            """)
        let reached = try await reachedFiles(of: try read("Other/Reader.md"), in: VaultPath("Other/Reader.md"))
        XCTAssertEqual(reached, Array(repeating: "C#/Topic.md", count: 4) + ["C#/Course/Lab.md"] + Array(repeating: "C#/Topic.md", count: 2))
        let reachedBeside = try await reachedFiles(of: try read("C#/Beside.md"), in: VaultPath("C#/Beside.md"))
        XCTAssertEqual(reachedBeside, ["C#/Topic.md", "C#/Topic.md"])
    }

    /// Regression: a Wikilink to a name with two backticks, or two links to a name with one, is read as code, so a rename to such
    /// a name lost the links. They are written as Markdown links.
    func testANoteRenamedToANameWithBackticksKeepsItsLinks() async throws {
        try write("Notes/Draft.md", "# Part")
        try write("Other/Reader.md", "[[Draft]] and [[Draft#Part|a part]], ![[Draft]]\n")
        let reader = try VaultPath("Other/Reader.md")
        _ = try await index.reconcile(root: vault)
        for (name, label) in [("It`s", "It\\`s"), ("The `map` call", "The \\`map\\` call")] {
            let reachedBefore = try await reachedFiles(of: read("Other/Reader.md"), in: reader)
            _ = try await move(XCTUnwrap(reachedBefore.first), "Notes/\(name).md")
            _ = try await index.reconcile(root: vault)
            let reached = try await reachedFiles(of: read("Other/Reader.md"), in: reader)
            XCTAssertEqual(reached, Array(repeating: "Notes/\(name).md", count: 3))
            if name == "It`s" { XCTAssertTrue(try read("Other/Reader.md").hasPrefix("[\(label)](Notes/It%60s.md) and [a part](Notes/It%60s.md#Part)")) }
        }
        let text = try read("Other/Reader.md")
        try write("Other/Reader.md", text + "[[Sibling]]")
        _ = try await index.reconcile(root: vault)
        _ = try await move("Notes/Sibling.md", "Notes/Brother.md")
        XCTAssertEqual(try read("Other/Reader.md"), text + "[[Brother]]", "Another note's rename leaves these links as written.")
    }

    /// The file each of the text's links reaches, in the text's order.
    private func reachedFiles(of text: String, in source: VaultPath) async throws -> [String] {
        var files: [String] = []
        for link in try NoteLinkScanner.links(in: text) {
            let reached = try await index.resolve(link.target, from: source, isWiki: link.isWiki)
            files.append(reached.first?.rawValue ?? "nothing")
        }
        return files
    }

    func testALinkWithSpacesAroundItsPipeReachesItsNoteAndFollowsARename() async throws {
        try write("Other/Spaced.md", "[[Old name | shown]] and [[ Old name ]]")
        _ = try await index.reconcile(root: vault)
        let source = try VaultPath("Other/Spaced.md")
        for target in ["Old name ", " Old name "] {
            let reached = try await index.resolve(target, from: source)
            XCTAssertEqual(reached.first?.rawValue, "Notes/Old name.md", "“\(target)”")
        }
        _ = try await move("Notes/Old name.md", "Notes/New name.md")
        let written = try read("Other/Spaced.md")
        XCTAssertFalse(written.contains("Old name"), written)
        XCTAssertTrue(written.contains("| shown]]"), written)
    }

    func testANoteChangedAfterPlanningIsLeftAlone() async throws {
        let plan = try await operations.linkUpdates(forMoving: VaultPath("Notes/Old name.md"), to: VaultPath("Notes/New name.md"))
        try write("Other/Deep.md", "edited elsewhere [[Old name]]")
        let report = try await operations.move(VaultPath("Notes/Old name.md"), to: VaultPath("Notes/New name.md"), applying: plan)
        XCTAssertEqual(report.notesNotUpdated.map(\.rawValue), ["Other/Deep.md"])
        XCTAssertEqual(try read("Other/Deep.md"), "edited elsewhere [[Old name]]")
    }

    func testStoreRefusesToReplaceAndKeepsDeletedFiles() async throws {
        do {
            try await store.move(VaultPath("Notes/Old name.md"), to: VaultPath("Notes/Sibling.md"))
            XCTFail("Moving onto another file must fail.")
        } catch {}
        XCTAssertEqual(try read("Notes/Sibling.md"), "sibling")
        do {
            try await store.move(VaultPath("Notes"), to: VaultPath("Notes/Inside"))
            XCTFail("A folder cannot move into itself.")
        } catch {}
        let copy = try await store.duplicate(VaultPath("Notes/Sibling.md"))
        XCTAssertEqual(copy.rawValue, "Notes/Sibling 1.md")
        let trashed = try await store.delete(VaultPath("Notes/Sibling 1.md"), method: .vaultTrash)
        XCTAssertEqual(trashed, .movedToVaultTrash(try VaultPath(".trash/Sibling 1.md")))
        XCTAssertEqual(try read(".trash/Sibling 1.md"), "sibling")
        let folder = try await store.createFolder(named: "Week 1", in: VaultPath("Notes"))
        XCTAssertEqual(folder.rawValue, "Notes/Week 1")
        let permanentlyDeleted = try await store.delete(folder, method: .permanent)
        XCTAssertEqual(permanentlyDeleted, .deleted)
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Notes/Week 1").path))
        XCTAssertNotNil(FileNameRules.problem(with: "a/b", isNote: false))
        XCTAssertNotNil(FileNameRules.problem(with: "Topic #1", isNote: true))
        XCTAssertNil(FileNameRules.problem(with: "Topic #1", isNote: false))
        XCTAssertNotNil(FileNameRules.problem(with: ".hidden", isNote: false))
    }
}
