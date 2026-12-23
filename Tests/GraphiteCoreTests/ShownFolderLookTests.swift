import XCTest
@testable import GraphiteCore

final class ShownFolderLookTests: XCTestCase {
    private let finderGreenStar = FinderFolderLook(tags: [FinderTag(name: "Green", color: .green)], iconMark: .symbol("star.fill"),
                                                   hasCustomIconFlag: true, hasCustomIconFile: false)

    private func resolve(_ stored: FolderStyle?, _ finder: FinderFolderLook, canWritePictures: Bool = true) -> ShownFolderLook {
        ShownFolderLook.resolve(stored: stored, finder: finder, canWritePictures: canWritePictures)
    }

    func testWithNeitherTheFolderIsPlain() {
        XCTAssertEqual(resolve(nil, .plain), .plain)
    }

    /// A style not yet written shows as Graphite's until its write lands.
    func testAStyleWaitingForItsWriteIsGraphites() {
        XCTAssertEqual(resolve(FolderStyle(color: .green), .plain), .drawnByGraphite(FolderStyle(color: .green)))
    }

    func testOnlyFinderHasALook() {
        XCTAssertEqual(resolve(nil, finderGreenStar), .drawnByFinder(FolderStyle(color: .green, mark: .symbol("star.fill"))))
        let tagOnly = FinderFolderLook(tags: [FinderTag(name: "Red", color: .red)], iconMark: nil, hasCustomIconFlag: false, hasCustomIconFile: false)
        XCTAssertEqual(resolve(nil, tagOnly), .drawnByFinder(FolderStyle(color: .red)))
    }

    func testWhatGraphiteWroteIsTheSystemsIcon() {
        let stored = FolderStyle(color: .green, mark: .symbol("star.fill"))
        XCTAssertEqual(resolve(stored, finderGreenStar), .drawnByFinder(stored))
    }

    /// A color no tag has is written as the nearest tag color, and then agrees.
    func testAColorNoTagHasAgreesWithItsNearestTag() {
        let stored = FolderStyle(color: .custom(red: 30, green: 200, blue: 60), mark: .symbol("star.fill"))
        XCTAssertEqual(resolve(stored, finderGreenStar), .drawnByFinder(stored))
    }

    func testAChangeMadeInFinderWins() {
        let stored = FolderStyle(color: .red, mark: .symbol("heart.fill"))
        XCTAssertEqual(resolve(stored, finderGreenStar), .drawnByFinder(FolderStyle(color: .green, mark: .symbol("star.fill"))))
    }

    func testAPictureIsTheCustomIconOnTheMacAndGraphitesOnIOS() throws {
        let picture = FolderPicture(path: try VaultPath(".obsidian/graphite-folder-icons/0123456789abcdef.png"), layout: .onFolder)
        let stored = FolderStyle(color: .red, mark: .picture(picture))
        let macFolder = FinderFolderLook(tags: [FinderTag(name: "Red", color: .red)], iconMark: nil, hasCustomIconFlag: true, hasCustomIconFile: true)
        XCTAssertEqual(resolve(stored, macFolder), .drawnByFinder(stored))
        let iPadFolder = FinderFolderLook(tags: [FinderTag(name: "Red", color: .red)], iconMark: nil, hasCustomIconFlag: false, hasCustomIconFile: false)
        XCTAssertEqual(resolve(stored, iPadFolder, canWritePictures: false), .drawnByGraphite(stored))
    }

    /// Finder's icon file and its flag can reach the iPad too: they passed for a look of their own there, and the folder lost
    /// its picture on screen.
    func testThePictureTheMacWroteAsAnIconIsStillGraphitesOnIOS() throws {
        let picture = FolderPicture(path: try VaultPath(".obsidian/graphite-folder-icons/0123456789abcdef.png"), layout: .onFolder)
        let stored = FolderStyle(color: .red, mark: .picture(picture))
        let synced = FinderFolderLook(tags: [FinderTag(name: "Red", color: .red)], iconMark: nil, hasCustomIconFlag: true, hasCustomIconFile: true)
        XCTAssertEqual(resolve(stored, synced, canWritePictures: false), .drawnByGraphite(stored))
        XCTAssertEqual(FolderLookReconciliation.action(stored: stored, finder: synced, canWritePictures: false), .none)
        XCTAssertEqual(resolve(FolderStyle(color: .red), synced, canWritePictures: false), .drawnByFinder(FolderStyle(color: .red)), "An icon set in Finder.")
    }

