/**
 * File: WorkspaceLinkPreviews.swift
 * ---------------------------------
 * Layer: UI
 * Description: What the core plugin Page Preview reads and opens in the open vault.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.4
 * Date: 29/12/2026
 */

import SwiftUI
import GraphiteCore

/// What the core plugin Page Preview reads and opens in the open vault (`LinkPreviewLayer`).
extension WorkspaceModel {
    /// How a preview card reads the vault's notes: as an embedded note reads in the reading
    /// view, without properties, at the notes' text size; nil while no vault is open.
    func linkPreviewReading(at dynamicTypeSize: DynamicTypeSize) -> LinkPreviewReading? {
        guard let vault = ReadingVault(folderAccess?.root, index, store: store) else { return nil }
        let configuration = ReadingConfiguration(usesReadableLineLength: false, usesStrictLineBreaks: vaultSettings.usesStrictLineBreaks,
                                                 runsFromRightToLeft: vaultSettings.runsFromRightToLeft,
                                                 colorsEnabled: preferences.isEnabled(.colors), paletteHexByName: preferences.colorPaletteHexByName,
                                                 showsProperties: false,
                                                 textSize: GraphitePreferences.noteTextSize(Double(appearance.baseFontSize), for: dynamicTypeSize),
                                                 drawingVersion: drawingVersion, embeddedFileChangeCounts: embeddedFileChanges.counts,
                                                 indexVersion: indexVersion, marksUnresolvedLinks: appearance.theme.style != nil)
        return LinkPreviewReading(vault: vault, configuration: configuration)
    }

    /// The vault as preview cards read it; their links open as the note's own do, their
    /// PDFs at their page; a hover on a link in a note reaches plugins that listen.
    var linkPreviewVault: LinkPreviewVault {
        let actions = LinkPreviewActions(follow: { [weak self] target, isWiki, source in
                                             Task { await self?.follow(target, from: source, isWiki: isWiki) }
                                         },
                                         openPDF: { [weak self] path, pageIndex in
                                             Task { await self?.open(path, pdfPageIndex: pageIndex) }
                                         })
        return LinkPreviewVault(clock: clock, reading: { [weak self] dynamicTypeSize in self?.linkPreviewReading(at: dynamicTypeSize) }, actions: actions,
                                announceHover: { [weak self] request in self?.communityPlugins.announceLinkHover(request) })
    }
}
