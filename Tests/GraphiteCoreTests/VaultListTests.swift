import XCTest
import GraphiteTestSupport
@testable import GraphiteCore

final class VaultListTests: XCTestCase {
    private let physicsLocation = VaultLocation(anchor: .bookmark(Data("physics".utf8)))
    private let physicsPath = "/Users/student/Documents/Physics"

    func testPickingTheSameFolderAgainUpdatesItsEntry() throws {
        var list = VaultList()
        let firstIdentifier = list.recordOpening(name: "Physics", location: physicsLocation, path: physicsPath, at: Date(timeIntervalSince1970: 10))
        let refreshedLocation = VaultLocation(anchor: .bookmark(Data("fresh bookmark".utf8)))
        let secondIdentifier = list.recordOpening(name: "Physics", location: refreshedLocation, path: physicsPath, at: Date(timeIntervalSince1970: 20))
        XCTAssertEqual(firstIdentifier, secondIdentifier)
        XCTAssertEqual(list.vaults.count, 1)
        XCTAssertEqual(list.vaults.first?.location, refreshedLocation)
        XCTAssertEqual(list.vaults.first?.lastOpenedDate, Date(timeIntervalSince1970: 20))
    }

    func testTellsAVaultsIdentifierBeforeRecordingIt() throws {
        var list = VaultList()
        XCTAssertNil(list.existingIdentifier(location: physicsLocation, path: physicsPath))
        let newIdentifier = UUID()
        XCTAssertEqual(list.recordOpening(identifier: newIdentifier, name: "Physics", location: physicsLocation, path: physicsPath, at: .now), newIdentifier,
                       "A new vault keeps the identifier chosen for it.")
        XCTAssertEqual(list.existingIdentifier(location: VaultLocation(anchor: .bookmark(Data("other".utf8))), path: physicsPath), newIdentifier)
        XCTAssertEqual(list.existingIdentifier(identifier: newIdentifier, location: physicsLocation, path: "/Elsewhere"), newIdentifier)
        XCTAssertEqual(list.vaults.count, 1)
    }

    func testReopeningByIdentifierFollowsAMovedFolder() throws {
        var list = VaultList()
        let identifier = list.recordOpening(name: "Physics", location: physicsLocation, path: physicsPath, at: .now)
        list.recordOpening(identifier: identifier, name: "Physics 2026", location: physicsLocation, path: "/Users/student/Archive/Physics 2026", at: .now)
        XCTAssertEqual(list.vaults.count, 1)
        XCTAssertEqual(list.vault(withIdentifier: identifier)?.name, "Physics 2026")
        XCTAssertEqual(list.vault(withIdentifier: identifier)?.lastKnownPath, "/Users/student/Archive/Physics 2026")
    }

    // MARK: A new vault where an older one was

    private func identity(_ fileNumber: UInt64) -> VaultFolderIdentity {
        VaultFolderIdentity(volume: "0A1B2C3D-0000-0000-0000-000000000000", fileNumber: fileNumber, createdSecond: 1_700_000_000)
    }

    func testAVaultFollowsItsMovedFolderAsANewOneIsMadeAtItsPlace() throws {
        var list = VaultList()
        let older = list.recordOpening(name: "Physics", location: physicsLocation, path: physicsPath, folderIdentity: identity(1), at: .now)
        XCTAssertEqual(list.vaults(lastSeenAt: "/Users/student/documents/physics", or: VaultLocation(anchor: .applicationDocuments)).map(\.id), [older],
                       "Most disks take other capitals for the same folder.")
        let movedLocation = VaultLocation(anchor: .bookmark(Data("moved".utf8)))
        list.follow(try XCTUnwrap(list.vault(withIdentifier: older)), to: movedLocation, path: "/Archive/Physics 2025", folderIdentity: identity(1))
        XCTAssertEqual(list.vault(withIdentifier: older)?.name, "Physics 2025")
        XCTAssertEqual(list.vault(withIdentifier: older)?.location, movedLocation)

        let newer = list.recordOpening(name: "Physics", location: physicsLocation, path: physicsPath, folderIdentity: identity(2), at: .now)
        XCTAssertNotEqual(newer, older)
        XCTAssertEqual(list.vaults.count, 2)
        XCTAssertNil(list.vaultsThatGaveWay)
    }