    /// The bug of 2026-11-19: iCloud Drive left the red tag's number at 1, so the
    /// system's icon was gray while Finder showed red. Graphite draws the look itself.
    func testATagWhoseNumberICloudRewroteIsDrawnByGraphiteInItsNamedColor() {
        let stored = FolderStyle(color: .red, mark: .symbol("frying.pan.fill"))
        let rewritten = FinderFolderLook(tags: [FinderTag(name: "Red", color: .red, storedColor: .gray)], iconMark: .symbol("frying.pan.fill"),
                                         hasCustomIconFlag: true, hasCustomIconFile: false)
        XCTAssertEqual(resolve(stored, rewritten), .drawnByGraphite(stored))
        XCTAssertEqual(resolve(nil, rewritten), .drawnByGraphite(stored))
    }
}

final class FolderLookReconciliationTests: XCTestCase {
    private func action(_ stored: FolderStyle?, _ finder: FinderFolderLook, canWritePictures: Bool = true) -> FolderLookReconciliation {
        FolderLookReconciliation.action(stored: stored, finder: finder, canWritePictures: canWritePictures)
    }

    /// The bug of 2026-10-21: looks chosen before Graphite wrote folder attributes stayed in its file only.
    func testAStyleOnlyInGraphitesFileIsWrittenToThePlainFolder() {
        let style = FolderStyle(color: .red, mark: .emoji("⚡️"))
        XCTAssertEqual(action(style, .plain), .writeAttributes(style))
    }

    func testNothingToDoWhenBothAgreeOrThereIsNoStyle() {
        let finder = FinderFolderLook(tags: [FinderTag(name: "Green", color: .green)], iconMark: .symbol("airplane"), hasCustomIconFlag: true, hasCustomIconFile: false)
        XCTAssertEqual(action(FolderStyle(color: .green, mark: .symbol("airplane")), finder), .none)
        XCTAssertEqual(action(nil, finder), .none)
        XCTAssertEqual(action(nil, .plain), .none)
    }

    func testALookChangedInFinderBecomesTheStyle() {
        let finder = FinderFolderLook(tags: [FinderTag(name: "Green", color: .green)], iconMark: .emoji("🥸"), hasCustomIconFlag: true, hasCustomIconFile: false)
        XCTAssertEqual(action(FolderStyle(color: .orange, mark: .symbol("airplane")), finder), .adoptFinderLook(FolderStyle(color: .green, mark: .emoji("🥸"))))
    }

    func testAPictureIsKeptWhileFinderShowsItsCustomIcon() throws {
        let picture = FolderPicture(path: try VaultPath(".obsidian/graphite-folder-icons/0123456789abcdef.png"), layout: .wholeIcon)
        let finder = FinderFolderLook(tags: [FinderTag(name: "Blue", color: .blue)], iconMark: nil, hasCustomIconFlag: true, hasCustomIconFile: true)
        XCTAssertEqual(action(FolderStyle(mark: .picture(picture)), finder), .adoptFinderLook(FolderStyle(color: .blue, mark: .picture(picture))))
    }

    /// A picture chosen with a color on iPad or iPhone, which cannot write Finder's custom icon: the Mac took the bare color
    /// for a change made in Finder, dropped the picture from the style and deleted its file for every device.
    func testAPictureChosenOnIOSIsWrittenOnTheMacNotDropped() throws {
        let picture = FolderPicture(path: try VaultPath(".obsidian/graphite-folder-icons/0123456789abcdef.png"), layout: .onFolder)
        let stored = FolderStyle(color: .red, mark: .picture(picture))
        let red = FinderFolderLook(tags: [FinderTag(name: "Red", color: .red)], iconMark: nil, hasCustomIconFlag: false, hasCustomIconFile: false)
        XCTAssertEqual(action(stored, red), .writeAttributes(stored))
        XCTAssertEqual(ShownFolderLook.resolve(stored: stored, finder: red, canWritePictures: true), .drawnByGraphite(stored), "Until it is written.")
    }

