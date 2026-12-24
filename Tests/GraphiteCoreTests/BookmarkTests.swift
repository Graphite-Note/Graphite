import XCTest
@testable import GraphiteCore
import GraphiteTestSupport

final class BookmarkTests: XCTestCase {
    /// As Obsidian writes it, with kinds and keys Graphite does not know.
    private let obsidianFile = """
    {
      "items": [
        {"type": "file", "ctime": 1727164800123, "path": "Course/Lecture 1.md"},
        {"type": "file", "ctime": 1727164800456, "path": "Course/Lecture 1.md", "subpath": "#Sampling#Aliasing", "title": "Aliasing"},
        {"type": "group", "ctime": 1727164800789, "title": "Exam", "items": [
          {"type": "search", "ctime": 1727164801000, "query": "tag:#exam"},
          {"type": "folder", "ctime": 1727164801001, "path": "Course/Past papers"},
          {"type": "file", "ctime": 1727164801002, "path": "Course/Summary.md", "subpath": "#^key-idea"}
        ]},
        {"type": "graph", "ctime": 1727164801003, "title": "Course graph", "options": {"search": "path:Course", "showTags": false}},
        {"type": "url", "ctime": 1727164801004, "url": "https://obsidian.md", "title": "Obsidian"}
      ],
      "futureSetting": true
    }
    """

    private func list() throws -> BookmarkList { try BookmarkList(configurationData: Data(obsidianFile.utf8)) }

    func testReadsEveryKindAndNamesThem() throws {
        let bookmarks = try list()
        XCTAssertEqual(bookmarks.items.map(\.type), ["file", "file", "group", "graph", "url"])
        XCTAssertEqual(bookmarks.items.map(\.displayTitle), ["Lecture 1", "Aliasing", "Exam", "Course graph", "Obsidian"])
        XCTAssertEqual(bookmarks.items[2].children.map(\.displayTitle), ["tag:#exam", "Past papers", "Summary › ^key-idea"])
        XCTAssertEqual(bookmarks.items[0].creationTime, 1_727_164_800_123)
        XCTAssertEqual(bookmarks.allBookmarks.count, 8)
        XCTAssertNotNil(bookmarks.fileBookmark(for: try VaultPath("Course/Lecture 1.md")))
        XCTAssertNotNil(bookmarks.fileBookmark(for: try VaultPath("Course/Lecture 1.md"), subpath: "#Sampling#Aliasing"))
        XCTAssertNil(bookmarks.fileBookmark(for: try VaultPath("Course/Summary.md")), "Only the block is bookmarked.")
        XCTAssertNotNil(bookmarks.folderBookmark(for: try VaultPath("Course/Past papers")))
        XCTAssertNotNil(bookmarks.searchBookmark(for: "tag:#exam"))
        XCTAssertEqual(Bookmark.file(try VaultPath("Note.md"), subpath: "Heading").displayTitle, "Note › Heading")
    }

    func testWritingKeepsUnknownKindsKeysAndWholeNumbers() throws {
        var bookmarks = try list()
        bookmarks.add(.search("line:(exam date)", at: Date(timeIntervalSince1970: 1_800_000_000)))
        let written = bookmarks.configurationData()
        let reread = try BookmarkList(configurationData: written)
        XCTAssertEqual(reread, bookmarks)
        let text = String(decoding: written, as: UTF8.self)
        XCTAssertTrue(text.contains("\"futureSetting\": true"), text)
        XCTAssertTrue(text.contains("1727164800123"), "Milliseconds stay whole numbers.")
        XCTAssertFalse(text.contains("1727164800123.0"))
        XCTAssertTrue(text.contains("\"showTags\": false"), "A graph's options stay.")
        XCTAssertEqual(reread.items.last?.creationTime, 1_800_000_000_000)
    }

