/**
 * File: WorkspaceLinkedWindow.swift
 * ---------------------------------
 * Layer: UI
 * Description: Hands a link, or a file opened from another app, to the window that has its vault open, or on the Mac to
 *              a new window for a vault inside the one that is open.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteApple

/// The system gives a link, or a file opened from the Finder, to any of the Mac's windows. The window that has its vault
/// open is the one to show it: followed where it arrived, a link replaced that window's vault, and a file of the other
/// window's vault was copied into this one.
extension WorkspaceModel {
    /// Brings forward another window with the vault of `url` open and lets it follow `url`; false when this window has that
    /// vault open itself, or no other does, and follows it here.
    func followInWindowWithItsVault(_ url: URL) async -> Bool {
        if let location = Self.fileSystemLocation(namedBy: url) { return await followInWindow(ofVaultHolding: location, url) }
        guard !hasVaultOpen(of: url),
              let window = processServices.openWindows.windowWithVaultOpen(of: url, besides: openWindow) else { return false }
        await follow(url, in: window)
        return true
    }

    /// A file belongs to the innermost known vault around it, as in Obsidian. On the Mac that vault gets a window of its
    /// own when only a vault around it is open, so the person loses neither: the window with the outer vault stays as it
    /// is. A file that is in a tab already is shown there: opened twice, it would be written from two windows.
    private func followInWindow(ofVaultHolding location: URL, _ url: URL) async -> Bool {
        guard let vault = await knownVault(holding: location)?.vault, vault.id != currentVaultIdentifier else { return false }
        let windows = processServices.openWindows
        if let window = windows.windowWithVaultOpen(vault.id, besides: openWindow) {
            await follow(url, in: window)
            return true
        }
        #if os(macOS)
        let otherWindow = windows.windowWithVaultOpen(of: url, besides: openWindow)
        guard hasVaultOpen(of: url) || otherWindow != nil, !hasFileInTab(at: location) else { return false }
        let windowToShowIt: OpenWindow?
        if let otherWindow, otherWindow.hasFileInTab(location) { windowToShowIt = otherWindow } else { windowToShowIt = await newWindow(on: vault) }
        guard let windowToShowIt else { return false }
        await follow(url, in: windowToShowIt)
        return true
        #else
        return false
        #endif
    }

    private func follow(_ url: URL, in window: OpenWindow) async {
        window.bringToFront?()
        await window.follow(url)
    }

    /// Follows what another window handed over, once this one has restored its vault's tabs. A file is shown at once, not
    /// in its turn among the files opened here: two windows handing each other files would wait for one another.
    func followFromAnotherWindow(_ url: URL) async {
        await windowVaultOpening?.value
        if url.isFileURL, let path = vaultPath(for: url) {
            _ = await open(path)
        } else {
            await handle(url)
        }
    }

    /// Asks for a window on `vault`, with its last tabs, and waits until it has the vault open; nil when it has not after a
    /// time no person would wait longer, as when the vault's folder is gone.
    private func newWindow(on vault: KnownVault) async -> OpenWindow? {
        let windows = processServices.openWindows
        let openings = windows.vaultOpenings()
        let request = GraphiteWindowContent(vaultIdentifier: vault.id)
        newWindowRequest = request
        let waiting = Task { [openWindow] () -> OpenWindow? in
            for await _ in openings {
                if let window = windows.windowWithVaultOpen(vault.id, besides: openWindow) { return window }
            }
            return nil
        }
        let timeLimit = Task { [clock] in
            try? await clock.sleep(for: Self.longestWaitForNewWindow) // Cancelled: the window is there.
            waiting.cancel()
        }
        let window = await waiting.value
        timeLimit.cancel()
        if window == nil, newWindowRequest == request { newWindowRequest = nil }
        return window
    }

    private static let longestWaitForNewWindow = Duration.seconds(10)

    func hasFileInTab(at location: URL) -> Bool {
        vaultPath(for: location).map { path in layout.tabID(showing: path) != nil } ?? false
    }

    /// The place in the file system that a file, or a link with a full path, names.
    private static func fileSystemLocation(namedBy url: URL) -> URL? {
        if url.isFileURL { return url }
        switch VaultURI(url: url)?.action {
        case .open(_, let path?), .new(_, _, let path?, _, _, _, _): return URL(fileURLWithPath: path)
        case .open, .new, .search, .daily, .dailyText, .read, .guide, .plugin, nil: return nil
        }
    }

    /// Whether the vault that `url` names, or holds the file it names, is the one open here. A link that names no vault
    /// belongs to none: it is followed where it arrived.
    func hasVaultOpen(of url: URL) -> Bool {
        if url.isFileURL { return vaultPath(for: url) != nil }
        guard let link = VaultURI(url: url) else { return false }
        switch link.action {
        case .open(_, let fileSystemPath?), .new(_, _, let fileSystemPath?, _, _, _, _):
            return vaultPath(for: URL(fileURLWithPath: fileSystemPath)) != nil
        case .guide(_, _, let device):
            return hasGuideVaultOpen(of: device ?? .current)
        case .open, .new, .search, .daily, .dailyText, .read, .plugin:
            return link.vault.map { vaultName in isCurrentVault(named: vaultName) } ?? false
        }
    }

    /// Whether the reader's copy of the Graphite Guide vault of `device` is the vault open here.
    private func hasGuideVaultOpen(of device: GuideDevice) -> Bool {
        guard let root = folderAccess?.root,
              let documentsFolder = try? VaultLocator.applicationDocumentsFolder() else { return false } // without the folder there is no copy to have open
        let copy = GuideVaultCopy(of: device, on: .current, documentsFolder: documentsFolder, defaults: deviceDefaults)
        guard let copyName = copy.existingCopyName() else { return false }
        return Self.comparablePath(of: root) == Self.comparablePath(of: documentsFolder.appendingPathComponent(copyName, isDirectory: true))
    }
}

#if os(macOS)
import AppKit
import SwiftUI

/// Lets the window this view is in be brought to the front (`OpenWindow.bringToFront`).
struct WindowBroughtToFront: NSViewRepresentable {
    let openWindow: OpenWindow

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        openWindow.bringToFront = { [weak view] in
            guard let window = view?.window else { return }
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
#endif
