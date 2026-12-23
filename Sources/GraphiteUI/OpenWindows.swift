/**
 * File: OpenWindows.swift
 * -----------------------
 * Layer: UI
 * Description: The windows of the process, for what only one may run at a time and for quitting.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 23/12/2026
 */

import Foundation

/// One window's part in what the windows of the process share: its name, and whether it
/// records or reads aloud. Its workspace makes it and keeps it; the registry holds it weakly,
/// so a window let go of leaves the list by itself.
@MainActor
final class OpenWindow {
    /// The window as its title bar names it: the document it shows and its vault.
    let name: () -> String
    let isRecording: () -> Bool
    let isReadingAloud: () -> Bool
    let stopReadingAloud: () -> Void
    /// Saves every document open in the window, and what plugins' views of files hold, as
    /// quitting does.
    let saveOpenDocuments: @MainActor () async throws -> Void
    /// Whether something came up that `saveOpenDocuments` was asked too early for: the window goes on taking typing and
    /// commands while quitting waits for the others.
    let hasMoreToSave: () -> Bool
    /// What would be gone if Graphite quit now, one line each, for the question that offers quitting all the same.
    let lossesByQuitting: () -> [String]
    /// Saves the canvases inside a folder that the window holds with edits not in their files yet, and says where they are.
    let saveCanvases: @MainActor (_ folder: URL) async -> [URL]
    /// Saves what the window holds of a file, or of those inside a folder, before it leaves Graphite.
    let saveEdits: @MainActor (_ item: URL) async throws -> Void
    /// Whether what could not be saved is safe from quitting, kept outside the vault. The
    /// argument says whether it may also write copies of PDFs into the vault, which is left
    /// out when the vault's files are not answering.
    let keepUnsavedDocuments: @MainActor (_ writesPDFCopies: Bool) async -> Bool
    /// Shows a problem in the window, as why Graphite did not quit.
    let presentProblem: (String) -> Void
    /// Set once the person has closed the window, which stays here until what it holds is saved: nothing shown in it is seen.
    var isClosed = false
    /// Whether the vault that a link, or a file opened from another app, belongs to is the one open in the window.
    let hasVaultOpen: (_ url: URL) -> Bool
    let openVaultIdentifier: () -> UUID?
    /// Whether a tab of the window shows the file at this place.
    let hasFileInTab: (_ location: URL) -> Bool
    /// Follows a link, or shows a file opened from another app, in the window.
    let follow: @MainActor (_ url: URL) async -> Void
    /// Starts or ends what a core plugin runs in the window, once its switch, which every window shares, has changed.
    let corePluginDidSwitch: (_ plugin: CorePlugin, _ isEnabled: Bool) -> Void
    /// Puts the window in front of the others, out of the Dock if it was there. The Mac's window sets it; nil where
    /// there is no window to bring, as for the workspace of Settings with none open.
    var bringToFront: (() -> Void)?

    init(name: @escaping () -> String, isRecording: @escaping () -> Bool, isReadingAloud: @escaping () -> Bool,
         stopReadingAloud: @escaping () -> Void, saveOpenDocuments: @escaping @MainActor () async throws -> Void,
         hasMoreToSave: @escaping () -> Bool = { false }, lossesByQuitting: @escaping () -> [String] = { [] },
         keepUnsavedDocuments: @escaping @MainActor (_ writesPDFCopies: Bool) async -> Bool,
         presentProblem: @escaping (String) -> Void, hasVaultOpen: @escaping (_ url: URL) -> Bool,
         openVaultIdentifier: @escaping () -> UUID?, hasFileInTab: @escaping (_ location: URL) -> Bool,
         follow: @escaping @MainActor (_ url: URL) async -> Void,
         corePluginDidSwitch: @escaping (_ plugin: CorePlugin, _ isEnabled: Bool) -> Void,
         saveCanvases: @escaping @MainActor (_ folder: URL) async -> [URL] = { _ in [] },
         saveEdits: @escaping @MainActor (_ item: URL) async throws -> Void = { _ in }) {
        self.name = name
        self.isRecording = isRecording
        self.isReadingAloud = isReadingAloud
        self.stopReadingAloud = stopReadingAloud
        self.saveOpenDocuments = saveOpenDocuments
        self.hasMoreToSave = hasMoreToSave
        self.lossesByQuitting = lossesByQuitting
        self.keepUnsavedDocuments = keepUnsavedDocuments
        self.presentProblem = presentProblem
        self.hasVaultOpen = hasVaultOpen
        self.openVaultIdentifier = openVaultIdentifier
        self.hasFileInTab = hasFileInTab
        self.follow = follow
        self.corePluginDidSwitch = corePluginDidSwitch
        self.saveCanvases = saveCanvases
        self.saveEdits = saveEdits
    }
}