    func testAVaultThatGaveWayIsTheSameVaultOnceItsFolderOpensAgain() throws {
        var list = VaultList()
        let older = list.recordOpening(name: "Physics", location: physicsLocation, path: physicsPath, folderIdentity: identity(1), at: .now)
        list.setLastOpenedDocument(try VaultPath("Optics.md"), inVault: older)
        list.giveWay(try XCTUnwrap(list.vault(withIdentifier: older)))
        XCTAssertTrue(list.vaults.isEmpty)
        let newer = list.recordOpening(name: "Physics", location: physicsLocation, path: physicsPath, folderIdentity: identity(2), at: .now)
        XCTAssertNotEqual(newer, older)

        let storedList = try JSONDecoder().decode(VaultList.self, from: JSONEncoder().encode(list))
        XCTAssertEqual(storedList, list)
        let returning = list.recordOpening(name: "Physics", location: VaultLocation(anchor: .bookmark(Data("moved".utf8))), path: "/Archive/Physics",
                                           folderIdentity: identity(1), at: .now)
        XCTAssertEqual(returning, older)
        XCTAssertEqual(list.vault(withIdentifier: older)?.lastOpenedDocument, try VaultPath("Optics.md"))
        XCTAssertEqual(Set(list.vaults.map(\.id)), [older, newer])
        XCTAssertNil(list.vaultsThatGaveWay)
    }

    /// Moved back over the place of the newer vault, whose own folder went elsewhere: one place never has two vaults.
    func testAVaultBackAtItsOldPlaceTakesTheNewersTurn() throws {
        var list = VaultList()
        let older = list.recordOpening(name: "Physics", location: physicsLocation, path: physicsPath, folderIdentity: identity(1), at: .now)
        list.giveWay(try XCTUnwrap(list.vault(withIdentifier: older)))
        let newer = list.recordOpening(name: "Physics", location: physicsLocation, path: physicsPath, folderIdentity: identity(2), at: .now)

        XCTAssertEqual(list.recordOpening(name: "Physics", location: physicsLocation, path: physicsPath, folderIdentity: identity(1), at: .now), older)
        XCTAssertEqual(list.vaults.map(\.id), [older])
        XCTAssertEqual(list.vaultsThatGaveWay?.map(\.id), [newer])
    }

    /// The newer vault thrown away and the older one's folder given its name back: the newer one's entry leads there, and what
    /// is kept for the newer one was offered for the older one's notes.
    func testAVaultsOwnFolderAtTheNewersPlaceOpensAsItselfWhicheverIsAskedFor() {
        var list = VaultList()
        let older = list.recordOpening(name: "Old", location: VaultLocation(anchor: .bookmark(Data("moved".utf8))), path: "/Archive/Old",
                                       folderIdentity: identity(1), at: .now)
        let newer = list.recordOpening(name: "Physics", location: physicsLocation, path: physicsPath, folderIdentity: identity(2), at: .now)

        XCTAssertEqual(list.existingIdentifier(identifier: newer, location: physicsLocation, path: physicsPath, folderIdentity: identity(1)), older)
        XCTAssertEqual(list.recordOpening(identifier: newer, name: "Physics", location: physicsLocation, path: physicsPath,
                                          folderIdentity: identity(1), at: .now), older)
        XCTAssertEqual(list.vaults.map(\.id), [older])
        XCTAssertEqual(list.vaultsThatGaveWay?.map(\.folderIdentity), [identity(2)], "It is known again once its folder is put back.")
        // A folder no vault is known to be is still the vault asked for, as after a restore from a backup.
        XCTAssertEqual(list.recordOpening(identifier: older, name: "Physics", location: physicsLocation, path: physicsPath,
                                          folderIdentity: identity(3), at: .now), older)
    }

