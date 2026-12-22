import XCTest
import GraphiteTestSupport
@testable import GraphiteCore

final class FolderStyleListTests: XCTestCase {
    private let writtenByANewerBuild = """
    {
      "folders": {
        "Courses/BA1": {"color": "green", "symbol": "face.smiling", "pinned": true},
        "Courses/BA2": {"color": "sunset"},
        "Broken": "not an object"
      },
      "version": 3
    }
    """

    func testReadsColorsAndSymbols() throws {
        let list = try FolderStyleList(configurationData: Data(writtenByANewerBuild.utf8))
        XCTAssertEqual(list.style(for: try VaultPath("Courses/BA1"))?.color, .green)
        XCTAssertEqual(list.style(for: try VaultPath("Courses/BA1"))?.mark, .symbol("face.smiling"))
        XCTAssertEqual(list.style(for: try VaultPath("Courses/BA2"))?.color, .unknown("sunset"))
        XCTAssertNil(list.style(for: try VaultPath("Courses")))
    }

    func testRoundTripKeepsWhatThisBuildDoesNotKnow() throws {
        let list = try FolderStyleList(configurationData: Data(writtenByANewerBuild.utf8))
        let rewritten = try JSONSerialization.jsonObject(with: list.configurationData()) as? [String: Any]
        XCTAssertEqual(rewritten?["version"] as? Int, 3)
        let folders = try XCTUnwrap(rewritten?["folders"] as? [String: Any])
        XCTAssertEqual(folders["Broken"] as? String, "not an object")
        XCTAssertEqual((folders["Courses/BA2"] as? [String: Any])?["color"] as? String, "sunset")
        XCTAssertEqual((folders["Courses/BA1"] as? [String: Any])?["pinned"] as? Bool, true)
    }

    func testChangingAColorKeepsTheFoldersOtherKeys() throws {
        var list = try FolderStyleList(configurationData: Data(writtenByANewerBuild.utf8))
        list.setStyle(FolderStyle(color: .red), for: try VaultPath("Courses/BA1"))
        let folders = try JSONSerialization.jsonObject(with: list.configurationData()) as? [String: Any]
        let entry = try XCTUnwrap((folders?["folders"] as? [String: Any])?["Courses/BA1"] as? [String: Any])
        XCTAssertEqual(entry["color"] as? String, "red")
        XCTAssertEqual(entry["pinned"] as? Bool, true)
        XCTAssertNil(entry["symbol"])
    }