    func testARemovedBookmarkIsPutBackAtItsPlaceOrAtTheEndWithoutItsGroup() throws {
        let original = try list()
        for bookmark in original.allBookmarks {
            var changed = original
            let place = try XCTUnwrap(original.place(of: bookmark.id))
            changed.putBack(bookmark, at: place)
            XCTAssertEqual(changed, original, "There already.")
            changed.remove(id: bookmark.id)
            changed.putBack(bookmark, at: place)
            XCTAssertEqual(changed, original, bookmark.displayTitle)
        }
        var withoutGroup = original
        let group = original.items[2], member = group.children[1]
        withoutGroup.remove(id: group.id)
        withoutGroup.putBack(member, at: try XCTUnwrap(original.place(of: member.id)))
        XCTAssertEqual(withoutGroup.items.last, member)
    }

    func testAddsRenamesAndRemovesInsideGroups() throws {
        var bookmarks = try list()
        let group = bookmarks.items[2]
        bookmarks.add(.file(try VaultPath("Course/Formulas.md")), toGroup: group.id)
        XCTAssertEqual(bookmarks.items[2].children.map(\.displayTitle).last, "Formulas")

        let search = bookmarks.items[2].children[0]
        XCTAssertTrue(bookmarks.rename(id: search.id, to: "  Exam tags  "))
        XCTAssertEqual(bookmarks.items[2].children[0].displayTitle, "Exam tags")
        XCTAssertTrue(bookmarks.rename(id: search.id, to: ""))
        XCTAssertEqual(bookmarks.items[2].children[0].displayTitle, "tag:#exam", "An empty name goes back to the default.")
        XCTAssertNil(bookmarks.items[2].children[0].fields["title"])

        XCTAssertTrue(bookmarks.remove(id: search.id))
        XCTAssertEqual(bookmarks.items[2].children.count, 3)
        XCTAssertFalse(bookmarks.remove(id: search.id))
        XCTAssertTrue(bookmarks.remove(id: group.id))
        XCTAssertEqual(bookmarks.items.map(\.type), ["file", "file", "graph", "url"], "A group goes with its contents.")
    }

    func testFollowsRenamedFilesAndFolders() throws {
        var bookmarks = try list()
        XCTAssertTrue(bookmarks.followMove(from: try VaultPath("Course"), to: try VaultPath("Signals")))
        XCTAssertEqual(bookmarks.allBookmarks.compactMap(\.path),
                       ["Signals/Lecture 1.md", "Signals/Lecture 1.md", "Signals/Past papers", "Signals/Summary.md"])
        XCTAssertTrue(bookmarks.followMove(from: try VaultPath("Signals/Lecture 1.md"), to: try VaultPath("Signals/Sampling.md")))
        XCTAssertEqual(bookmarks.items[1].path, "Signals/Sampling.md")
        XCTAssertEqual(bookmarks.items[1].subpath, "#Sampling#Aliasing", "The heading stays.")
        XCTAssertFalse(bookmarks.followMove(from: try VaultPath("Elsewhere.md"), to: try VaultPath("Other.md")))
        XCTAssertFalse(bookmarks.followMove(from: try VaultPath("Signals/Lecture"), to: try VaultPath("X")), "A name that only starts the same is another file.")
    }

