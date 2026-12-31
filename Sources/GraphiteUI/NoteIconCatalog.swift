/**
 * File: NoteIconCatalog.swift
 * ---------------------------
 * Layer: UI
 * Description: The icons of a window's vault by note path, read from the index while the Icons, Banners and Columns
 *              core plugin is on, for the file list, tabs, the quick switcher, links and Library mode.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 23/12/2026
 */

import SwiftUI
import Observation
import os
import GraphiteCore

/// The notes of the open vault that have an icon. Empty in a vault without `icon` properties, where drawing a row
/// costs one empty-dictionary test.
@MainActor @Observable
final class NoteIconCatalog {
    private(set) var iconsByPath: [VaultPath: NoteIcon] = [:]
    /// The icons for the reading view's links (`NoteIconLinkPrefixes`), made when the icons change.
    private(set) var linkPrefixes = NoteIconLinkPrefixes.none
    private var changeCount = 0
    /// The vault the icons' pictures are in, set with each reload.
    private(set) var root: URL?
    /// The decoded pictures of picture icons, shared by every place that draws one.
    let pictures = NoteIconPictures()

    /// Where the picture of a picture icon is read from; nil before a vault is read.
    func pictureLocation(of source: NoteBanner.Source) -> NoteIconPictureLocation? {
        root.flatMap { vaultRoot in NoteIconPictureLocation(source: source, root: vaultRoot) }
    }

    func icon(of path: VaultPath) -> NoteIcon? {
        iconsByPath.isEmpty ? nil : iconsByPath[path]
    }

    /// The read under way, and the source asked for since it started.
    private var reloadWorker: Task<Void, Never>?
    private var pendingSource: (index: (any NoteIconLookup)?, root: URL?)?

    /// Reads the icons again, after the read under way if there is one. No read is cut short by a newer request, and
    /// the newest request is answered by a read that starts after it: while a large vault's first index is written,
    /// each change asks again, and a read cancelled by the next one left the links of such a vault without icons until
    /// the index stopped changing.
    func requestReload(from index: (any NoteIconLookup)?, root: URL?) {
        pendingSource = (index, root)
        guard reloadWorker == nil else { return }
        reloadWorker = Task { [weak self] in
            while let self, let source = self.pendingSource {
                self.pendingSource = nil
                await self.reload(from: source.index, root: source.root)
            }
            self?.reloadWorker = nil
        }
    }

    /// Waits for the reads asked for so far (tests).
    func finishReloading() async {
        while let worker = reloadWorker { await worker.value }
    }

    /// Reads the icons again from `index`, or forgets them all without one. Observers are told only when an icon
    /// changed, so an index change that touched no `icon` property redraws nothing.
    func reload(from index: (any NoteIconLookup)?, root: URL? = nil) async {
        self.root = root
        guard let index else { replaceIcons(with: [:]); return }
        do {
            let icons = try await index.noteIcons()
            guard !Task.isCancelled else { return }
            replaceIcons(with: icons)
        } catch {
            // The icons already shown stay: a failed read is not a vault without icons.
            Self.logger.error("Note icons could not be read: \(String(describing: error), privacy: .private)")
        }
    }

    private func replaceIcons(with icons: [VaultPath: NoteIcon]) {
        // A copy of a vault has the same icons at the same paths, but its pictures are its own.
        let isAnotherVaultsPictures = !icons.isEmpty && root != linkPrefixes.root
        guard icons != iconsByPath || isAnotherVaultsPictures else { return }
        iconsByPath = icons
        changeCount += 1
        linkPrefixes = NoteIconLinkPrefixes(iconsByPath: icons, root: root, version: changeCount)
    }

    private static let logger = Logger(subsystem: "com.graphite.study", category: "NoteIcons")
}

/// The icons of the notes, which the reading view puts before the text of links to them, with the vault their
/// pictures are in.
///
/// Two values are equal when their versions are: a version names one set of icons of one catalog, so comparing it
/// stands for comparing every entry, which a reading configuration is compared by at every update of its pane.
struct NoteIconLinkPrefixes: Equatable, Sendable {
    let iconsByPath: [VaultPath: NoteIcon]
    let root: URL?
    let version: Int

    static let none = NoteIconLinkPrefixes(iconsByPath: [:], root: nil, version: 0)

    nonisolated static func ==(leftPrefixes: NoteIconLinkPrefixes, rightPrefixes: NoteIconLinkPrefixes) -> Bool {
        leftPrefixes.version == rightPrefixes.version
    }
}

extension EnvironmentValues {
    /// The window's note icons; nil while the Icons, Banners and Columns core plugin is off.
    @Entry var noteIcons: NoteIconCatalog? = nil
}

/// The icons of a vault's notes by path, read from its index: the catalog's read port (Docs/solid/rewrite-foundations.md
/// section 3.3 rule 3), answered by `VaultIndex` (WorkspaceModel.swift).
protocol NoteIconLookup: Sendable {
    func noteIcons() async throws -> [VaultPath: NoteIcon]
}

/// The open vault's index and a key that changes whenever its icons may have: another vault, or a change of the
/// index's properties (`WorkspaceModel.structureVersion`).
struct NoteIconSource {
    let index: (any NoteIconLookup)?
    /// The vault the icons' pictures are in.
    let root: URL?
    let reloadKey: String
}

/// The Icons, Banners and Columns core plugin's part of a window: owns the window's `NoteIconCatalog` while the plugin is
/// on and reads it again when `source` says the icons may have changed, and tells the notes to lay callouts out as the
/// plugin does. Off, there is no catalog and no query. `source` is read here rather than by the window's root view,
/// which then does not draw again each time the index changes.
struct PageLookLayer: ViewModifier {
    let isEnabled: Bool
    let source: () -> NoteIconSource
    @State private var catalog: NoteIconCatalog?

    func body(content: Content) -> some View {
        let currentSource = source()
        content
            .environment(\.noteIcons, catalog)
            // Where pictures are read for their thumbnails (`VaultPictureThumbnail`), whether the plugin is on or not.
            .environment(\.vaultRoot, currentSource.root)
            .environment(\.drawsCalloutLayouts, isEnabled)
            .task(id: "\(isEnabled)|\(currentSource.reloadKey)") {
                guard isEnabled else { catalog = nil; return }
                let shownCatalog = catalog ?? NoteIconCatalog()
                catalog = shownCatalog
                shownCatalog.requestReload(from: currentSource.index, root: currentSource.root)
            }
    }
}