    func testAFileThatIsNotThisFormatIsRefusedNotEmptied() {
        XCTAssertThrowsError(try FolderStyleList(configurationData: Data("[1, 2]".utf8))) { error in
            XCTAssertEqual(error as? FolderStyleListError, .notAJSONObject)
        }
        XCTAssertThrowsError(try FolderStyleList(configurationData: Data(#"{"folders": [1]}"#.utf8))) { error in
            XCTAssertEqual(error as? FolderStyleListError, .foldersNotAnObject)
        }
    }

    func testMissingFileMeansNoStyles() throws {
        XCTAssertTrue(try FolderStyleList(configurationData: nil).styles.isEmpty)
    }

    func testStylesFollowAMovedFolderAndTheFoldersInsideIt() throws {
        var list = FolderStyleList()
        list.setStyle(FolderStyle(color: .blue), for: try VaultPath("Courses"))
        list.setStyle(FolderStyle(color: .green), for: try VaultPath("Courses/BA1"))
        list.setStyle(FolderStyle(color: .gray), for: try VaultPath("Coursework"))
        XCTAssertTrue(list.followMove(from: try VaultPath("Courses"), to: try VaultPath("EPFL/Courses")))
        XCTAssertEqual(list.style(for: try VaultPath("EPFL/Courses"))?.color, .blue)
        XCTAssertEqual(list.style(for: try VaultPath("EPFL/Courses/BA1"))?.color, .green)
        XCTAssertEqual(list.style(for: try VaultPath("Coursework"))?.color, .gray)
        XCTAssertNil(list.style(for: try VaultPath("Courses")))
    }

    func testDeletingAFolderForgetsItsStyles() throws {
        var list = FolderStyleList()
        list.setStyle(FolderStyle(color: .blue), for: try VaultPath("Courses/BA1"))
        XCTAssertTrue(list.forget(try VaultPath("Courses")))
        XCTAssertTrue(list.styles.isEmpty)
        XCTAssertFalse(list.forget(try VaultPath("Courses")))
    }

    func testVaultWithoutStylesGetsNoFile() async throws {
        let vault = try TemporaryVault.make(prefix: "FolderStyles", for: self).root
        let store = VaultStore(root: vault)
        _ = try await store.updateFolderStyles { list in list.forget(.root) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent(FolderStyleList.configurationPath).path))
        let lab = try VaultPath("Lab")
        _ = try await store.updateFolderStyles { list in list.setStyle(FolderStyle(color: .orange, mark: .symbol("flask")), for: lab) }
        let stored = try await store.folderStyles().style(for: lab)
        XCTAssertEqual(stored, FolderStyle(color: .orange, mark: .symbol("flask")))
    }

    /// The file Graphite wrote before emoji and "no color" existed reads the same today.
    func testTheEarlierFormatStillReads() throws {
        let earlierFile = #"{"folders": {"Lab": {"color": "orange", "symbol": "flask"}, "Notes": {"color": "teal"}}}"#
        let list = try FolderStyleList(configurationData: Data(earlierFile.utf8))
        XCTAssertEqual(list.style(for: try VaultPath("Lab")), FolderStyle(color: .orange, mark: .symbol("flask")))
        XCTAssertEqual(list.style(for: try VaultPath("Notes")), FolderStyle(color: .teal))
    }

    func testNoColorIsWrittenSoEarlierBuildsStillShowTheEmoji() throws {
        var list = FolderStyleList()
        list.setStyle(FolderStyle(mark: .emoji("🥸")), for: try VaultPath("Lab"))
        let folders = try JSONSerialization.jsonObject(with: list.configurationData()) as? [String: Any]
        let entry = try XCTUnwrap((folders?["folders"] as? [String: Any])?["Lab"] as? [String: Any])
        XCTAssertEqual(entry["color"] as? String, "none")
        XCTAssertEqual(entry["emoji"] as? String, "🥸")
        let reread = try FolderStyleList(configurationData: list.configurationData())
        XCTAssertEqual(reread.style(for: try VaultPath("Lab")), FolderStyle(mark: .emoji("🥸")))
    }

    func testAnyColorIsKeptAsHexadecimal() throws {
        var list = FolderStyleList()
        list.setStyle(FolderStyle(color: .custom(red: 0x1A, green: 0x2B, blue: 0xFF)), for: try VaultPath("Lab"))
        let reread = try FolderStyleList(configurationData: list.configurationData())
        XCTAssertEqual(reread.style(for: try VaultPath("Lab"))?.color, .custom(red: 0x1A, green: 0x2B, blue: 0xFF))
        XCTAssertEqual(FolderColor(rawValue: "#1a2bff"), .custom(red: 0x1A, green: 0x2B, blue: 0xFF))
        XCTAssertEqual(FolderColor(rawValue: "#1A2B"), .unknown("#1A2B"))
        XCTAssertEqual(FolderColor.custom(red: 0x1A, green: 0x2B, blue: 0xFF).rawValue, "#1A2BFF")
    }

    func testASymbolWinsOverAnEmojiAsInFinder() throws {
        let both = #"{"folders": {"Lab": {"color": "none", "symbol": "flask", "emoji": "🥸"}}}"#
        let list = try FolderStyleList(configurationData: Data(both.utf8))
        XCTAssertEqual(list.style(for: try VaultPath("Lab"))?.mark, .symbol("flask"))
    }

    func testAPlainStyleRemovesTheEntryUnlessAnotherBuildKeptKeysInIt() throws {
        var list = try FolderStyleList(configurationData: Data(writtenByANewerBuild.utf8))
        list.setStyle(FolderStyle(), for: try VaultPath("Courses/BA2"))
        XCTAssertNil(list.style(for: try VaultPath("Courses/BA2")))
        list.setStyle(nil, for: try VaultPath("Courses/BA1"))
        let folders = try JSONSerialization.jsonObject(with: list.configurationData()) as? [String: Any]
        let entry = try XCTUnwrap((folders?["folders"] as? [String: Any])?["Courses/BA1"] as? [String: Any])
        XCTAssertEqual(entry["pinned"] as? Bool, true)
        XCTAssertEqual(entry["color"] as? String, "none")
    }

    func testTheFirstEmojiTypedIsTaken() {
        XCTAssertEqual(FolderMark.firstEmoji(in: "ab😀🎉"), "😀")
        XCTAssertEqual(FolderMark.firstEmoji(in: "👍🏽"), "👍🏽")
        XCTAssertEqual(FolderMark.firstEmoji(in: "👩‍💻"), "👩‍💻")
        XCTAssertEqual(FolderMark.firstEmoji(in: "❤️"), "❤️")
        XCTAssertEqual(FolderMark.firstEmoji(in: "1️⃣"), "1️⃣")
        XCTAssertNil(FolderMark.firstEmoji(in: "1#*"))
        XCTAssertNil(FolderMark.firstEmoji(in: "©"))
        XCTAssertNil(FolderMark.firstEmoji(in: ""))
    }

    func testAPictureIsKeptWithItsLayout() throws {
        let picture = FolderPicture(path: try VaultPath(".obsidian/graphite-folder-icons/0123456789abcdef.png"), layout: .wholeIcon)
        var list = FolderStyleList()
        list.setStyle(FolderStyle(color: .green, mark: .picture(picture)), for: try VaultPath("Lab"))
        let reread = try FolderStyleList(configurationData: list.configurationData())
        XCTAssertEqual(reread.style(for: try VaultPath("Lab")), FolderStyle(color: .green, mark: .picture(picture)))
        XCTAssertEqual(reread.style(for: try VaultPath("Lab"))?.picture, picture)
    }

    /// A style file edited by hand cannot point a tile at a note or a file outside Graphite's folder.
    func testAPictureOutsideGraphitesFolderIsIgnored() throws {
        let edited = #"{"folders": {"Lab": {"color": "none", "picture": "Notes/secret.png", "emoji": "🥸"}, "Old": {"picture": ".obsidian/graphite-folder-icons/a.png", "pictureLayout": "stacked"}}}"#
        let list = try FolderStyleList(configurationData: Data(edited.utf8))
        XCTAssertEqual(list.style(for: try VaultPath("Lab"))?.mark, .emoji("🥸"))
        XCTAssertEqual(list.style(for: try VaultPath("Old"))?.picture?.layout, .unknown("stacked"))
    }

    func testPicturesAreSavedOnceAndReplacedOnesRemoved() async throws {
        let vault = try TemporaryVault.make(prefix: "FolderPictures", files: ["Lab/Note.md": "x"], for: self)
        let store = VaultStore(root: vault.root)
        let first = try await store.saveFolderPicture(Data("first".utf8))
        let again = try await store.saveFolderPicture(Data("first".utf8))
        XCTAssertEqual(again, first)
        let second = try await store.saveFolderPicture(Data("second".utf8))
        let handPlaced = try vault.writeFile(".obsidian/graphite-folder-icons/Logo.png", text: "kept")
        let lab = try VaultPath("Lab")
        _ = try await store.updateFolderStyles { list in list.setStyle(FolderStyle(mark: .picture(FolderPicture(path: first, layout: .onFolder))), for: lab) }
        _ = try await store.updateFolderStyles { list in list.setStyle(FolderStyle(mark: .picture(FolderPicture(path: second, layout: .onFolder))), for: lab) }

        XCTAssertFalse(FileManager.default.fileExists(atPath: try first.url(in: vault.root).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: try second.url(in: vault.root).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: handPlaced.path))
        _ = try await store.updateFolderStyles { list in list.setStyle(nil, for: lab) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: try second.url(in: vault.root).path))
    }