    /// Bookmark Heading kept a `#` of the heading, which Obsidian reads as a heading inside another, and did not see that
    /// Obsidian had bookmarked `Step 1: Setup` already, as `#Step 1 Setup`: a second bookmark was added.
    func testAHeadingIsBookmarkedAndRecognizedAsObsidianWritesIt() throws {
        let note = try VaultPath("Course/Summary.md")
        XCTAssertEqual(Bookmark.heading("C# basics", of: note).subpath, "#C basics")
        XCTAssertEqual(Bookmark.heading("Plain heading", of: note).subpath, "#Plain heading")
        for heading in ["C# basics", "Step 1: Setup", "~={#D9730D}Write by hand=~", "Use [x] here"] {
            var bookmarks = try list()
            XCTAssertNil(bookmarks.headingBookmark(for: note, heading: heading), "Only a block of the note is bookmarked.")
            bookmarks.add(.heading(heading, of: note))
            XCTAssertNotNil(bookmarks.headingBookmark(for: note, heading: heading), heading)
            XCTAssertNil(bookmarks.headingBookmark(for: note, heading: "Another"), heading)
            XCTAssertNil(bookmarks.headingBookmark(for: try VaultPath("Course/Lecture 1.md"), heading: heading), heading)
        }
        let writtenByObsidian = BookmarkList(items: [.file(note, subpath: "#Step 1 Setup")])
        XCTAssertNotNil(writtenByObsidian.headingBookmark(for: note, heading: "Step 1: Setup"))
        let writtenEarlier = BookmarkList(items: [.file(note, subpath: "#C# basics")])
        XCTAssertNotNil(writtenEarlier.headingBookmark(for: note, heading: "C# basics"), "One of an earlier Graphite can still be removed.")
        XCTAssertNil(try list().headingBookmark(for: try VaultPath("Course/Lecture 1.md"), heading: "Sampling Aliasing"), "A heading inside another.")
    }

    /// The Bookmarks list showed `Summary › ~={ D9730D}Write by hand=~`, the colour's code with the heading.
    func testABookmarkOfAColouredHeadingIsListedWithoutTheColoursCode() throws {
        let note = try VaultPath("Course/Summary.md")
        for subpath in ["#~={ D9730D}Write by hand=~", "#~={#D9730D}Write by hand=~", "#Chapter#~={ D9730D}Write by hand=~", "#Write ~={ D9730D}by=~ hand"] {
            let title = Bookmark.file(note, subpath: subpath).displayTitle
            XCTAssertEqual(title.split(separator: " ").joined(separator: " "), "Summary › Write by hand", subpath)
        }
        XCTAssertEqual(Bookmark.file(note, subpath: "#a =~ b").displayTitle, "Summary › a =~ b")
    }

    func testRefusesFilesThatAreNotObsidiansFormat() {
        XCTAssertThrowsError(try BookmarkList(configurationData: Data("[1, 2]".utf8)))
        XCTAssertThrowsError(try BookmarkList(configurationData: Data(#"{"items": "none"}"#.utf8)))
        XCTAssertEqual(try BookmarkList(configurationData: nil).items, [])
        XCTAssertEqual(try BookmarkList(configurationData: Data("{}".utf8)).items, [])
    }

    func testStoreChangesTheLatestFileAndNeverCreatesAnEmptyOne() async throws {
        let vault = try TemporaryVault.make(prefix: "Vault", for: self).root
        let store = VaultStore(root: vault)
        let location = vault.appendingPathComponent(".obsidian/bookmarks.json")

        try await store.updateBookmarks { bookmarks in bookmarks.remove(id: "missing") }
        XCTAssertFalse(FileManager.default.fileExists(atPath: location.path), "Nothing to keep, no file.")

        let notePath = try VaultPath("A.md")
        try await store.updateBookmarks { bookmarks in bookmarks.add(.file(notePath)) }
        // Obsidian adds one meanwhile.
        var fromObsidian = try await store.bookmarks()
        fromObsidian.add(.folder(try VaultPath("Folder")))
        try fromObsidian.configurationData().write(to: location)
        let updated = try await store.updateBookmarks { bookmarks in bookmarks.add(.search("todo")) }
        XCTAssertEqual(updated.items.map(\.type), ["file", "folder", "search"], "The change made elsewhere is kept.")
        let reread = try await store.bookmarks()
        XCTAssertEqual(reread, updated)

        let before = try Data(contentsOf: location)
        try await store.updateBookmarks { bookmarks in bookmarks.remove(id: "missing") }
        XCTAssertEqual(try Data(contentsOf: location), before, "An unchanged list leaves the file as it was.")
    }
}
