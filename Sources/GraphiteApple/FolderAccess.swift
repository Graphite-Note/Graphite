/**
 * File: FolderAccess.swift
 * ------------------------
 * Layer: Apple
 * Description: Finds and opens vault folders, and watches a vault for changes other apps and windows make, telling
 *              Graphite's own writes apart when macOS reports them too.
 *
 * Authors: Bahey Shalash
 * Version: 0.10
 * Date: 25/12/2026
 */

import Foundation
import Synchronization
import GraphiteCore

/// Keeps a vault folder readable and writable while it is open. The security scope may
/// belong to a folder that contains the vault, when the vault was created inside it.
/// Immutable, so it can be created off the main thread; access ends when it is released.
public final class FolderAccess: Sendable {
    /// The vault folder.
    public let root: URL
    /// Which folder it is, read here since access is created off the main thread; nil when unknown.
    public let folderIdentity: VaultFolderIdentity?
    private let scopedFolder: URL
    private let isScoped: Bool

    public init(root: URL, scopedFolder: URL? = nil) {
        self.root = root
        self.scopedFolder = scopedFolder ?? root
        isScoped = self.scopedFolder.startAccessingSecurityScopedResource()
        folderIdentity = VaultFolderIdentity.read(root)
    }

    deinit { if isScoped { scopedFolder.stopAccessingSecurityScopedResource() } }
}

/// Where the folder of a vault was found that is no longer where Graphite last saw it.
public struct MovedVaultFolder: Sendable {
    public let root: URL
    /// What finds it there from now on; nil in the Trash, where no vault opens.
    public let location: VaultLocation?
    public let identity: VaultFolderIdentity
}

/// Turns saved vault locations into folder access, and folders into saved locations.
/// It holds no state, so resolving a location can run off the main thread.
public enum VaultLocator {
    /// The location to remember for a folder the user picked. A folder inside Graphite's
    /// own Documents folder, or that folder itself, is remembered by its path there, because
    /// iOS moves the app's container, and with it that folder, when the app is updated.
    public static func location(forPickedFolder folder: URL, applicationDocumentsFolder: URL? = nil) throws -> VaultLocation {
        let isScoped = folder.startAccessingSecurityScopedResource()
        defer { if isScoped { folder.stopAccessingSecurityScopedResource() } }
        if let location = try locationInsideApplicationFolders(of: folder, applicationDocumentsFolder: applicationDocumentsFolder, applicationICloudDocumentsFolder: nil) {
            return location
        }
        return VaultLocation(anchor: .bookmark(try bookmarkData(for: folder)))
    }

    /// `folder`'s place by path inside one of Graphite's own folders, or nil outside them.
    private static func locationInsideApplicationFolders(
        of folder: URL, applicationDocumentsFolder: URL?, applicationICloudDocumentsFolder: URL?
    ) throws -> VaultLocation? {
        #if !os(macOS)
        if let relativePath = relativePath(of: folder, inside: try applicationDocumentsFolder ?? Self.applicationDocumentsFolder()) {
            return VaultLocation(anchor: .applicationDocuments, relativePath: relativePath)
        }
        #endif
        if let applicationICloudDocumentsFolder, let relativePath = relativePath(of: folder, inside: applicationICloudDocumentsFolder) {
            return VaultLocation(anchor: .applicationICloudDocuments, relativePath: relativePath)
        }
        return nil
    }

    /// `folder`'s path inside `enclosingFolder`: empty for `enclosingFolder` itself, and nil
    /// for a folder outside it.
    static func relativePath(of folder: URL, inside enclosingFolder: URL) -> String? {
        let enclosingPath = enclosingFolder.standardizedFileURL.resolvingSymlinksInPath().path
        let folderPath = folder.standardizedFileURL.resolvingSymlinksInPath().path
        if folderPath == enclosingPath { return "" }
        guard folderPath.hasPrefix(enclosingPath + "/") else { return nil }
        return String(folderPath.dropFirst(enclosingPath.count + 1))
    }

    /// `access(_:)` run off the main thread. Resolving a bookmark to a file provider's folder
    /// can wait on that provider, which may still be starting at launch.
    public static func accessInBackground(_ location: VaultLocation) async throws -> (access: FolderAccess, refreshedLocation: VaultLocation?) {
        try await Task.detached(priority: .userInitiated) { try access(location) }.value
    }

