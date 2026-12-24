import XCTest
import GraphiteCore
@testable import GraphiteApple

@MainActor
final class VaultLocatorTests: XCTestCase {
    private var parentFolder: URL!

    override func setUp() async throws {
        parentFolder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: parentFolder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: parentFolder)
    }

    func testNewVaultIsAnEmptyFolderFoundAgainThroughItsParent() throws {
        let location = try VaultLocator.createVaultFolder(named: " Physics ", in: parentFolder)
        XCTAssertEqual(location.relativePath, "Physics")
        let vaultFolder = parentFolder.appendingPathComponent("Physics")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: vaultFolder.path), [])
        let reopened = try VaultLocator.access(location)
        XCTAssertEqual(reopened.access.root.standardizedFileURL.resolvingSymlinksInPath(), vaultFolder.standardizedFileURL.resolvingSymlinksInPath())
    }

    func testNewVaultNeverReusesAnExistingItem() throws {
        try FileManager.default.createDirectory(at: parentFolder.appendingPathComponent("Physics"), withIntermediateDirectories: false)
        try Data("notes".utf8).write(to: parentFolder.appendingPathComponent("Physics/Optics.md"))
        XCTAssertThrowsError(try VaultLocator.createVaultFolder(named: "Physics", in: parentFolder))
        XCTAssertThrowsError(try VaultLocator.createVaultFolder(named: ".hidden", in: parentFolder))
        XCTAssertEqual(try String(contentsOf: parentFolder.appendingPathComponent("Physics/Optics.md"), encoding: .utf8), "notes")
    }

    func testPickedFolderIsFollowedWhenRenamedAndReportedWhenDeleted() throws {
        let vaultFolder = parentFolder.appendingPathComponent("Chemistry", isDirectory: true)
        try FileManager.default.createDirectory(at: vaultFolder, withIntermediateDirectories: false)
        let location = try VaultLocator.location(forPickedFolder: vaultFolder)
        XCTAssertEqual(try VaultLocator.access(location).access.root.lastPathComponent, "Chemistry")

        let renamedFolder = parentFolder.appendingPathComponent("Chemistry 2026", isDirectory: true)
        try FileManager.default.moveItem(at: vaultFolder, to: renamedFolder)
        XCTAssertEqual(try VaultLocator.access(location).access.root.lastPathComponent, "Chemistry 2026")

        try FileManager.default.removeItem(at: renamedFolder)
        XCTAssertThrowsError(try VaultLocator.access(location))
    }

    /// Asked before a new vault takes the place of a moved one, as a bookmark leads to whatever folder is at its old place first.
    func testTheMovedFolderOfAVaultIsFoundWhileItsOldPlaceIsEmpty() throws {
        let vaultFolder = parentFolder.appendingPathComponent("Chemistry", isDirectory: true)
        let trash = parentFolder.appendingPathComponent(".Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: vaultFolder, withIntermediateDirectories: false)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: false)
        let location = try VaultLocator.location(forPickedFolder: vaultFolder)
        let identity = try XCTUnwrap(VaultFolderIdentity.read(vaultFolder))

        let movedFolder = parentFolder.appendingPathComponent("Chemistry 2026", isDirectory: true)
        try FileManager.default.moveItem(at: vaultFolder, to: movedFolder)
        let found = try XCTUnwrap(VaultLocator.movedFolder(of: location))
        XCTAssertEqual(found.root.lastPathComponent, "Chemistry 2026")
        XCTAssertEqual(found.identity, identity)

        // The place it is given leads there also once another folder is at the old one.
        try FileManager.default.createDirectory(at: vaultFolder, withIntermediateDirectories: false)
        XCTAssertEqual(try VaultLocator.access(XCTUnwrap(found.location)).access.folderIdentity, identity)
        try FileManager.default.removeItem(at: vaultFolder)

        try FileManager.default.moveItem(at: movedFolder, to: trash.appendingPathComponent("Chemistry", isDirectory: true))
        let inTrash = try XCTUnwrap(VaultLocator.movedFolder(of: location))
        XCTAssertNil(inTrash.location, "No vault opens in the Trash.")
        XCTAssertEqual(inTrash.identity, identity, "Put back, it is known again.")

        try FileManager.default.removeItem(at: trash)
        XCTAssertNil(VaultLocator.movedFolder(of: location))
        XCTAssertNil(VaultLocator.movedFolder(of: VaultLocation(anchor: .bookmark(Data("no bookmark".utf8)))))
    }

    /// HUNT-674: a bookmark follows its folder into the Trash, where the vault went on opening, and what was
    /// written there went when the Trash was emptied.
    func testAVaultInTheTrashIsNotOpenedUntilItIsPutBack() throws {
        let vaultFolder = parentFolder.appendingPathComponent("Biology", isDirectory: true)
        let trash = parentFolder.appendingPathComponent(".Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: vaultFolder, withIntermediateDirectories: false)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: false)
        let location = try VaultLocator.location(forPickedFolder: vaultFolder)
        let trashedFolder = trash.appendingPathComponent("Biology", isDirectory: true)
        try FileManager.default.moveItem(at: vaultFolder, to: trashedFolder)

        XCTAssertThrowsError(try VaultLocator.access(location)) { error in
            XCTAssertEqual(error as? VaultFolderProblem, .isInTheTrash(folderName: "Biology"))
        }

        try FileManager.default.moveItem(at: trashedFolder, to: vaultFolder)
        XCTAssertEqual(try VaultLocator.access(location).access.root.lastPathComponent, "Biology")
    }

    /// Graphite's iCloud Drive folder: a vault made there is saved by its path, so another
    /// device finds it in its own copy of the container. A temporary folder stands for the
    /// container's Documents folder.
    func testVaultInGraphitesICloudFolderIsRememberedByItsPathAndFoundAgainThere() throws {
        let iCloudFolder = parentFolder.appendingPathComponent("iCloud~com~graphite~study/Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: iCloudFolder.appendingPathComponent("Courses"), withIntermediateDirectories: true)

        let topLevel = try VaultLocator.createVaultFolder(named: "Physics", in: iCloudFolder, applicationICloudDocumentsFolder: iCloudFolder)
        XCTAssertEqual(topLevel, VaultLocation(anchor: .applicationICloudDocuments, relativePath: "Physics"))
        let nested = try VaultLocator.createVaultFolder(named: "Optics", in: iCloudFolder.appendingPathComponent("Courses"), applicationICloudDocumentsFolder: iCloudFolder)
        XCTAssertEqual(nested, VaultLocation(anchor: .applicationICloudDocuments, relativePath: "Courses/Optics"))

        // Another device: the same relative path inside that device's container.
        let otherDeviceFolder = parentFolder.appendingPathComponent("Other device/Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: otherDeviceFolder.appendingPathComponent("Courses/Optics"), withIntermediateDirectories: true)
        let reopened = try VaultLocator.access(nested, applicationICloudDocumentsFolder: otherDeviceFolder)
        XCTAssertEqual(reopened.access.root.standardizedFileURL.resolvingSymlinksInPath(),
                       otherDeviceFolder.appendingPathComponent("Courses/Optics").standardizedFileURL.resolvingSymlinksInPath())
        XCTAssertNil(reopened.refreshedLocation)
    }

    /// Without the iCloud folder (no account, or iCloud Drive off for Graphite), a vault kept
    /// there says why it can't open.
    func testVaultInGraphitesICloudFolderSaysWhyWhenICloudIsUnavailable() throws {
        XCTAssertThrowsError(try ApplicationICloudFolder.requiredFolder(nil)) { error in
            XCTAssertEqual(error as? GraphiteError, .applicationICloudFolderUnavailable)
        }
        XCTAssertEqual(try ApplicationICloudFolder.requiredFolder(parentFolder), parentFolder)
    }

    func testVaultMadeBesideGraphitesICloudFolderIsBookmarked() throws {
        let iCloudFolder = parentFolder.appendingPathComponent("Container/Documents", isDirectory: true)
        let elsewhere = parentFolder.appendingPathComponent("Container/Documents Elsewhere", isDirectory: true)
        try FileManager.default.createDirectory(at: iCloudFolder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        let location = try VaultLocator.createVaultFolder(named: "Physics", in: elsewhere, applicationICloudDocumentsFolder: iCloudFolder)
        guard case .bookmark = location.anchor else { return XCTFail("A folder beside Graphite's iCloud folder is not inside it: \(location)") }
        XCTAssertEqual(location.relativePath, "Physics")
    }

    #if !os(macOS)
    func testFolderPickedInsideGraphitesFolderIsRememberedByItsPathThere() throws {
        let vaultFolder = parentFolder.appendingPathComponent("Courses/Physics", isDirectory: true)
        try FileManager.default.createDirectory(at: vaultFolder, withIntermediateDirectories: true)
        let location = try VaultLocator.location(forPickedFolder: vaultFolder, applicationDocumentsFolder: parentFolder)
        XCTAssertEqual(location, VaultLocation(anchor: .applicationDocuments, relativePath: "Courses/Physics"))
    }
    #endif
}
