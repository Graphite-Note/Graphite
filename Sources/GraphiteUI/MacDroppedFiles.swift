/**
 * File: MacDroppedFiles.swift
 * ---------------------------
 * Layer: UI
 * Description: Reads the files a drop on the Mac carries: Finder's file addresses and the files Photos and Mail promise.
 *
 * Authors: Bahey Shalash
 * Version: 0.11
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import Synchronization
import UniformTypeIdentifiers
import GraphiteCore
import GraphiteApple

/// The files a drag from another Mac app carries. The Finder puts file addresses on the
/// pasteboard; Photos and Mail promise their files instead and write them only where the
/// receiver asks (`NSFilePromiseReceiver`), so a photo dragged from Photos carries no address
/// at all. Both are read here, for a note and for the file tree.
///
/// AppKit gives promised files only to a view that asks during the drop, and raises an exception for one that asks after it,
/// so reading starts at once (`startReading(from:)`) and only the waiting for the files is left to a task.
@MainActor
enum MacDroppedFiles {
    /// The pasteboard types of promised files.
    static let promisedFileTypes = NSFilePromiseReceiver.readableDraggedTypes.map { type in NSPasteboard.PasteboardType(type) }

    /// File addresses and promised files, which a view registers for to take files.
    static var pasteboardTypes: [NSPasteboard.PasteboardType] { [.fileURL] + promisedFileTypes }

    /// Whether the pasteboard carries a file, by address or by promise.
    static func isOffered(on pasteboard: NSPasteboard) -> Bool {
        hasFileAddresses(on: pasteboard) || hasPromisedFiles(on: pasteboard)
    }

    static func hasFileAddresses(on pasteboard: NSPasteboard) -> Bool {
        pasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    }

    static func hasPromisedFiles(on pasteboard: NSPasteboard) -> Bool {
        pasteboard.canReadObject(forClasses: [NSFilePromiseReceiver.self], options: nil)
    }

    /// The files the pasteboard carries: addresses as they are (never copied or moved), then
    /// promised files written into a staging folder, which `DroppedFileBatch.discard` removes.
    /// A promise its app fails to keep is left out.
    static func read(from pasteboard: NSPasteboard) async -> [DroppedFile] {
        let addresses = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !addresses.isEmpty { return addresses.map { location in DroppedFile(location: location, stagingFolder: nil) } }
        return await receivedFiles(of: promisedFiles(on: pasteboard))
    }

    /// `read(from:)`, with the promised files asked for before this returns: to be called while the drop is performed.
    static func startReading(from pasteboard: NSPasteboard) -> Task<[DroppedFile], Never> {
        Task.immediate { await read(from: pasteboard) }
    }

    /// Starts reading the picture a drag from a web page carries: the file its browser promises, or else the picture data
    /// beside it, in a format Obsidian shows. Nil for any other drag. SwiftUI's item provider for such an item names the
    /// picture's type and loads nothing (macOS 27.3), as the item has an address too. To be called while the drop is performed.
    static func startReadingWebPicture(from pasteboard: NSPasteboard) -> Task<[DroppedFile], Never>? {
        guard pasteboard.availableType(from: [.URL]) != nil, !hasFileAddresses(on: pasteboard),
              pasteboard.availableType(from: [MacPastedAttachment.vaultItemType]) == nil else { return nil }
        let promisedPictures = promisedFiles(on: pasteboard).filter { receiver in
            // A type, or a file extension from an older app; a link is promised as a file as well.
            let types = receiver.fileTypes.map { name in UTType(name) ?? UTType(filenameExtension: name) }
            return !types.isEmpty && types.allSatisfy { type in type?.conforms(to: .image) == true }
        }
        let pictureData = MacPastedAttachment.pictureData(on: pasteboard)
        guard !promisedPictures.isEmpty || pictureData != nil else { return nil }
        return Task.immediate {
            let files = await receivedFiles(of: promisedPictures)
            guard files.isEmpty, let pictureData else { return files }
            return await stagedPicture(pictureData).map { file in [file] } ?? []
        }
    }

    private static func stagedPicture(_ pictureData: Data) async -> DroppedFile? {
        let stem = WorkspaceModel.pastedImageStem()
        return await Task.detached(priority: .userInitiated) {
            guard let contents = PictureFileEncoding.fileContents(of: pictureData),
                  let folder = try? DroppedFileStaging.makeStagingFolder() else { return nil } // Not a picture, or no room for it: nothing was read.
            let location = folder.appendingPathComponent(stem + "." + contents.fileExtension)
            do {
                try contents.data.write(to: location)
                return DroppedFile(location: location, stagingFolder: folder)
            } catch {
                DroppedFileStaging.discard([folder])
                return nil
            }
        }.value
    }

    private static func promisedFiles(on pasteboard: NSPasteboard) -> [NSFilePromiseReceiver] {
        pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil) as? [NSFilePromiseReceiver] ?? []
    }

    /// Every promise is asked for before the first is waited for.
    private static func receivedFiles(of receivers: [NSFilePromiseReceiver]) async -> [DroppedFile] {
        let receptions = receivers.map { receiver in Task.immediate { await receivedFiles(of: receiver) } }
        var files: [DroppedFile] = []
        for reception in receptions { files += await reception.value }
        return files
    }

    /// Reads the files a drop carries and hands them to `importBatch`, which copies them in
    /// (`WorkspaceModel.importFiles`, which removes the staged copies). False when the drop
    /// carries no file.
    static func takeFiles(on pasteboard: NSPasteboard, importBatch: @escaping @MainActor (DroppedFileBatch) async -> Void) -> Bool {
        guard isOffered(on: pasteboard) else { return false }
        let reading = startReading(from: pasteboard)
        Task {
            // Without a file, as for a photo its app could not download, the import says so.
            await importBatch(DroppedFileBatch(files: await reading.value))
        }
        return true
    }

    /// Asks the promising app to write its files into a new staging folder, and waits for them.
    private static func receivedFiles(of receiver: NSFilePromiseReceiver) async -> [DroppedFile] {
        let expectedCount = receiver.fileTypes.count
        guard expectedCount > 0, let folder = try? DroppedFileStaging.makeStagingFolder() else { return [] } // No folder to write into: nothing received.
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        let locations = await withCheckedContinuation { (continuation: CheckedContinuation<[URL], Never>) in
            let collector = PromisedFileCollector(expectedCount: expectedCount, continuation: continuation)
            receiver.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: queue) { location, error in
                collector.receive(error == nil ? location : nil)
            }
        }
        return separatelyStaged(locations, in: folder)
    }

    /// Gives each file of one promise a staging folder of its own: the files of a drop go to different importers, and
    /// each removes the folder of the files it is done with. `folder`, where they were written, is removed.
    static func separatelyStaged(_ locations: [URL], in folder: URL) -> [DroppedFile] {
        guard locations.count != 1 else { return [DroppedFile(location: locations[0], stagingFolder: folder)] }
        let files = locations.compactMap { location -> DroppedFile? in
            guard let ownFolder = try? DroppedFileStaging.makeStagingFolder() else { return nil } // As a promise not kept: left out.
            let ownLocation = ownFolder.appendingPathComponent(location.lastPathComponent)
            do {
                try FileManager.default.moveItem(at: location, to: ownLocation)
                return DroppedFile(location: ownLocation, stagingFolder: ownFolder)
            } catch {
                DroppedFileStaging.discard([ownFolder])
                return nil
            }
        }
        DroppedFileStaging.discard([folder])
        return files
    }
}

/// Collects the files of one promise as the promising app writes them, and resumes the
/// waiting task once every file has arrived or failed.
private final class PromisedFileCollector: Sendable {
    private struct Progress {
        var remainingCount: Int
        var received: [URL] = []
    }
    private let progress: Mutex<Progress>
    private let continuation: CheckedContinuation<[URL], Never>

    init(expectedCount: Int, continuation: CheckedContinuation<[URL], Never>) {
        progress = Mutex(Progress(remainingCount: expectedCount))
        self.continuation = continuation
    }

    /// One promised file written at `location`, or nil when it failed.
    func receive(_ location: URL?) {
        let finished: [URL]? = progress.withLock { progress in
            if let location { progress.received.append(location) }
            progress.remainingCount -= 1
            return progress.remainingCount == 0 ? progress.received : nil
        }
        if let finished { continuation.resume(returning: finished) }
    }
}

/// Files pasted or dropped into a note, saved as its attachments, or linked when they are in its vault.
extension MarkdownMacTextView {
    /// Inserts the files whose addresses the pasteboard carries; false when it carries none, or an item of the vault,
    /// which is linked instead. They are read away from the main thread: one that only iCloud holds, or on a slow disk,
    /// takes as long as it takes to come, and the window would stand still for it.
    func insertFiles(from pasteboard: NSPasteboard, at range: NSRange) -> Bool {
        guard insertAttachment != nil, pasteboard.availableType(from: [MacPastedAttachment.vaultItemType]) == nil else { return false }
        let addresses = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !addresses.isEmpty else { return false }
        insertReceivedFiles(at: range) { addresses.map { address in DroppedFile(location: address, stagingFolder: nil) } }
        return true
    }

    /// What a received file adds to the note.
    private enum ReceivedFile {
        /// A file of the vault, linked where it is (`WorkspaceModel.vaultFile(at:inVaultAt:)`).
        case vaultFile(VaultPath)
        case attachment(data: Data, stem: String, fileExtension: String)
    }

    /// Saves the files `receive` brings as attachments at `dropRange`. The app that promised them can take seconds to
    /// write them, a photo still in iCloud longer: they go where the drop was, past what was typed meanwhile.
    func insertReceivedFiles(at dropRange: NSRange, receive: @escaping @MainActor () async -> [DroppedFile]) {
        let currentPlace = followPlace?(dropRange) ?? { dropRange }
        let vaultRoot = currentVaultRoot
        // The note can be closed before the files come: they are then saved in the vault without its editor, and the
        // workspace says that no embed was inserted.
        let saveWithoutEditor = noteAttachmentSaver?()
        let destination = pasteDestination?()
        // At once, as promised files can only be asked for during the drop.
        Task.immediate { [weak self] in
            let files = await receive()
            @MainActor func reportUnreadableItem() {
                if let destination, destination.isLeft(by: self) { destination.reportUnreadableItem() } else { self?.reportUnreadableItem?() }
            }
            var receivedFiles: [ReceivedFile] = []
            for file in files {
                // Read away from the main thread: a promised film can be large.
                let location = file.location
                let reading = Task.detached(priority: .userInitiated) { () -> ReceivedFile? in
                    if let vaultFile = vaultRoot.flatMap({ root in WorkspaceModel.vaultFile(at: location, inVaultAt: root) }) { return .vaultFile(vaultFile) }
                    guard let data = try? SteadyFileBytes.read(location) else { return nil } // Unreadable: reported below.
                    return .attachment(data: data, stem: location.deletingPathExtension().lastPathComponent,
                                       fileExtension: location.pathExtension.isEmpty ? "bin" : location.pathExtension)
                }
                if let receivedFile = await reading.value { receivedFiles.append(receivedFile) } else { reportUnreadableItem() }
            }
            // The app that promised them wrote none, as for a photo it could not download.
            if files.isEmpty { reportUnreadableItem() }
            DroppedFileBatch(files: files).discard()
            // All at one place, asked for together: the editor puts each after the one before.
            let place = currentPlace()
            let save = self?.insertAttachment ?? saveWithoutEditor
            let destinationLeft = destination.flatMap { destination in destination.isLeft(by: self) ? destination : nil }
            for receivedFile in receivedFiles {
                switch receivedFile {
                case .vaultFile(let path):
                    if let destinationLeft { destinationLeft.insertLink(to: path, at: dropRange) } else { self?.insertLinkToVaultFile?(path, place) }
                case .attachment(let data, let stem, let fileExtension):
                    if let destinationLeft {
                        destinationLeft.insertAttachment(data, stem: stem, fileExtension: fileExtension, at: dropRange)
                    } else {
                        save?(data, stem, fileExtension, place)
                    }
                }
            }
        }
    }
}
#endif