    /// Access to the vault's folder, and a replacement location when the saved bookmark
    /// has gone stale (the folder moved), so the next launch still finds it. Blocks while
    /// iCloud or a file provider answers, so it runs off the main thread.
    /// `applicationICloudDocumentsFolder`, when given, stands for Graphite's iCloud Drive folder.
    public static func access(
        _ location: VaultLocation, applicationICloudDocumentsFolder: URL? = nil
    ) throws -> (access: FolderAccess, refreshedLocation: VaultLocation?) {
        let (anchorFolder, isStale) = try resolvedAnchor(of: location, applicationICloudDocumentsFolder: applicationICloudDocumentsFolder)
        let root = location.relativePath.isEmpty ? anchorFolder : anchorFolder.appendingPathComponent(location.relativePath, isDirectory: true)
        // A bookmark follows a folder thrown away into the Trash, where notes written on would go when it is emptied.
        guard !isInTrash(root) else { throw VaultFolderProblem.isInTheTrash(folderName: root.lastPathComponent) }
        let access = FolderAccess(root: root, scopedFolder: anchorFolder)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw GraphiteError.unavailable("Graphite can't find the folder “\(root.lastPathComponent)”. It may have been moved, renamed, or deleted, or its storage may be unavailable. Open it again with Open Folder as Vault.")
        }
        var refreshedLocation: VaultLocation?
        if isStale, let bookmark = try? bookmarkData(for: anchorFolder) {
            refreshedLocation = VaultLocation(anchor: .bookmark(bookmark), relativePath: location.relativePath)
        }
        return (access, refreshedLocation)
    }

    /// Where `location` leads once its vault's folder was moved or renamed to `newFolder`. A vault Graphite made is
    /// found by its name inside the folder chosen for it, so a new name has to be written down; a bookmark of the
    /// vault's folder itself follows it. Blocks as `access(_:)` does.
    public static func location(_ location: VaultLocation, afterMoveTo newFolder: URL, applicationICloudDocumentsFolder: URL? = nil) throws -> VaultLocation {
        guard !location.relativePath.isEmpty else { return location }
        // A vault thrown away is not followed into the Trash.
        guard !isInTrash(newFolder) else { return location }
        let anchorFolder = try resolvedAnchor(of: location, applicationICloudDocumentsFolder: applicationICloudDocumentsFolder).folder
        let anchorAccess = FolderAccess(root: anchorFolder)
        return try withExtendedLifetime(anchorAccess) {
            if let relativePath = relativePath(of: newFolder, inside: anchorFolder) {
                return VaultLocation(anchor: location.anchor, relativePath: relativePath)
            }
            return VaultLocation(anchor: .bookmark(try bookmarkData(for: newFolder)))
        }
    }

    /// Where the folder of a vault last seen elsewhere is now, asked before a new vault is made at that place: once a
    /// folder is there, macOS takes it for the one a bookmark was made of. Nil when it is not found. Blocks as
    /// `access(_:)` does, but neither connects a disk nor asks for a password.
    public static func movedFolder(of location: VaultLocation, applicationICloudDocumentsFolder: URL? = nil) -> MovedVaultFolder? {
        guard let anchorFolder = try? resolvedAnchor(of: location, applicationICloudDocumentsFolder: applicationICloudDocumentsFolder,
                                                     waitsForDisks: false).folder else { return nil } // Gone, or its disk is.
        let root = location.relativePath.isEmpty ? anchorFolder : anchorFolder.appendingPathComponent(location.relativePath, isDirectory: true)
        let access = FolderAccess(root: root, scopedFolder: anchorFolder)
        guard let folderIdentity = access.folderIdentity else { return nil }
        guard !isInTrash(root) else { return MovedVaultFolder(root: root, location: nil, identity: folderIdentity) }
        guard case .bookmark = location.anchor else { return MovedVaultFolder(root: root, location: location, identity: folderIdentity) }
        let newBookmark = withExtendedLifetime(access) { try? bookmarkData(for: anchorFolder) } // Not to be had: the folder has to be picked again.
        let newLocation = newBookmark.map { bookmark in VaultLocation(anchor: .bookmark(bookmark), relativePath: location.relativePath) }
        return MovedVaultFolder(root: root, location: newLocation, identity: folderIdentity)
    }

    /// Where a vault's folder is now, found without opening it, so a file can be told to be in it though the folder was
    /// moved or renamed while Graphite was closed. It is the folder `access(_:)` would open: macOS looks at the folder's
    /// old place first, so one put there since is the vault. Nil when only the
    /// place last seen is known: a disk that is not connected, a folder that is gone, and on the iPad and the iPhone a
    /// folder of iCloud Drive or another app, whose app may take seconds to answer. Runs off the main thread.
    public static func currentFolder(of location: VaultLocation) -> URL? {
        let anchorFolder: URL?
        switch location.anchor {
        case .applicationDocuments:
            // An update of the app moves its container, and with it every vault kept there.
            anchorFolder = try? applicationDocumentsFolder() // Unknown: the place last seen stands.
        case .applicationICloudDocuments:
            anchorFolder = nil
        case .bookmark(let bookmark):
            #if os(macOS)
            var isStale = false
            let options: URL.BookmarkResolutionOptions = [.withSecurityScope, .withoutUI, .withoutMounting]
            // Not found: the place last seen stands.
            anchorFolder = try? URL(resolvingBookmarkData: bookmark, options: options, relativeTo: nil, bookmarkDataIsStale: &isStale) // As above.
            #else
            anchorFolder = nil
            #endif
        }
        guard !location.relativePath.isEmpty else { return anchorFolder }
        return anchorFolder?.appendingPathComponent(location.relativePath, isDirectory: true)
    }

    /// Whether `folder` lies in a trash: the person's own, iCloud Drive's (`.Trash`) or another disk's (`.Trashes`).
    static func isInTrash(_ folder: URL) -> Bool {
        folder.pathComponents.contains { component in component == ".Trash" || component == ".Trashes" }
    }

    /// The folder a location starts from, and whether its bookmark has gone stale.
    /// - Parameter waitsForDisks: Whether a disk or server that is not connected may be connected first, which can ask for a password.
    private static func resolvedAnchor(of location: VaultLocation, applicationICloudDocumentsFolder: URL?,
                                       waitsForDisks: Bool = true) throws -> (folder: URL, isStale: Bool) {
        switch location.anchor {
        case .applicationDocuments:
            return (try applicationDocumentsFolder(), false)
        case .applicationICloudDocuments:
            return (try ApplicationICloudFolder.requiredFolder(applicationICloudDocumentsFolder ?? ApplicationICloudFolder.documentsFolder()), false)
        case .bookmark(let bookmark):
            var isStale = false
            var options: URL.BookmarkResolutionOptions = waitsForDisks ? [] : [.withoutUI, .withoutMounting]
            #if os(macOS)
            options.insert(.withSecurityScope)
            #endif
            let folder = try URL(resolvingBookmarkData: bookmark, options: options, relativeTo: nil, bookmarkDataIsStale: &isStale)
            return (folder, isStale)
        }
    }

    /// Creates an empty folder for a new vault inside `parentFolder`, or inside Graphite's
    /// own Documents folder when it is nil. Nothing else is written; like Obsidian, any
    /// settings folder appears only once a setting is changed. `applicationDocumentsFolder`,
    /// when given, stands for Graphite's Documents folder; `applicationICloudDocumentsFolder`
    /// is Graphite's iCloud Drive folder, found beforehand off the main thread, so a vault
    /// made in it is remembered by its path there.
    public static func createVaultFolder(
        named proposedName: String, in parentFolder: URL?, applicationDocumentsFolder: URL? = nil, applicationICloudDocumentsFolder: URL? = nil
    ) throws -> VaultLocation {
        let isScoped = parentFolder?.startAccessingSecurityScopedResource() ?? false
        defer { if isScoped { parentFolder?.stopAccessingSecurityScopedResource() } }
        // Decided before the folder exists, so a failure here leaves no empty folder behind
        // that would make a second attempt with the same name fail.
        let (enclosingFolder, name, vaultLocation) = try placeOfNewVault(
            named: proposedName, in: parentFolder,
            applicationDocumentsFolder: applicationDocumentsFolder, applicationICloudDocumentsFolder: applicationICloudDocumentsFolder
        )
        let vaultFolder = enclosingFolder.appendingPathComponent(name, isDirectory: true)
        guard !FileManager.default.fileExists(atPath: vaultFolder.path) else {
            throw GraphiteError.invalidFile("“\(enclosingFolder.lastPathComponent)” already contains an item named “\(name)”. Choose another name, or open that folder as a vault.")
        }
        try AtomicFileWriter().createDirectory(at: vaultFolder)
        return vaultLocation
    }

    /// Where `createVaultFolder` makes a vault of this name, with nothing made yet.
    public static func placeOfNewVault(
        named proposedName: String, in parentFolder: URL?, applicationDocumentsFolder: URL? = nil, applicationICloudDocumentsFolder: URL? = nil
    ) throws -> (enclosingFolder: URL, name: String, location: VaultLocation) {
        let name = try VaultList.validatedFolderName(proposedName)
        let isScoped = parentFolder?.startAccessingSecurityScopedResource() ?? false
        defer { if isScoped { parentFolder?.stopAccessingSecurityScopedResource() } }
        let enclosingFolder = try parentFolder ?? applicationDocumentsFolder ?? Self.applicationDocumentsFolder()
        let vaultLocation = try location(
            forVaultNamed: name, in: parentFolder,
            applicationDocumentsFolder: applicationDocumentsFolder, applicationICloudDocumentsFolder: applicationICloudDocumentsFolder
        )
        return (enclosingFolder, name, vaultLocation)
    }

    private static func location(
        forVaultNamed name: String, in parentFolder: URL?, applicationDocumentsFolder: URL?, applicationICloudDocumentsFolder: URL?
    ) throws -> VaultLocation {
        guard let parentFolder else { return VaultLocation(anchor: .applicationDocuments, relativePath: name) }
        // Remembered by path for the same reason as a picked folder inside Graphite's folders.
        if let parentLocation = try locationInsideApplicationFolders(
            of: parentFolder, applicationDocumentsFolder: applicationDocumentsFolder, applicationICloudDocumentsFolder: applicationICloudDocumentsFolder
        ) {
            let parentPath = parentLocation.relativePath
            return VaultLocation(anchor: parentLocation.anchor, relativePath: parentPath.isEmpty ? name : parentPath + "/" + name)
        }
        // The bookmark is for the folder the user granted, which reliably carries its
        // permission across launches; the vault is found inside it by name.
        return VaultLocation(anchor: .bookmark(try bookmarkData(for: parentFolder)), relativePath: name)
    }

    /// Graphite's Documents folder, which the Files app lists under Graphite's name.
    public static func applicationDocumentsFolder() throws -> URL {
        try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    }

    private static func bookmarkData(for folder: URL) throws -> Data {
        #if os(macOS)
        try folder.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        #else
        try folder.bookmarkData(options: [.minimalBookmark], includingResourceValuesForKeys: nil, relativeTo: nil)
        #endif
    }
}