    /// An earlier build knew no folder's identity: whether its vault at this place is the returning one is not known, and it
    /// has newer copies. Neither goes from the list.
    func testAVaultOfAnEarlierBuildStaysListedBesideTheOneThatReturnsToItsPlace() throws {
        var list = VaultList()
        let older = list.recordOpening(name: "Physics", location: physicsLocation, path: physicsPath, folderIdentity: identity(1), at: .now)
        list.giveWay(try XCTUnwrap(list.vault(withIdentifier: older)))
        let ofEarlierBuild = list.recordOpening(name: "Physics", location: physicsLocation, path: "/Archive/Physics", at: .now)

        XCTAssertEqual(list.recordOpening(name: "Physics", location: physicsLocation, path: "/Archive/Physics", folderIdentity: identity(1), at: .now), older)
        XCTAssertEqual(Set(list.vaults.map(\.id)), [older, ofEarlierBuild])
        XCTAssertEqual(list.recordOpening(identifier: ofEarlierBuild, name: "Physics", location: physicsLocation, path: "/Archive/Physics",
                                          folderIdentity: identity(1), at: .now), ofEarlierBuild)
    }

    /// A folder restored from a backup, or copied there by hand, is another folder to the disk.
    func testAnotherFolderFoundAtAVaultsPlaceIsStillTheVault() {
        var list = VaultList()
        let identifier = list.recordOpening(name: "Physics", location: physicsLocation, path: physicsPath, folderIdentity: identity(1), at: .now)
        XCTAssertEqual(list.recordOpening(name: "Physics", location: VaultLocation(anchor: .bookmark(Data("picked".utf8))), path: physicsPath,
                                          folderIdentity: identity(2), at: .now), identifier)
        XCTAssertEqual(list.vaults.map(\.folderIdentity), [identity(2)])
    }

    func testAFolderIsKnownByItsNumberWhereverItMoves() throws {
        let vault = try TemporaryVault.make(prefix: "VaultFolderIdentity", files: ["Fresh/Note.md": "text"], for: self).root
        let folder = vault.appendingPathComponent("Fresh", isDirectory: true), movedFolder = vault.appendingPathComponent("Moved", isDirectory: true)
        let folderIdentity = try XCTUnwrap(VaultFolderIdentity.read(folder))
        try FileManager.default.moveItem(at: folder, to: movedFolder)
        XCTAssertNil(VaultFolderIdentity.read(folder))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        XCTAssertEqual(VaultFolderIdentity.read(movedFolder), folderIdentity)
        XCTAssertNotEqual(VaultFolderIdentity.read(folder), folderIdentity)
    }

    func testVaultsSortByNameAndRestoreTheMostRecent() throws {
        var list = VaultList()
        list.recordOpening(name: "physics", location: physicsLocation, path: physicsPath, at: Date(timeIntervalSince1970: 30))
        list.recordOpening(name: "Chemistry", location: VaultLocation(anchor: .applicationDocuments, relativePath: "Chemistry"), path: "/container/Documents/Chemistry", at: Date(timeIntervalSince1970: 50))
        list.recordOpening(name: "Biology 10", location: VaultLocation(anchor: .bookmark(Data("b10".utf8))), path: "/b10", at: Date(timeIntervalSince1970: 40))
        list.recordOpening(name: "Biology 9", location: VaultLocation(anchor: .bookmark(Data("b9".utf8))), path: "/b9", at: Date(timeIntervalSince1970: 20))
        XCTAssertEqual(list.sortedByName.map(\.name), ["Biology 9", "Biology 10", "Chemistry", "physics"])
        XCTAssertEqual(list.mostRecentlyOpened?.name, "Chemistry")
    }

