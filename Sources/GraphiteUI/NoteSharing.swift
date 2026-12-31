/**
 * File: NoteSharing.swift
 * -----------------------
 * Layer: UI
 * Description: One note being shared: the forms it can go in, the file made for the one chosen with its progress and
 *              cancellation, and the temporary folder removed once it has gone.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 31/12/2026
 */

import Foundation
import Observation
import UniformTypeIdentifiers
import GraphiteCore
import GraphiteApple

/// What sharing reads of the vault a note is in. Nothing here writes a file of the vault but `saveNote` and
/// `saveOtherDocuments`, which save what is being typed, as Graphite does by itself a moment later.
struct NoteShareSource {
    let note: VaultPath
    let vaultRoot: URL
    /// Saves the shared note, so that its file has the last edits.
    let saveNote: @MainActor () async throws -> Void
    /// Saves the other open documents, which the note may embed. One that cannot be saved says so in its own pane.
    let saveOtherDocuments: @MainActor () async -> Void
    /// The note's text; nil for a file too large, or not text.
    let noteText: @MainActor () async throws -> String?
    /// An embedded note's or canvas's text; nil when it cannot be read.
    let embeddedText: @Sendable (VaultPath) async -> String?
    /// The file a link written in a file of the vault reaches.
    let linkedFile: @Sendable (ShownFileLink, VaultPath) async -> VaultPath?
    /// The PDF Export to PDF… makes of the note.
    let makePDF: @MainActor (_ reportProgress: (Double) -> Void) async throws -> Data
}

/// A file ready for the system's share sheet.
struct SharedNoteParcel: Identifiable {
    let id = UUID()
    let form: NoteShareForm
    let location: URL
    /// The note's Markdown, for the apps that take text rather than a file; nil for a ZIP or a PDF.
    let text: String?
    /// The folder made for the file, removed once it is shared; nil for the note's own file.
    let temporaryFolder: URL?

    /// The file with its Markdown as text, for an app that takes text rather than files; the file alone for a ZIP or a PDF.
    var itemProvider: NSItemProvider {
        #if os(macOS)
        // Made from the file's address, without which the Mac's share menu leaves out AirDrop.
        let provider = NSItemProvider(contentsOf: location) ?? NSItemProvider() // A file that has just gone: nothing to offer.
        provider.suggestedName = location.lastPathComponent // Without it an app that takes the file names it after its type, Markdown.md.
        if let text { provider.registerObject(text as NSString, visibility: .all) }
        #else
        guard let text else { return NSItemProvider(contentsOf: location) ?? NSItemProvider() } // As above.
        let provider = NSItemProvider()
        provider.suggestedName = location.lastPathComponent
        // The text first: an app that takes text looks at the first type, and with the file there Reminders made an empty reminder.
        provider.registerObject(text as NSString, visibility: .all)
        provider.registerFileRepresentation(for: Self.markdownType, visibility: .all, openInPlace: false) { [location] completion in
            completion(location, false, nil)
            return nil
        }
        #endif
        return provider
    }

    static let markdownType = UTType("net.daringfireball.markdown") ?? .plainText
}

/// Shares one note. A file is made only once its form is chosen, off the main thread, in a temporary folder of its own.
@MainActor @Observable
final class NoteSharing {
    enum Phase {
        /// Saving and reading the note, to know what it embeds.
        case reading
        case choosing
        case preparing(NoteShareForm, fractionDone: Double)
        /// Ready, without some of the files: the person decides whether to send it.
        case confirming(SharedNoteParcel, leftOut: String)
        case failed(message: String)
    }

    private(set) var phase = Phase.reading
    private(set) var forms: [NoteShareForm] = []
    /// What the system's share sheet shows; nil while it is closed.
    private(set) var parcel: SharedNoteParcel?
    /// Whether the note was sent, which closes the sheet of choices.
    private(set) var isSent = false

    private let source: NoteShareSource
    private var noteText: String?
    private var preparation: Task<Void, Never>?
    /// Under way while the forms are offered: a PDF full of ink takes seconds to save, and only a ZIP or a PDF needs it.
    private var otherSaves: Task<Void, Never>?

    init(source: NoteShareSource) {
        self.source = source
    }

    var title: String { source.note.stem }

    /// Saves and reads the note, then offers the forms it can go in while the other open documents are saved.
    func readNote() async {
        guard case .reading = phase else { return }
        do { try await source.saveNote() } catch {
            phase = .failed(message: NoteShareWording.unsavedNote)
            return
        }
        otherSaves = Task { [source] in await source.saveOtherDocuments() }
        do { noteText = try await source.noteText() } catch {
            phase = .failed(message: NoteShareWording.unreadableNote)
            return
        }
        let text = noteText
        forms = await Task.detached(priority: .userInitiated) { NoteShareForm.offered(forNoteText: text) }.value
        phase = .choosing
    }

    /// Makes the file of `form`, then shows the share sheet with it.
    func choose(_ form: NoteShareForm) {
        discardUnsentParcel()
        phase = .preparing(form, fractionDone: 0)
        preparation = Task { await prepare(form) }
    }

    /// Stops making the file; what was made of it is removed.
    func stopPreparing() {
        preparation?.cancel()
    }

    /// Sends the ZIP without the files that are missing from it.
    func shareWithoutLeftOutFiles() {
        guard case .confirming(let parcel, _) = phase else { return }
        phase = .choosing
        self.parcel = parcel
    }

