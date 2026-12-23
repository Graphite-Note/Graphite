/**
 * File: WorkspaceFileSharing.swift
 * --------------------------------
 * Layer: UI
 * Description: Files of the vault that leave Graphite as they are (Share… of the file list and the library, a drag, a
 *              copy): their unsaved edits are saved first, in every window, and the system's share sheet or menu shown.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import SwiftUI
import GraphiteCore
#if os(macOS)
import AppKit
#endif

/// Files saved and ready for the system's share sheet.
struct FileShareRequest: Identifiable {
    let id = UUID()
    let locations: [URL]
}

extension WorkspaceModel {
    /// Shows the system's share sheet with the files once their edits are in them. One that cannot be saved, such as a PDF
    /// another app changed meanwhile, is told, and nothing is shared.
    func shareFiles(at paths: [VaultPath]) async {
        guard let root = folderAccess?.root else { return }
        let share = UUID()
        latestFileShare = share
        do { try await saveEditsInEveryWindow(of: paths) } catch { return errorMessage.report(error) }
        // Chosen again during a slow save, Share… shows one sheet; in another vault the same paths are other files.
        guard latestFileShare == share, folderAccess?.root == root else { return }
        let locations = paths.compactMap { path in try? path.url(in: root) } // Outside the vault: nothing to share.
        if !locations.isEmpty { fileShareRequest = FileShareRequest(locations: locations) }
    }

    /// Saves the edits of items being dragged or copied out of Graphite. A failure is told; the item goes as its file is.
    func saveEditsBeforeLeaving(of paths: [VaultPath]) async {
        do { try await saveEditsInEveryWindow(of: paths) } catch { errorMessage.report(error) }
    }

    /// Saves what this window and the others hold of the files, or of those inside the folders, that is not on disk yet:
    /// notes, canvases, PDFs, and PDFs that notes show, which save themselves up to 30 seconds after a stroke. One that
    /// cannot be saved does not keep the others from it; the first failure is thrown after all were tried.
    func saveEditsInEveryWindow(of paths: [VaultPath]) async throws {
        guard let root = folderAccess?.root else { return }
        var firstFailure: (any Error)?
        for path in paths {
            guard let location = try? path.url(in: root) else { continue } // Outside the vault: no window has it open.
            do { try await saveEdits(ofItemAt: location) } catch { firstFailure = firstFailure ?? error }
            for window in processServices.openWindows.all where window !== openWindow {
                do { try await window.saveEdits(location) } catch { firstFailure = firstFailure ?? error }
            }
        }
        if let firstFailure { throw firstFailure }
    }

    /// Saves what this window holds of the file, or of those inside the folder, which can be this window's whole vault or
    /// one around it: a folder of the other window's vault can be open here as a vault of its own.
    func saveEdits(ofItemAt location: URL) async throws {
        guard let root = folderAccess?.root else { return }
        let holdsWholeVault = (Self.comparablePath(of: root) + "/").hasPrefix(Self.comparablePath(of: location) + "/")
        guard let path = holdsWholeVault ? VaultPath.root : vaultPath(for: location) else { return } // Of a vault another window has open.
        try await saveDocuments(inside: path)
        if let pdf = embeddedPDFSessions.sessionsWithUnsavedChanges(inside: location).first {
            throw PDFNotSaved(name: pdf.location.lastPathComponent)
        }
    }
}

/// What a window shows for Share…: a note's choices, or the system's share sheet for other files.
struct NoteAndFileSharePresentation: ViewModifier {
    @Binding var noteRequest: NoteShareRequest?
    @Binding var fileRequest: FileShareRequest?
    let accentColor: Color
    /// What sharing a note reads of the open vault; nil while none is open.
    let noteSource: (VaultPath) -> NoteShareSource?

    func body(content: Content) -> some View {
        content
            .modifier(NoteSharePresentation(request: $noteRequest, accentColor: accentColor, source: noteSource))
            .modifier(FileSharePresentation(request: $fileRequest))
    }
}

/// Shows the system's share sheet, on the Mac its share menu at the pointer, for the files of a request.
private struct FileSharePresentation: ViewModifier {
    @Binding var request: FileShareRequest?

    func body(content: Content) -> some View {
        #if canImport(UIKit)
        content.sheet(item: $request) { shownRequest in FileShareSheet(items: shownRequest.locations) }
        #else
        content.background { FileShareMenuPresenter(request: $request).accessibilityHidden(true) }
        #endif
    }
}

#if os(macOS)
/// The Mac's share menu, opened where Share… was chosen.
private struct FileShareMenuPresenter: NSViewRepresentable {
    @Binding var request: FileShareRequest?

    @MainActor
    final class Coordinator {
        var shownRequestIdentifier: UUID?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        guard let shownRequest = request, shownRequest.id != context.coordinator.shownRequestIdentifier else { return }
        context.coordinator.shownRequestIdentifier = shownRequest.id
        // After this update, as the menu runs its own event loop.
        Task { @MainActor in
            request = nil
            guard let window = view.window else { return }
            let pointer = view.convert(window.mouseLocationOutsideOfEventStream, from: nil), bounds = view.bounds
            // Chosen with the keyboard, the pointer may be outside the window.
            let anchor = CGRect(x: min(max(pointer.x, bounds.minX), bounds.maxX - 1), y: min(max(pointer.y, bounds.minY), bounds.maxY - 1),
                                width: 1, height: 1)
            NSSharingServicePicker(items: shownRequest.locations).show(relativeTo: anchor, of: view, preferredEdge: .minY)
        }
    }
}
#endif
