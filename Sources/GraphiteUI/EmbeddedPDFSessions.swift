/**
 * File: EmbeddedPDFSessions.swift
 * -------------------------------
 * Layer: UI
 * Description: The PDF sessions of the embeds in one window's notes, by file: which embed annotates each PDF, the
 *              sessions kept after a failed closing save, and how sessions of the vault's PDFs save. Moved out of
 *              EmbeddedPDFViewer.swift.
 *
 * Authors: Bahey Shalash
 * Version: 0.10
 * Date: 25/12/2026
 */

import Foundation
import SwiftUI
import GraphiteCore
import GraphiteApple

extension EnvironmentValues {
    /// The window's registry of embedded PDFs, set by its root view; nil outside a window.
    @Entry var embeddedPDFSessions: EmbeddedPDFSessions? = nil
}

/// Annotations on a PDF shown in a note that its file did not take.
struct PDFNotSaved: LocalizedError {
    let name: String
    var errorDescription: String? { "The annotations on “\(name)” could not be saved." }
}

/// The PDF sessions of the embeds in one window's notes, by file.
///
/// Embeds are created by separate notes and reading views that share no owner, so the
/// window's workspace owns this registry and its views read it from the environment
/// (`embeddedPDFSessions`). It keeps two embeds of one PDF from editing it from separate
/// copies, and it keeps a session whose closing save failed, with its unsaved edits, until
/// an embed of that PDF shows it again. Another window has a registry of its own: a PDF
/// annotated there reaches this window as a change on disk, reloaded when it has no edits
/// here (decided 2026-10-21).
@MainActor @Observable
final class EmbeddedPDFSessions {
    private struct ShownSession {
        weak var session: PDFSession?
        let isInTab: Bool
    }

    /// How sessions of one vault's PDFs save, and open the files their pages link to. The writer coordinates with the vault's
    /// file presenter, so the embeds' own saves do not come back as external changes;
    /// `didSave` tells the workspace instead, which refreshes the index and open tabs.
    struct VaultSaving {
        /// The vault's folder, which a copy of a PDF's edits never makes anew.
        let vaultFolder: URL
        let writer: AtomicFileWriter
        /// Opens a file that a page of the PDF at `pdf` links to by `address` (`PDFSectionLinkActions.openNeighbour`).
        let openNeighbour: @MainActor (_ address: String, _ pdf: URL) -> Void
        let writingFollower: PDFWritingFollower
        /// Where the guides of the PDF at a place are remembered, those its tab shows.
        let writingGuidesPlace: @MainActor (_ pdf: URL) -> PDFWritingGuides.Place?
        let didSave: @MainActor (URL) -> Void
    }

    /// Embeds are drawn by reading views and Live Preview widgets that have no workspace
    /// to ask, so the window's workspace registers its open vault here, by root folder.
    @ObservationIgnored private var vaultSaving: (rootPath: String, saving: VaultSaving)?
    /// Found by where each PDF is now: a tab's goes on at its new place after a move (`PDFSession.followFile(to:)`).
    @ObservationIgnored private var shownSessions: [ShownSession] = []
    @ObservationIgnored private var keptSessionsByLocation: [URL: [PDFSession]] = [:]
    /// The session of the one embed annotating each PDF.
    private var annotatingSessionsByLocation: [URL: ObjectIdentifier] = [:]

    /// The app's turns of the PDFs whose ink is drawn; nil outside a window.
    private let inkCopyTurns: PDFInkCopyTurns?

    init(inkCopyTurns: PDFInkCopyTurns? = nil) {
        self.inkCopyTurns = inkCopyTurns
    }

    private static func key(for location: URL) -> URL { location.standardizedFileURL }

    /// Makes PDFs inside `root` save through `saving`, replacing the vault registered
    /// before, as when the window switches vaults.
    func useVault(root: URL, saving: VaultSaving) {
        vaultSaving = (WorkspaceModel.comparablePath(of: root), saving)
    }