    func testLastDocumentAndRemovalAreStoredWithTheList() throws {
        var list = VaultList()
        let identifier = list.recordOpening(name: "Physics", location: physicsLocation, path: physicsPath, at: .now)
        list.setLastOpenedDocument(try VaultPath("Lectures/Optics.md"), inVault: identifier)
        let decoded = try JSONDecoder().decode(VaultList.self, from: JSONEncoder().encode(list))
        XCTAssertEqual(decoded, list)
        XCTAssertEqual(decoded.vault(withIdentifier: identifier)?.lastOpenedDocument, try VaultPath("Lectures/Optics.md"))
        list.remove(identifier)
        XCTAssertTrue(list.vaults.isEmpty)
    }

    func testNewVaultNamesMustBeOrdinaryVisibleFolderNames() throws {
        XCTAssertEqual(try VaultList.validatedFolderName("  Physics 2026 "), "Physics 2026")
        for invalidName in ["", "   ", ".hidden", "Physics/Optics", "Physics:Optics", "Line\nbreak"] {
            XCTAssertThrowsError(try VaultList.validatedFolderName(invalidName), invalidName)
        }
    }

    func testLocationsReadAsTheFilesApp() throws {
        func vault(at path: String, location: VaultLocation? = nil) -> KnownVault {
            KnownVault(id: UUID(), name: (path as NSString).lastPathComponent, location: location ?? physicsLocation, lastKnownPath: path, lastOpenedDate: .now)
        }
        XCTAssertEqual(VaultList.readableLocation(of: vault(at: "/private/var/mobile/Library/Mobile Documents/iCloud~md~obsidian/Documents/Physics"), deviceName: "iPad"), "iCloud Drive › Obsidian")
        XCTAssertEqual(VaultList.readableLocation(of: vault(at: "/private/var/mobile/Library/Mobile Documents/com~apple~CloudDocs/School/Physics"), deviceName: "iPad"), "iCloud Drive › School")
        XCTAssertEqual(VaultList.readableLocation(of: vault(at: "/private/var/mobile/Containers/Shared/AppGroup/1234/File Provider Storage/Physics"), deviceName: "iPad"), "Files")
        XCTAssertEqual(VaultList.readableLocation(of: vault(at: "/private/var/mobile/Containers/Shared/AppGroup/1234/File Provider Storage/Repositories/Physics"), deviceName: "iPad"), "Files › Repositories")
        XCTAssertEqual(VaultList.readableLocation(of: vault(at: "/var/mobile/Containers/Data/Application/5678/Documents/Physics", location: VaultLocation(anchor: .applicationDocuments, relativePath: "Physics")), deviceName: "iPhone"), "On My iPhone › Graphite")
        XCTAssertEqual(VaultList.readableLocation(of: vault(at: "/Volumes/Studies/Physics"), deviceName: "Mac"), "/Volumes/Studies")
        let iCloudPath = "/private/var/mobile/Library/Mobile Documents/iCloud~com~graphite~study/Documents/Courses/Physics"
        XCTAssertEqual(VaultList.readableLocation(of: vault(at: iCloudPath, location: VaultLocation(anchor: .applicationICloudDocuments, relativePath: "Courses/Physics")), deviceName: "iPad"), "iCloud Drive › Graphite › Courses")
        XCTAssertEqual(VaultList.readableLocation(of: vault(at: "/x/Physics", location: VaultLocation(anchor: .applicationICloudDocuments, relativePath: "Physics")), deviceName: "Mac"), "iCloud Drive › Graphite")
        // A folder picked inside Graphite's iCloud folder is bookmarked, and named as Files names it.
        XCTAssertEqual(VaultList.readableLocation(of: vault(at: iCloudPath), deviceName: "iPad"), "iCloud Drive › Graphite › Courses")
    }
}