    /// The share sheet closed, with the file sent or not.
    func shareSheetClosed(sent: Bool) {
        guard let parcel else { return }
        self.parcel = nil
        #if os(macOS)
        // A Mac app that took the file may still be opening it (a new message in Mail): the folder goes with the next share.
        if !sent { Self.remove(parcel.temporaryFolder) }
        #else
        Self.remove(parcel.temporaryFolder)
        #endif
        isSent = sent
    }

    /// The sheet of choices closed: nothing more is made, and nothing is left behind.
    func close() {
        preparation?.cancel()
        discardUnsentParcel()
    }

    private func discardUnsentParcel() {
        if case .confirming(let parcel, _) = phase {
            Self.remove(parcel.temporaryFolder)
            phase = .choosing
        }
    }

    // MARK: Making the file

    private func prepare(_ form: NoteShareForm) async {
        do {
            switch form {
            case .markdownFile:
                show(SharedNoteParcel(form: form, location: try source.note.url(in: source.vaultRoot), text: noteText, temporaryFolder: nil))
            case .noteWithAttachments:
                try await waitForOtherSaves()
                try await prepareArchive()
            case .pdf:
                try await waitForOtherSaves()
                try await preparePDF()
            }
        } catch is CancellationError {
            phase = .choosing
        } catch {
            phase = .failed(message: NoteShareWording.failure(making: form, error))
        }
    }

    /// The files the note embeds have their last edits once this returns. Stopping the preparation ends the wait at once; the saves go on.
    private func waitForOtherSaves() async throws {
        guard let otherSaves else { return }
        let (saved, end) = AsyncStream.makeStream(of: Never.self)
        Task { await otherSaves.value; end.finish() }
        for await _ in saved {}
        try Task.checkCancellation()
    }

    private func prepareArchive() async throws {
        let contents = try await NoteShareContents.gathered(from: source.note, noteText: noteText ?? "", text: source.embeddedText,
                                                            file: source.linkedFile)
        let name = source.note.stem, root = source.vaultRoot
        let (folder, archive) = try await Self.inTemporaryFolder { [weak self] folder in
            try NoteShareArchive.make(named: name, of: contents.files, in: root, writingInto: folder) { fractionDone in
                Task { @MainActor in self?.reportProgress(fractionDone, of: .noteWithAttachments) }
            }
        }
        let parcel = SharedNoteParcel(form: .noteWithAttachments, location: archive.location, text: nil, temporaryFolder: folder)
        if let leftOut = NoteShareWording.leftOut(contents.unresolvedTargets + archive.leftOutFiles.map(\.name)) {
            phase = .confirming(parcel, leftOut: leftOut)
        } else {
            show(parcel)
        }
    }

    private func preparePDF() async throws {
        let pdfData = try await source.makePDF { fractionDone in reportProgress(fractionDone, of: .pdf) }
        let fileName = source.note.stem + ".pdf"
        let (folder, location) = try await Self.inTemporaryFolder { folder in
            let location = folder.appendingPathComponent(fileName)
            try pdfData.write(to: location, options: .atomic)
            return location
        }
        show(SharedNoteParcel(form: .pdf, location: location, text: nil, temporaryFolder: folder))
    }

    private func show(_ parcel: SharedNoteParcel) {
        phase = .choosing
        self.parcel = parcel
    }

    /// Progress comes from the thread that packs, so an earlier step may arrive after a later one.
    private func reportProgress(_ fractionDone: Double, of form: NoteShareForm) {
        guard case .preparing(form, let shownFraction) = phase, fractionDone > shownFraction else { return }
        phase = .preparing(form, fractionDone: fractionDone)
    }

    // MARK: Temporary folders

    /// Holds one folder for each file being shared.
    nonisolated static let temporaryFolderName = "Graphite Shared Notes"
    /// A sent file is kept this long at most, for the Mac app that took it: 1 hour.
    private nonisolated static let sentFileLifetime: TimeInterval = 3_600

    /// Runs `make` off the main thread with a new empty folder, which is removed when it fails or is cancelled.
    private nonisolated static func inTemporaryFolder<Made: Sendable>(_ make: @escaping @Sendable (URL) throws -> Made) async throws
        -> (folder: URL, made: Made) {
        let work = Task.detached(priority: .userInitiated) {
            let sharedNotesFolder = FileManager.default.temporaryDirectory.appendingPathComponent(temporaryFolderName, isDirectory: true)
            let folder = sharedNotesFolder.appendingPathComponent(UUID().uuidString, isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                removeFolders(in: sharedNotesFolder, olderThan: folder)
                let made = try make(folder)
                try Task.checkCancellation()
                return (folder, made)
            } catch {
                remove(folder)
                throw error
            }
        }
        return try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
    }

    /// Removes the folders made more than `sentFileLifetime` before `newFolder`.
    private nonisolated static func removeFolders(in sharedNotesFolder: URL, olderThan newFolder: URL) {
        func creationDate(of folder: URL) -> Date? {
            try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate // Undated: left to the system, which cleans the folder.
        }
        guard let newestDate = creationDate(of: newFolder) else { return }
        let folders = (try? FileManager.default.contentsOfDirectory(at: sharedNotesFolder, includingPropertiesForKeys: [.creationDateKey])) ?? [] // None yet.
        for folder in folders {
            if let date = creationDate(of: folder), newestDate.timeIntervalSince(date) > sentFileLifetime { remove(folder) }
        }
    }

    private nonisolated static func remove(_ folder: URL?) {
        guard let folder else { return }
        try? FileManager.default.removeItem(at: folder) // A leftover is in the system's temporary folder, which it cleans.
    }
}