    /// Opens a PDF for an embed, saving through its vault's writer when a workspace has
    /// that vault open.
    func openSession(at location: URL) async throws -> PDFSession {
        let saving = vaultSaving(containing: location)
        let session = try await PDFSession.open(location, inVaultFolder: saving?.vaultFolder, writer: saving?.writer ?? AtomicFileWriter(),
                                                inkCopyTurns: inkCopyTurns)
        session.didSave = { [weak self, weak session] savedLocation in
            saving?.didSave(savedLocation)
            if let self, let session, savedLocation == session.location { showSave(of: session) }
        }
        session.recordedWriting.follower = saving?.writingFollower
        session.writingGuides.place = saving?.writingGuidesPlace(location)
        if let saving { session.openNeighbour = { address in saving.openNeighbour(address, location) } }
        return session
    }

    private func vaultSaving(containing location: URL) -> VaultSaving? {
        guard let vaultSaving, WorkspaceModel.comparablePath(of: location).hasPrefix(vaultSaving.rootPath + "/") else { return nil }
        return vaultSaving.saving
    }

    /// Counts a view showing `session`: once for each, as one PDF can show on both sides of a split and stays shown
    /// while one of them goes.
    func add(_ session: PDFSession, isInTab: Bool = false) {
        shownSessions = shownSessions.filter { shownSession in shownSession.session != nil } + [ShownSession(session: session, isInTab: isInTab)]
    }

    /// The other notes that show the PDF look at its file again, which `session` has just saved: Graphite's own saves are not
    /// reported to this window as another program's are, and an embed went on without what was marked in the PDF's tab.
    func showSave(of session: PDFSession) {
        let key = Self.key(for: session.location)
        for shownSession in shownSessions where !shownSession.isInTab {
            if let embedded = shownSession.session, embedded !== session, Self.key(for: embedded.location) == key { embedded.lookAtFile?() }
        }
    }

    /// One view showing `session` went; it stops annotating once no view shows it.
    func remove(_ session: PDFSession) {
        shownSessions.removeAll { shownSession in shownSession.session == nil }
        var isInTab = true
        if let index = shownSessions.firstIndex(where: { shownSession in shownSession.session === session }) {
            isInTab = shownSessions.remove(at: index).isInTab
        }
        if !shownSessions.contains(where: { shownSession in shownSession.session === session }) {
            endAnnotating(session)
            // The view that looked is gone; a tab's session is looked at by its window, shown or not.
            if !isInTab { session.lookAtFile = nil }
        }
    }

    func otherSessions(showing location: URL, besides session: PDFSession) -> [PDFSession] {
        var others: [PDFSession] = []
        let key = Self.key(for: location)
        for shownSession in shownSessions.compactMap(\.session) where Self.key(for: shownSession.location) == key
            && shownSession !== session && !others.contains(where: { other in other === shownSession }) {
            others.append(shownSession)
        }
        return others
    }

    // MARK: Annotations not in their files yet

    /// The sessions that hold annotations their files do not have, each once: those shown, and those kept after their
    /// closing save failed.
    /// - Parameter item: Only the sessions of this PDF, or of the PDFs inside this folder; nil for every one.
    func sessionsWithUnsavedChanges(inside item: URL? = nil) -> [PDFSession] {
        sessions(inside: item).filter(\.hasUnsavedChanges)
    }

    /// Saves the embeds' annotations now, before files move or Graphite quits: an embed itself waits up to 30 seconds after
    /// a stroke or a highlight. One that cannot be saved says so in its embed and stays among
    /// `sessionsWithUnsavedChanges(inside:)`.
    func save(inside item: URL? = nil) async {
        for session in sessions(inside: item) { do { try await session.save() } catch { session.errorMessage.report(error) } }
    }

