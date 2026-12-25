/**
 * File: OpenWindows.swift
 * -----------------------
 * Layer: UI
 * Description: The windows of the process, for what only one may run at a time and for quitting.
 *
 * Authors: Bahey Shalash
 * Version: 0.12
 * Date: 25/12/2026
 */

import Foundation
import GraphiteCore

/// One window's part in what the windows of the process share: its name, and whether it
/// records. Its workspace makes it and keeps it; the registry holds it weakly,
/// so a window let go of leaves the list by itself.
@MainActor
final class OpenWindow {
    /// The window as its title bar names it: the document it shows and its vault.
    let name: () -> String
    let isRecording: () -> Bool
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
    /// Closes the window's tabs of a file, or of those inside a folder, that another window has deleted.
    let closeTabsOfDeletedItem: (_ item: URL) -> Void
    /// Brings the window's file lists up to date with a file or folder that another window has made or deleted.
    let showInListings: (_ item: URL) -> Void
    /// The canvases in the window's tabs.
    let openCanvases: () -> [CanvasSession]
    /// The PDFs in the window's tabs.
    let openPDFs: () -> [PDFSession]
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
    /// Reads the types and the choices of the vault's properties again, which another window on the vault has changed.
    let readPropertySettingsAgain: () -> Void
    /// Reads the vault's settings again, one of whose files another window on the vault has written.
    let settingsFileWasWritten: (_ location: URL) -> Void
    /// Follows an item another window on the vault has moved, where macOS does not report the move.
    let itemWasMoved: @MainActor (_ oldPath: VaultPath, _ newPath: VaultPath) async -> Void
    /// Puts the window in front of the others, out of the Dock if it was there. The Mac's window sets it; nil where
    /// there is no window to bring, as for the workspace of Settings with none open.
    var bringToFront: (() -> Void)?
    /// What the window does for the recording shortcuts. Its workspace sets it.
    var recordingCommands: RecordingWindowCommands?
    /// What the window does for writing made while one of the windows records. Its workspace sets it.
    var recordedWriting: RecordedWritingCommands?
    /// Whether the window has opened the vault it was opened with, or found that there is none to open.
    fileprivate(set) var hasSettled = false

    init(name: @escaping () -> String, isRecording: @escaping () -> Bool,
         saveOpenDocuments: @escaping @MainActor () async throws -> Void,
         hasMoreToSave: @escaping () -> Bool = { false }, lossesByQuitting: @escaping () -> [String] = { [] },
         keepUnsavedDocuments: @escaping @MainActor (_ writesPDFCopies: Bool) async -> Bool,
         presentProblem: @escaping (String) -> Void, hasVaultOpen: @escaping (_ url: URL) -> Bool,
         openVaultIdentifier: @escaping () -> UUID?, hasFileInTab: @escaping (_ location: URL) -> Bool,
         follow: @escaping @MainActor (_ url: URL) async -> Void,
         corePluginDidSwitch: @escaping (_ plugin: CorePlugin, _ isEnabled: Bool) -> Void,
         saveCanvases: @escaping @MainActor (_ folder: URL) async -> [URL] = { _ in [] },
         saveEdits: @escaping @MainActor (_ item: URL) async throws -> Void = { _ in },
         closeTabsOfDeletedItem: @escaping (_ item: URL) -> Void = { _ in },
         showInListings: @escaping (_ item: URL) -> Void = { _ in }, openCanvases: @escaping () -> [CanvasSession] = { [] },
         openPDFs: @escaping () -> [PDFSession] = { [] },
         readPropertySettingsAgain: @escaping () -> Void = {}, settingsFileWasWritten: @escaping (_ location: URL) -> Void = { _ in },
         itemWasMoved: @escaping @MainActor (_ oldPath: VaultPath, _ newPath: VaultPath) async -> Void = { _, _ in }) {
        self.name = name
        self.isRecording = isRecording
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
        self.closeTabsOfDeletedItem = closeTabsOfDeletedItem
        self.showInListings = showInListings
        self.openCanvases = openCanvases
        self.openPDFs = openPDFs
        self.readPropertySettingsAgain = readPropertySettingsAgain
        self.settingsFileWasWritten = settingsFileWasWritten
        self.itemWasMoved = itemWasMoved
    }
}

/// The windows of the process, for what only one window may run at a time, one recording
/// (one microphone and camera), and for quitting, which waits for every window's saves.
@MainActor
final class OpenWindows {
    private struct WeakWindow {
        weak var window: OpenWindow?
    }

    private var windows: [WeakWindow] = []
    /// Who waits for a window to open a vault (`vaultOpenings`).
    private var vaultOpeningContinuations: [UUID: AsyncStream<Void>.Continuation] = [:]
    private weak var frontWindow: OpenWindow?
    /// Who waits for the windows to change, each until one settles, comes to the front or closes, or its time is up.
    private var windowChangeWaits: [UUID: CheckedContinuation<Void, Never>] = [:]
    /// A recording shortcut is making its note and starting, in whichever window: another one would make a second note and
    /// take the first one's recording for its own.
    var isRecordingShortcutStarting = false

    /// Every open window, in the order they opened.
    var all: [OpenWindow] { windows.compactMap(\.window) }

    func add(_ window: OpenWindow) {
        windows.removeAll { entry in entry.window == nil || entry.window === window }
        windows.append(WeakWindow(window: window))
    }

    func remove(_ window: OpenWindow) {
        windows.removeAll { entry in entry.window == nil || entry.window === window }
        windowsChanged()
    }

    func windowCameToFront(_ window: OpenWindow) {
        frontWindow = window
        windowsChanged()
    }

    /// The window has opened its vault, or has none to open, and can be asked to do something.
    func windowHasSettled(_ window: OpenWindow) {
        window.hasSettled = true
        windowsChanged()
    }

    private func windowsChanged() {
        let endedWaits = windowChangeWaits.values
        windowChangeWaits = [:]
        for wait in endedWaits { wait.resume() }
    }

    /// The window to act in for something asked for outside Graphite: the one that was in front last, and with none the newest
    /// that has settled. While the one in front has not settled there is none: the person means that one, not another.
    private var windowToActIn: OpenWindow? {
        let openWindows = all
        guard let front = openWindows.first(where: { window in window === frontWindow }) else { return openWindows.last(where: \.hasSettled) }
        return front.hasSettled ? front : nil
    }

    /// The window to act in, waiting for it while Graphite launches.
    /// - Returns: When the window in front has not opened its vault within `limit`, another that has; nil without one.
    func settledWindow(within limit: Duration, clock: any ApplicationClock) async -> OpenWindow? {
        let deadline = clock.now + limit
        while windowToActIn == nil, clock.now < deadline { await nextWindowChange(within: deadline - clock.now, clock: clock) }
        return windowToActIn ?? all.last(where: \.hasSettled)
    }

    private func nextWindowChange(within limit: Duration, clock: any ApplicationClock) async {
        let waitIdentifier = UUID()
        let timeLimit = Task { [weak self] in
            do { try await clock.sleep(for: limit) } catch { return }
            self?.windowChangeWaits.removeValue(forKey: waitIdentifier)?.resume()
        }
        await withCheckedContinuation { continuation in windowChangeWaits[waitIdentifier] = continuation }
        timeLimit.cancel()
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
}

/// Why a window cannot start what another window runs, naming that window.
enum OtherWindowActivity: LocalizedError, Equatable {
    case recording(windowName: String)

    var errorDescription: String? {
        switch self {
        case .recording(let windowName): "A recording is running in another window (\(windowName)). Stop it there first."
        }
    }
}