    /// Sync brings files in any order: a change of another folder's look deleted a picture whose style had not arrived yet,
    /// and the deletion then reached the device the picture was chosen on.
    func testAPictureThatArrivedBeforeItsStyleStays() async throws {
        let vault = try TemporaryVault.make(prefix: "FolderPictures", files: ["Lab/Note.md": "x", "Trip/Note.md": "x"], for: self)
        let store = VaultStore(root: vault.root)
        let arrived = try vault.writeFile(".obsidian/graphite-folder-icons/0123456789abcdef.png", text: "from the iPad")
        let lab = try VaultPath("Lab")
        for color in [FolderColor.red, .green] {
            _ = try await store.updateFolderStyles { list in list.setStyle(FolderStyle(color: color), for: lab) }
        }
        _ = try await store.updateFolderStyles { list in list.setStyle(nil, for: lab) }
        XCTAssertTrue(FileManager.default.fileExists(atPath: arrived.path))
    }

    /// Another device can give a picture to a folder just as this one takes it from its last: it goes to the vault's trash, and
    /// comes back with the style that names it.
    func testAPictureTakenFromItsLastFolderComesBackWithAStyleThatNamesIt() async throws {
        let vault = try TemporaryVault.make(prefix: "FolderPictures", files: ["Lab/Note.md": "x", "Trip/Note.md": "x"], for: self)
        let store = VaultStore(root: vault.root)
        let lab = try VaultPath("Lab"), trip = try VaultPath("Trip")
        let picture = try await store.saveFolderPicture(Data("shared".utf8))
        let location = try picture.url(in: vault.root), trashed = vault.root.appendingPathComponent(".trash/" + picture.name)
        let style = FolderStyle(mark: .picture(FolderPicture(path: picture, layout: .onFolder)))
        _ = try await store.updateFolderStyles { list in list.setStyle(style, for: lab) }
        _ = try await store.updateFolderStyles { list in list.setStyle(nil, for: lab) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: location.path))
        XCTAssertEqual(try Data(contentsOf: trashed), Data("shared".utf8), "Never deleted for good.")