    /// The sessions shown, and those kept after their closing save failed, each once.
    /// - Parameter item: Only those of this PDF, or of the PDFs inside this folder; nil for every one.
    func sessions(inside item: URL?) -> [PDFSession] {
        let itemPath = item.map(WorkspaceModel.comparablePath(of:))
        var sessions: [PDFSession] = []
        for session in shownSessions.compactMap(\.session) + keptSessionsByLocation.values.flatMap({ keptSessions in keptSessions }) {
            guard !sessions.contains(where: { other in other === session }) else { continue }
            if let itemPath {
                let sessionPath = WorkspaceModel.comparablePath(of: session.location)
                guard sessionPath == itemPath || sessionPath.hasPrefix(itemPath + "/") else { continue }
            }
            sessions.append(session)
        }
        return sessions
    }

    func annotatingSession(at location: URL) -> ObjectIdentifier? {
        annotatingSessionsByLocation[Self.key(for: location)]
    }

    /// Whether `session` is the one that annotates its PDF, wherever that is now.
    func isAnnotating(_ session: PDFSession) -> Bool { annotatingSessionsByLocation.values.contains(ObjectIdentifier(session)) }

    /// Other embeds of the PDF stop annotating when they see this change.
    func beginAnnotating(_ session: PDFSession) {
        annotatingSessionsByLocation[Self.key(for: session.location)] = ObjectIdentifier(session)
    }

    func endAnnotating(_ session: PDFSession) {
        // Its PDF may have moved since it began.
        for (location, annotatingSession) in annotatingSessionsByLocation where annotatingSession == ObjectIdentifier(session) {
            annotatingSessionsByLocation[location] = nil
        }
    }

    /// Makes `session` the one that annotates its PDF, and returns the session to annotate.
    ///
    /// Separate copies of one PDF would each refuse the other's save as a change made
    /// outside Graphite. So the other embeds of the PDF stop annotating and are saved
    /// first, and a session without edits takes the pages they (or the PDF view) wrote on
    /// since it was read, or, for any other change, is replaced by a fresh one on the same page.
    func prepareToAnnotate(_ session: PDFSession) async throws -> PDFSession {
        beginAnnotating(session)
        do {
            for otherSession in otherSessions(showing: session.location, besides: session) {
                try await otherSession.saveBeforeClosing()
            }
            guard !session.hasUnsavedChanges, try await session.hasChangedExternally() else { return session }
            let refreshedSession = try await openSession(at: session.location)
            let change = await session.change(toReadingOf: refreshedSession)
            // Text typed, or ink written, while the file was read stays with this session.
            if session.keepsOwnEditsAsConflict() { return session }
            // Ink written elsewhere: the session takes the pages it is on, and its view and ink stay.
            if session.takePagesChanged(in: refreshedSession, change: change) { return session }
            refreshedSession.currentPageIndex = min(session.currentPageIndex, max(0, refreshedSession.pageCount - 1))
            let isStillClaimed = annotatingSession(at: session.location) == ObjectIdentifier(session)
            remove(session)
            add(refreshedSession)
            if isStillClaimed { beginAnnotating(refreshedSession) }
            return refreshedSession
        } catch {
            endAnnotating(session)
            throw error
        }
    }

    func keep(_ session: PDFSession) {
        keptSessionsByLocation[Self.key(for: session.location), default: []].append(session)
    }

    /// The changes of `session` are saved after all, in its PDF at another place: no embed of a PDF at the former one shows it,
    /// and if it annotates its PDF, it does so at the new place.
    func followMove(of session: PDFSession) {
        if isAnnotating(session) {
            endAnnotating(session)
            beginAnnotating(session)
        }
        for (location, keptSessions) in keptSessionsByLocation where keptSessions.contains(where: { keptSession in keptSession === session }) {
            let otherSessions = keptSessions.filter { keptSession in keptSession !== session }
            keptSessionsByLocation[location] = otherSessions.isEmpty ? nil : otherSessions
        }
    }

    func takeKeptSession(at location: URL) -> PDFSession? {
        let key = Self.key(for: location)
        guard var keptSessions = keptSessionsByLocation[key], !keptSessions.isEmpty else { return nil }
        let keptSession = keptSessions.removeFirst()
        keptSessionsByLocation[key] = keptSessions.isEmpty ? nil : keptSessions
        return keptSession
    }
}