    private let red = FinderFolderLook(tags: [FinderTag(name: "Red", color: .red)], iconMark: nil, hasCustomIconFlag: false, hasCustomIconFile: false)

    private func redWithPicture() throws -> FolderStyle {
        FolderStyle(color: .red, mark: .picture(FolderPicture(path: try VaultPath(".obsidian/graphite-folder-icons/0123456789abcdef.png"), layout: .onFolder)))
    }

    /// A folder's picture removed in Finder came back while the folder kept its color: it passed for one not written yet.
    func testAPictureThatWasTheFoldersIconAndIsGoneWasRemovedInFinder() throws {
        let stored = try redWithPicture()
        XCTAssertEqual(FolderLookReconciliation.action(stored: stored, finder: red, canWritePictures: true, lastIcon: .samePicture),
                       .adoptFinderLook(FolderStyle(color: .red)))
        XCTAssertEqual(ShownFolderLook.resolve(stored: stored, finder: red, canWritePictures: true, lastIcon: .samePicture),
                       .drawnByFinder(FolderStyle(color: .red)))
        let purpleShade = FolderStyle(color: .indigo, mark: stored.mark)
        let purple = FinderFolderLook(tags: [FinderTag(name: "Purple", color: .purple)], iconMark: nil, hasCustomIconFlag: false, hasCustomIconFile: false)
        XCTAssertEqual(FolderLookReconciliation.action(stored: purpleShade, finder: purple, canWritePictures: true, lastIcon: .samePicture),
                       .adoptFinderLook(FolderStyle(color: .indigo)), "Graphite's own shade stays.")
        XCTAssertEqual(FolderLookReconciliation.action(stored: stored, finder: .plain, canWritePictures: true, lastIcon: .samePicture), .adoptFinderLook(nil))
        XCTAssertEqual(ShownFolderLook.resolve(stored: stored, finder: .plain, canWritePictures: true, lastIcon: .samePicture), .plain)
    }

    /// Nothing known, iOS, or a flag cleared while the icon file is still there, as iOS leaves it: the picture stays.
    func testAPictureIsKeptWhereItsRemovalIsNotCertain() throws {
        let stored = try redWithPicture()
        XCTAssertEqual(action(stored, red), .writeAttributes(stored))
        XCTAssertEqual(FolderLookReconciliation.action(stored: stored, finder: red, canWritePictures: false, lastIcon: .samePicture), .none)
        for (hasFlag, hasFile) in [(true, false), (false, true)] {
            let half = FinderFolderLook(tags: red.tags, iconMark: nil, hasCustomIconFlag: hasFlag, hasCustomIconFile: hasFile)
            XCTAssertEqual(FolderLookReconciliation.action(stored: stored, finder: half, canWritePictures: true, lastIcon: .samePicture), .writeAttributes(stored))
        }
    }

    /// Another picture chosen on iPad or iPhone: the Mac kept showing the one before, as both are a custom icon to Finder.
    func testAPictureChosenAfterTheOneGraphiteWroteIsWritten() throws {
        let stored = try redWithPicture()
        let withIcon = FinderFolderLook(tags: red.tags, iconMark: nil, hasCustomIconFlag: true, hasCustomIconFile: true)
        XCTAssertEqual(FolderLookReconciliation.action(stored: stored, finder: withIcon, canWritePictures: true, lastIcon: .anotherPicture), .writeAttributes(stored))
        XCTAssertEqual(ShownFolderLook.resolve(stored: stored, finder: withIcon, canWritePictures: true, lastIcon: .anotherPicture), .drawnByGraphite(stored))
        XCTAssertEqual(action(stored, withIcon), .none)
    }