/// Foundation invokes the callbacks on the serial operation queue, and reads
/// `presentedItemURL` from any thread. The vault's current URL is the only mutable state,
/// and it is guarded by a mutex; the callbacks and the queue never change. No document
/// state is accessed here. Consumers hop to their actor.
public final class VaultMonitor: NSObject, NSFilePresenter, OwnWriteRecording, @unchecked Sendable {
    public var presentedItemURL: URL? { vaultURL.withLock { url in url } }
    public let presentedItemOperationQueue: OperationQueue
    private let vaultURL: Mutex<URL>
    private let onChange: @Sendable (URL?) -> Void
    private let onVaultMove: (@Sendable (URL?) -> Void)?
    private let onItemMove: (@Sendable (URL, URL) -> Void)?
    private let onOwnSettingsWrite: (@Sendable (URL) -> Void)?
    /// What Graphite's own writes left, by the file's path, kept for `ownWriteMemory`.
    private let ownWrites = Mutex<[String: OwnWrite]>([:])
    private let currentTime: @Sendable () -> ContinuousClock.Instant

    private struct OwnWrite {
        let fingerprint: FileWriteFingerprint
        let recordedTime: ContinuousClock.Instant
    }

    /// How long a write is remembered. macOS's report of a write comes about a second after it
    /// (HUNT-368), later under load; a write by another app afterwards changes the file and is
    /// reported whatever this is.
    static let ownWriteMemory: Duration = .seconds(30)
    /// `onChange` receives changed items inside the vault. `onVaultMove` receives the vault
    /// folder's new URL when it is moved or renamed, or nil when it is deleted; changes
    /// inside it keep being reported at its new place. `onItemMove` receives an item's old
    /// and new URLs when another app or window moved it, besides both being changes.
    /// `onOwnSettingsWrite` receives a settings file of the vault that Graphite itself wrote through this monitor.
    /// `currentTime` dates Graphite's own writes, for `ownWriteMemory`.
    public init(root: URL, onChange: @escaping @Sendable (URL?) -> Void, onVaultMove: (@Sendable (URL?) -> Void)? = nil,
                onItemMove: (@Sendable (URL, URL) -> Void)? = nil, onOwnSettingsWrite: (@Sendable (URL) -> Void)? = nil,
                currentTime: @escaping @Sendable () -> ContinuousClock.Instant = { ContinuousClock().now }) {
        vaultURL = Mutex(root)
        self.currentTime = currentTime
        self.onChange = onChange
        self.onVaultMove = onVaultMove
        self.onItemMove = onItemMove
        self.onOwnSettingsWrite = onOwnSettingsWrite
        let operationQueue = OperationQueue()
        operationQueue.maxConcurrentOperationCount = 1
        // A coordinated deletion, from this process or another, waits until the presenter has
        // accommodated it on this queue, so the queue runs at the priority of saves and deletions
        // rather than below them; its callbacks only hand the change on (HUNT-316).
        operationQueue.qualityOfService = .userInitiated
        presentedItemOperationQueue = operationQueue
        super.init()
        NSFileCoordinator.addFilePresenter(self)
    }
    public func stop() { NSFileCoordinator.removeFilePresenter(self) }
    public func presentedItemDidChange() { onChange(presentedItemURL) }
    public func presentedItemDidMove(to newURL: URL) {
        vaultURL.withLock { url in url = newURL }
        onVaultMove?(newURL)
    }
    public func accommodatePresentedItemDeletion(completionHandler: @escaping (Error?) -> Void) {
        onVaultMove?(nil); completionHandler(nil)
    }
    public func presentedSubitemDidChange(at url: URL) { report(url) }
    public func presentedSubitemDidAppear(at url: URL) { report(url) }
    public func presentedSubitem(at oldURL: URL, didMoveTo newURL: URL) {
        if !Self.isGraphiteStagingFile(oldURL), !Self.isGraphiteStagingFile(newURL) { onItemMove?(oldURL, newURL) }
        report(oldURL)
        report(newURL)
    }
    public func accommodatePresentedSubitemDeletion(at url: URL, completionHandler: @escaping (Error?) -> Void) {
        report(url); completionHandler(nil)
    }
    // A file provider keeping a conflict version of a file, or letting one go, changes
    // what Graphite shows for that file, though its contents may be the same: as Graphite's own
    // save left them, when that save is the one another device's edit met.
    public func presentedSubitem(at url: URL, didGain version: NSFileVersion) { reportVersions(of: url) }
    public func presentedSubitem(at url: URL, didLose version: NSFileVersion) { reportVersions(of: url) }
    public func presentedSubitem(at url: URL, didResolve version: NSFileVersion) { reportVersions(of: url) }