        // The other device's style, as sync brings it.
        try vault.writeFile(FolderStyleList.configurationPath, text: #"{"folders": {"Trip": {"picture": "\#(picture.rawValue)"}}}"#)
        await store.bringBackPictures(of: try await store.folderStyles())
        XCTAssertEqual(try Data(contentsOf: location), Data("shared".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: trashed.path))

        // A copy of it already in the trash is not joined by a second.
        try Data("shared".utf8).write(to: trashed)
        _ = try await store.updateFolderStyles { list in list.setStyle(nil, for: trip) }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: trashed.deletingLastPathComponent().path), [picture.name])
        _ = try await store.updateFolderStyles { list in list.setStyle(style, for: trip) }
        XCTAssertTrue(FileManager.default.fileExists(atPath: location.path), "A change that names it brings it back too.")
    }

    /// A picture still named somewhere stays: by another folder, or in an entry of another build that this one cannot read.
    func testAPictureStillNamedInTheFileStays() async throws {
        let shared = ".obsidian/graphite-folder-icons/0123456789abcdef.png", newer = ".obsidian/graphite-folder-icons/fedcba9876543210.png"
        let styles = #"{"folders": {"Lab": {"picture": "\#(shared)"}, "Trip": {"picture": "\#(shared)"}, "Plan": {"picture": "\#(newer)"}, "Later": {"color": 7, "layers": ["\#(newer)"]}}}"#
        let vault = try TemporaryVault.make(prefix: "FolderPictures", files: [shared: "a", newer: "b", FolderStyleList.configurationPath: styles], for: self)
        let store = VaultStore(root: vault.root)
        let lab = try VaultPath("Lab"), plan = try VaultPath("Plan")
        _ = try await store.updateFolderStyles { list in
            list.setStyle(nil, for: lab)
            list.setStyle(nil, for: plan)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.root.appendingPathComponent(shared).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.root.appendingPathComponent(newer).path))
    }
}
