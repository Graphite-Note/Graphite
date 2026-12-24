/**
 * File: FileRowPreview.swift
 * --------------------------
 * Layer: UI
 * Description: The preview above a file row's menu when it is pressed and held (the iPad's sidebar), as Files and Notes show
 *              one: the note as the reading view draws it, a picture, or the file's name and kind for any other file.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 23/12/2026
 */

import SwiftUI
import GraphiteCore

/// What the preview of a file row shows.
enum FileRowPreviewContent {
    case loading
    /// A note or a picture, read as a link's preview card reads it (`LinkPreviewReading`).
    case page(LinkPreviewContent, root: URL, textSize: Double)
    /// Nothing to draw: a PDF, a note too large to embed, an unreadable file.
    case nameOnly

    /// The preview of `path`: the card a link to it shows, without a card's header and buttons.
    static func load(path: VaultPath, reading: LinkPreviewReading?) async -> FileRowPreviewContent {
        guard let reading else { return .nameOnly }
        // A link by its whole path, from the vault's root: no folder is searched from, whichever folder the file is in.
        let request = LinkPreviewRequest(target: WikiLinkResolver.markdownTarget(for: path), isWiki: false, sourceNote: .root,
                                         anchor: .zero, trigger: .press, source: .reading)
        guard let content = await reading.content(for: request), content.path == path else { return .nameOnly }
        return .page(content, root: reading.vault.root, textSize: reading.configuration.textSize)
    }
}

/// The preview a file row's context menu shows above its entries.
struct FileRowPreview: View {
    let path: VaultPath
    let displayName: String
    let symbol: String
    /// The vault's notes as a card reads them at a text size; nil while no vault is open.
    let reading: @MainActor (DynamicTypeSize) -> LinkPreviewReading?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var content = FileRowPreviewContent.loading

    static let size = CGSize(width: 340, height: 420)
    private static let padding: CGFloat = 16

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label(displayName, systemImage: symbol)
                .font(.headline).lineLimit(1)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
            switch content {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .page(let page, let root, let textSize):
                ScrollView {
                    VStack(alignment: .leading, spacing: ReadingBlocksView.blockSpacingPoints) {
                        ReadingBlocksView(blocks: page.blocks, root: root, textSize: textSize, navigate: { _, _ in }, scrollToHeading: { _ in },
                                          openPDF: { _, _ in }, updateProperties: nil)
                    }
                    .laidOutFromTheRight(page.runsFromRightToLeft)
                    .environment(\.webFramePresentation, .placeholder)
                    .padding(Self.padding)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .scrollDisabled(true)
                .allowsHitTesting(false)
            case .nameOnly:
                VStack(spacing: 8) {
                    Image(systemName: symbol).font(.system(size: 40)).foregroundStyle(.secondary)
                    if !path.parent.rawValue.isEmpty { Text(path.parent.rawValue).font(.caption).foregroundStyle(.secondary) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(.background)
        .task(id: path) { content = await FileRowPreviewContent.load(path: path, reading: reading(dynamicTypeSize)) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Preview of \(displayName)")
    }
}

/// A file row's context menu: its entries, and on the iPad the note's preview above them. The iPhone's menu has no preview.
/// The device does not change while the app runs, so the two forms are never swapped for one another.
struct FileRowContextMenu: ViewModifier {
    let entry: VaultEntry
    let displayName: String
    let menu: VaultEntryMenu
    /// The vault's notes as a preview reads them at a text size (`WorkspaceModel.linkPreviewReading(at:)`).
    let reading: @MainActor (DynamicTypeSize) -> LinkPreviewReading?
    // The menu's preview is drawn outside the window's views and gets none of the values the window sets
    // (`PageLookLayer`): without them a `[!multi-column]` callout showed as a box titled Multi-column.
    @Environment(\.drawsCalloutLayouts) private var drawsCalloutLayouts
    @Environment(\.noteIcons) private var noteIcons
    @Environment(\.vaultRoot) private var vaultRoot

    func body(content: Content) -> some View {
        #if canImport(UIKit)
        if SettingsDevice.current == .phone {
            content.contextMenu { menu }
        } else {
            content.contextMenu { menu } preview: {
                FileRowPreview(path: entry.path, displayName: displayName, symbol: entry.listSymbol, reading: reading)
                    .environment(\.drawsCalloutLayouts, drawsCalloutLayouts)
                    .environment(\.noteIcons, noteIcons)
                    .environment(\.vaultRoot, vaultRoot)
            }
        }
        #else
        content.contextMenu { menu }
        #endif
    }
}
