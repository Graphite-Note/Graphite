/**
 * File: AddOnPackStore.swift
 * --------------------------
 * Layer: Apple
 * Description: Where add-on packs live on the device, and their download: several files at once, files already on the
 *              device taken instead of fetched, each file checked by its SHA-256.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

/// Where add-on packs live on the device and how they get there: each pack in a folder of its
/// own below Application Support (never in a vault), downloaded into a staging folder first
/// and moved into place only once every file's size and SHA-256 matched. The staging folder
/// keeps the files that arrived whole when a download stops, for the next try. A marker file names
/// the revision installed, so a folder left by an interrupted download, or the files of an
/// older revision, are never taken for the pack.
public struct AddOnPackStore: Sendable {
    /// The folder holding one folder per pack.
    public let packsFolder: URL
    /// The clock that times the pause before a file is asked for again.
    let clock: any ApplicationClock

    public init(packsFolder: URL, clock: any ApplicationClock = LiveApplicationClock()) {
        self.packsFolder = packsFolder
        self.clock = clock
    }

    /// The store in `applicationSupportFolder`, or in the system's Application Support folder.
    public static func inApplicationSupport(_ applicationSupportFolder: URL?) throws -> AddOnPackStore {
        let base = try applicationSupportFolder
            ?? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return AddOnPackStore(packsFolder: base.appendingPathComponent("Graphite/Add-ons", isDirectory: true))
    }

    static let markerFileName = ".graphite-installed"

    public enum InstallError: Error, Equatable {
        /// The server answered with something other than the file.
        case unexpectedResponse(fileName: String, statusCode: Int)
        /// The file arrived, but its size or SHA-256 is not the pack's.
        case fileDoesNotMatch(fileName: String)
    }

    public func folder(of pack: AddOnPack) -> URL {
        packsFolder.appendingPathComponent(pack.id, isDirectory: true)
    }

    func stagingFolder(of pack: AddOnPack) -> URL {
        packsFolder.appendingPathComponent(pack.id + ".partial", isDirectory: true)
    }

    /// Whether the pack's current revision is complete on the device.
    public func isInstalled(_ pack: AddOnPack) -> Bool {
        let markerFile = folder(of: pack).appendingPathComponent(Self.markerFileName)
        guard let marker = try? String(contentsOf: markerFile, encoding: .utf8), marker == pack.revision else { return false }
        return pack.files.allSatisfy { file in FileManager.default.fileExists(atPath: folder(of: pack).appendingPathComponent(file.name).path) }
    }

    /// Where an installed pack keeps `file`, or nil while the pack is not installed.
    public func location(of file: AddOnFile, in pack: AddOnPack) -> URL? {
        isInstalled(pack) ? folder(of: pack).appendingPathComponent(file.name) : nil
    }

    /// How many files are fetched at once: enough to hide each request's round trip (the Graphite Guide is 177 small
    /// files), few enough to stay polite to the server.
    static let simultaneousDownloads = 6
    /// How many times one file is asked for before the install gives up.
    static let attemptsPerFile = 3

    /// Downloads the pack's files with `session`, several at once, checks each, and moves the whole pack into place once
    /// every file is there. A file already on the device with the same name and SHA-256, in an older revision of the pack
    /// or in what an interrupted download left, is taken instead of fetched again, so a new revision fetches only the
    /// files it changed and a download cut off goes on from where it stopped. `progress` hears how many of the pack's
    /// files are in, first with those taken from the device. The installed pack changes only once every file matched.
    public func install(_ pack: AddOnPack, using session: URLSession,
                        progress: @escaping @Sendable (_ filesReady: Int, _ fileCount: Int) -> Void = { _, _ in }) async throws {
        let fileManager = FileManager.default
        let staging = stagingFolder(of: pack)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        var waiting = try takeFilesAlreadyOnDevice(of: pack, into: staging)[...]
        var filesReady = pack.files.count - waiting.count
        progress(filesReady, pack.files.count)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<min(Self.simultaneousDownloads, waiting.count) {
                guard let file = waiting.popFirst() else { break }
                group.addTask { try await fetch(file, of: pack, into: staging, using: session) }
            }
            while try await group.next() != nil {
                filesReady += 1
                progress(filesReady, pack.files.count)
                if let file = waiting.popFirst() {
                    group.addTask { try await fetch(file, of: pack, into: staging, using: session) }
                }
            }
        }
        try pack.revision.write(to: staging.appendingPathComponent(Self.markerFileName), atomically: true, encoding: .utf8)
        let destination = folder(of: pack)
        if fileManager.fileExists(atPath: destination.path) {
            _ = try fileManager.replaceItemAt(destination, withItemAt: staging)
        } else {
            try fileManager.moveItem(at: staging, to: destination)
        }
    }

    /// Puts in `staging` every file of the pack that is already on the device whole, and returns the files still to
    /// fetch. A file in `staging` that is not the pack's, or not whole, is removed, so nothing else is moved into place.
    func takeFilesAlreadyOnDevice(of pack: AddOnPack, into staging: URL) throws -> [AddOnFile] {
        let fileManager = FileManager.default
        let names = Set(pack.files.map(\.name))
        let stagingPath = staging.standardizedFileURL.path
        let enumerator = fileManager.enumerator(at: staging, includingPropertiesForKeys: [.isRegularFileKey])
        while let location = enumerator?.nextObject() as? URL {
            let isFile = try? location.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile // Unreadable: left alone.
            guard isFile == true else { continue }
            let name = String(location.standardizedFileURL.path.dropFirst(stagingPath.count + 1))
            if !names.contains(name) { try? fileManager.removeItem(at: location) } // One left behind is never moved into place.
        }
        let installed = folder(of: pack)
        var waiting: [AddOnFile] = []
        for file in pack.files {
            let destination = staging.appendingPathComponent(file.name)
            if fileManager.fileExists(atPath: destination.path) {
                if Self.verify(destination, against: file) { continue }
                try fileManager.removeItem(at: destination)
            }
            let older = installed.appendingPathComponent(file.name)
            if fileManager.fileExists(atPath: older.path), Self.verify(older, against: file) {
                try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fileManager.copyItem(at: older, to: destination)
            } else {
                waiting.append(file)
            }
        }
        return waiting
    }

    /// Fetches one file into `staging`, asking again after a failed connection or a busy server.
    private func fetch(_ file: AddOnFile, of pack: AddOnPack, into staging: URL, using session: URLSession) async throws {
        var attempt = 1
        while true {
            try Task.checkCancellation()
            do {
                return try await fetchOnce(file, of: pack, into: staging, using: session)
            } catch let error where attempt < Self.attemptsPerFile && Self.isWorthAskingAgain(error) {
                try await clock.sleep(for: .milliseconds(500 * attempt))
                attempt += 1
            }
        }
    }

    private func fetchOnce(_ file: AddOnFile, of pack: AddOnPack, into staging: URL, using session: URLSession) async throws {
        let (downloadedFile, response) = try await session.download(from: pack.address(of: file))
        if let response = response as? HTTPURLResponse, response.statusCode != 200 {
            throw InstallError.unexpectedResponse(fileName: file.name, statusCode: response.statusCode)
        }
        guard Self.verify(downloadedFile, against: file) else { throw InstallError.fileDoesNotMatch(fileName: file.name) }
        // A pack of a folder (the Graphite Guide vault) names its files by their paths inside it.
        let destination = staging.appendingPathComponent(file.name)
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fileManager.removeItem(at: destination) // Nothing there is the usual case; a file that stays fails the move below.
        try fileManager.moveItem(at: downloadedFile, to: destination)
    }

    /// A dropped connection, a timeout or a busy server can go away on its own; no connection at all, a cancelled
    /// download, a full disk, a refusal or a file that is not the pack's will not.
    static func isWorthAskingAgain(_ error: Error) -> Bool {
        if let urlError = error as? URLError {
            let lastingCodes: [URLError.Code] = [.cancelled, .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff]
            return !isAboutThisDevicesFiles(urlError) && !lastingCodes.contains(urlError.code)
        }
        if case let InstallError.unexpectedResponse(_, statusCode) = error { return statusCode == 429 || statusCode >= 500 }
        return false
    }

    /// Whether a download stopped because this device could not keep the file, on a full disk say: `URLSession` gives
    /// that as a `URLError` too, though the connection was fine.
    public static func isAboutThisDevicesFiles(_ error: URLError) -> Bool {
        [URLError.Code.cannotCreateFile, .cannotOpenFile, .cannotCloseFile, .cannotWriteToFile, .cannotRemoveFile, .cannotMoveFile].contains(error.code)
    }

    /// Removes the pack's files from the device. It is downloaded again when next needed.
    public func remove(_ pack: AddOnPack) throws {
        let fileManager = FileManager.default
        for folder in [folder(of: pack), stagingFolder(of: pack)] where fileManager.fileExists(atPath: folder.path) {
            try fileManager.removeItem(at: folder)
        }
    }

    /// Whether a downloaded file is complete: the right size and the right SHA-256.
    static func verify(_ fileURL: URL, against file: AddOnFile) -> Bool {
        DownloadedFileCheck.matches(fileURL, byteCount: file.byteCount, sha256: file.sha256)
    }
}