    /// What is remembered counts for the same folder only, and an icon Graphite did not write is never taken for its own.
    func testAWrittenIconIsOfItsFolderAndItsFile() throws {
        let picture = try XCTUnwrap(redWithPicture().picture), another = FolderPicture(path: picture.path, layout: .wholeIcon)
        let files = FolderIconFiles(folderNumber: 7, iconFileNumber: 20)
        let written = WrittenFolderIcon(picture, files: files, isWrittenHere: true)
        XCTAssertEqual(written.lastIcon(besides: picture, files: FolderIconFiles(folderNumber: 7, iconFileNumber: nil)), .samePicture)
        XCTAssertEqual(written.lastIcon(besides: picture, files: FolderIconFiles(folderNumber: 8, iconFileNumber: nil)), .unknown, "Another folder in its place.")
        XCTAssertEqual(written.lastIcon(besides: another, files: files), .anotherPicture)
        XCTAssertEqual(written.lastIcon(besides: another, files: FolderIconFiles(folderNumber: 7, iconFileNumber: 21)), .unknown, "An icon set in Finder since.")
        XCTAssertEqual(WrittenFolderIcon(picture, files: files, isWrittenHere: false).lastIcon(besides: another, files: files), .unknown)
        XCTAssertEqual(try JSONDecoder().decode(WrittenFolderIcon.self, from: JSONEncoder().encode(written)), written)
    }

    /// Another color chosen in Finder or Files leaves the picture; a symbol chosen there replaces it.
    func testAnotherColorKeepsThePictureAndASymbolReplacesIt() throws {
        let picture = FolderPicture(path: try VaultPath(".obsidian/graphite-folder-icons/0123456789abcdef.png"), layout: .onFolder)
        let stored = FolderStyle(color: .red, mark: .picture(picture))
        let green = FinderFolderLook(tags: [FinderTag(name: "Green", color: .green)], iconMark: nil, hasCustomIconFlag: false, hasCustomIconFile: false)
        let star = FinderFolderLook(tags: green.tags, iconMark: .symbol("star.fill"), hasCustomIconFlag: true, hasCustomIconFile: false)
        for canWritePictures in [true, false] {
            XCTAssertEqual(action(stored, green, canWritePictures: canWritePictures), .adoptFinderLook(FolderStyle(color: .green, mark: .picture(picture))))
            XCTAssertEqual(action(stored, star, canWritePictures: canWritePictures), .adoptFinderLook(FolderStyle(color: .green, mark: .symbol("star.fill"))))
        }
    }

    /// On iOS a picture cannot be written, so only its color is compared.
    func testAPictureOnIOSAgreesWithItsColor() throws {
        let picture = FolderPicture(path: try VaultPath(".obsidian/graphite-folder-icons/0123456789abcdef.png"), layout: .onFolder)
        let finder = FinderFolderLook(tags: [FinderTag(name: "Red", color: .red)], iconMark: nil, hasCustomIconFlag: false, hasCustomIconFile: false)
        XCTAssertEqual(action(FolderStyle(color: .red, mark: .picture(picture)), finder, canWritePictures: false), .none)
    }

    /// A style that took the gray of a rewritten number before Graphite read tags by name
    /// takes the tag's named color back, as Finder shows it; a matching style stays.
    func testAStyleGrayedByARewrittenNumberTakesTheNamedColorBack() {
        let rewritten = FinderFolderLook(tags: [FinderTag(name: "Red", color: .red, storedColor: .gray)], iconMark: .symbol("frying.pan.fill"),
                                         hasCustomIconFlag: true, hasCustomIconFile: false)
        XCTAssertEqual(action(FolderStyle(color: .gray, mark: .symbol("frying.pan.fill")), rewritten),
                       .adoptFinderLook(FolderStyle(color: .red, mark: .symbol("frying.pan.fill"))))
        XCTAssertEqual(action(FolderStyle(color: .red, mark: .symbol("frying.pan.fill")), rewritten), .none)
    }

    func testNearestTagColors() {
        XCTAssertEqual(FinderTagColor(nearestTo: .pink), .red)
        XCTAssertEqual(FinderTagColor(nearestTo: .teal), .blue)
        XCTAssertEqual(FinderTagColor(nearestTo: .custom(red: 140, green: 40, blue: 200)), .purple)
        XCTAssertEqual(FinderTagColor(nearestTo: .custom(red: 250, green: 220, blue: 20)), .yellow)
        XCTAssertEqual(FinderTagColor(nearestTo: .custom(red: 120, green: 120, blue: 125)), .gray)
        XCTAssertNil(FinderTagColor(nearestTo: .unknown("sunset")))
    }
}