/// The windows of the process, for what only one window may run at a time, one recording
/// (one microphone and camera) and one Read Aloud (one audio output and one Now Playing
/// entry), and for quitting, which waits for every window's saves.
@MainActor
final class OpenWindows {
    private struct WeakWindow {
        weak var window: OpenWindow?
    }

    private var windows: [WeakWindow] = []
    /// Who waits for a window to open a vault (`vaultOpenings`).
    private var vaultOpeningContinuations: [UUID: AsyncStream<Void>.Continuation] = [:]

    /// Every open window, in the order they opened.
    var all: [OpenWindow] { windows.compactMap(\.window) }

    func add(_ window: OpenWindow) {
        windows.removeAll { entry in entry.window == nil || entry.window === window }
        windows.append(WeakWindow(window: window))
    }

    func remove(_ window: OpenWindow) {
        windows.removeAll { entry in entry.window == nil || entry.window === window }
    }

    /// Another window that has open the vault `url` belongs to and can come to the front, if any.
    func windowWithVaultOpen(of url: URL, besides window: OpenWindow) -> OpenWindow? {
        all.first { otherWindow in otherWindow !== window && otherWindow.bringToFront != nil && otherWindow.hasVaultOpen(url) }
    }

    /// Another window with this very vault open, not one around it, that can come to the front, if any.
    func windowWithVaultOpen(_ vaultIdentifier: UUID, besides window: OpenWindow) -> OpenWindow? {
        all.first { otherWindow in otherWindow !== window && otherWindow.bringToFront != nil && otherWindow.openVaultIdentifier() == vaultIdentifier }
    }

    /// Yields each time a window has opened a vault.
    func vaultOpenings() -> AsyncStream<Void> {
        let (openings, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let identifier = UUID()
        vaultOpeningContinuations[identifier] = continuation
        continuation.onTermination = { [weak self] _ in Task { @MainActor in self?.vaultOpeningContinuations[identifier] = nil } }
        return openings
    }

    func vaultDidOpen() {
        for continuation in vaultOpeningContinuations.values { continuation.yield() }
    }

    /// The other window recording, if any.
    func windowRecording(besides window: OpenWindow) -> OpenWindow? {
        all.first { otherWindow in otherWindow !== window && otherWindow.isRecording() }
    }

    /// The other window reading aloud, with a passage loaded or being prepared, if any.
    func windowReadingAloud(besides window: OpenWindow) -> OpenWindow? {
        all.first { otherWindow in otherWindow !== window && otherWindow.isReadingAloud() }
    }
}

/// Why a window cannot start what another window runs, naming that window.
enum OtherWindowActivity: LocalizedError, Equatable {
    case recording(windowName: String)
    case readingAloud(windowName: String)

    var errorDescription: String? {
        switch self {
        case .recording(let windowName): "A recording is running in another window (\(windowName)). Stop it there first."
        case .readingAloud(let windowName): "Read Aloud is playing in another window (\(windowName)). Stop it there to read here."
        }
    }
}
