/**
 * File: WorkspaceLinkedWindow.swift
 * ---------------------------------
 * Layer: UI
 * Description: Hands a link, or a file opened from another app, to the window that has its vault open.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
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
        guard !hasVaultOpen(of: url),
              let window = processServices.openWindows.windowWithVaultOpen(of: url, besides: openWindow) else { return false }
        window.bringToFront?()
        await window.follow(url)
        return true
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