    private func reportVersions(of url: URL) {
        guard !Self.isGraphiteStagingFile(url) else { return }
        onChange(url)
    }

    private func report(_ url: URL) {
        guard !Self.isGraphiteStagingFile(url), !isOwnWrite(url) else { return }
        onChange(url)
    }

    public func recordOwnWrite(at url: URL) {
        if VaultStore.isSettingsFile(url) { onOwnSettingsWrite?(url) }
        guard let fingerprint = FileWriteFingerprint.read(url) else { return }
        let now = currentTime()
        ownWrites.withLock { writes in
            writes = writes.filter { _, write in now - write.recordedTime < Self.ownWriteMemory }
            writes[Self.recordKey(url)] = OwnWrite(fingerprint: fingerprint, recordedTime: now)
        }
    }

    /// Whether the file at `url` is as Graphite's own recent write left it. The record stays, as
    /// macOS may report one write more than once, until a report finds the file gone or another: put back
    /// as it was, from the Trash or a renamed folder, it is another app's change.
    private func isOwnWrite(_ url: URL) -> Bool {
        let key = Self.recordKey(url)
        guard let write = ownWrites.withLock({ writes in writes[key] }),
              currentTime() - write.recordedTime < Self.ownWriteMemory else { return false }
        if FileWriteFingerprint.read(url) == write.fingerprint { return true }
        ownWrites.withLock { writes in
            if writes[key]?.fingerprint == write.fingerprint { writes[key] = nil } // Not one written since.
        }
        return false
    }

    /// The path a record is kept by: macOS may report `/private/var/…` for a write made at `/var/…`.
    private static func recordKey(_ url: URL) -> String { url.resolvingSymlinksInPath().standardizedFileURL.path }

    /// Graphite's atomic writes stage content in a hidden `.<UUID>.tmp` file next to the
    /// destination (`AtomicFileWriter.replace`). That staging is not coordinated, and on
    /// macOS presenters hear about it anyway; it is never vault content.
    static func isGraphiteStagingFile(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        let stagingSuffix = ".tmp"
        guard name.hasPrefix("."), name.hasSuffix(stagingSuffix) else { return false }
        return UUID(uuidString: String(name.dropFirst().dropLast(stagingSuffix.count))) != nil
    }
}
