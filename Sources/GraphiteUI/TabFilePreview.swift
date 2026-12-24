/**
 * File: TabFilePreview.swift
 * --------------------------
 * Layer: UI
 * Description: What a long press on a tab shows above its menu on the iPad and the iPhone: the tab's note or picture as
 *              Page Preview's card shows it, or the file's name and kind, so the person sees what the menu acts on.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import SwiftUI
import GraphiteCore

/// A tab's file above its menu, as Files and Notes show the item a menu acts on: a note or a picture as an embed of it
/// reads (Page Preview's content), read when the menu opens, never while the tab bar is drawn; any other file, an
/// empty tab or a view shows its name and symbol.
struct TabFilePreview: View {
    let title: String
    let path: VaultPath?
    /// How the vault's notes read in a preview, asked when the preview shows; nil while no vault is open.
    let reading: @MainActor () -> LinkPreviewReading?
    @State private var shown: TabFilePreviewContent?
    @Environment(\.noteTheme) private var theme

    /// The card's size for a note or a picture, about a third of a portrait iPad's width, as Files' previews are.
    static let contentSize = CGSize(width: 340, height: 420)
    private static let paddingPoints: CGFloat = 16

    /// Whether a file shows its content in the preview: a note or a picture, which an embed shows.
    static func showsContent(of path: VaultPath?) -> Bool {
        guard let path else { return false }
        switch DocumentKind(path: path) {
        case .markdown, .image: return true
        case .pdf, .media, .base, .canvas, .other: return false
        }
    }

    var body: some View {
        if let path, Self.showsContent(of: path) {
            VStack(alignment: .leading, spacing: 0) {
                header(symbol: DocumentKind(path: path).systemImage)
                Divider()
                contentBody
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .clipped()
            }
            .frame(width: Self.contentSize.width, height: Self.contentSize.height)
            .background(theme?.background.map { color in AnyShapeStyle(Color(color)) } ?? AnyShapeStyle(.background))
            .task(id: path) { shown = await Self.content(of: path, reading: reading()) }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Preview of \(title)")
            .accessibilityIdentifier("tabFilePreview")
        } else {
            header(symbol: path.map { path in DocumentKind(path: path).systemImage } ?? "doc")
                .background(.background)
                .accessibilityIdentifier("tabFilePreview")
        }
    }

    private func header(symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.headline)
            .lineLimit(2)
            .padding(Self.paddingPoints)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var contentBody: some View {
        if let shown {
            VStack(alignment: .leading, spacing: ReadingBlocksView.blockSpacingPoints) {
                // A glance at the file: the preview takes no touches, so its links and embeds have nothing to do.
                ReadingBlocksView(blocks: shown.blocks, root: shown.root, textSize: shown.textSize,
                                  navigate: { _, _ in }, scrollToHeading: { _ in }, openPDF: { _, _ in }, updateProperties: nil)
            }
            .laidOutFromTheRight(shown.runsFromRightToLeft)
            .environment(\.webFramePresentation, .placeholder)
            .padding(Self.paddingPoints)
            .allowsHitTesting(false)
        } else {
            Color.clear
        }
    }

    /// The file as an embed of it reads, built off the main actor; nil when no vault is open or the file reads as none.
    static func content(of path: VaultPath, reading: LinkPreviewReading?) async -> TabFilePreviewContent? {
        guard let reading else { return nil }
        let target = WikiLinkResolver.markdownTarget(for: path)
        let block = try? await reading.vault.embedPreview(of: target, isWiki: false, from: path, // Unreadable: no content.
                                                          configuration: reading.configuration)
        guard let content = block.flatMap({ block in LinkPreviewContent(embedPreview: block) }) else { return nil }
        return TabFilePreviewContent(blocks: content.blocks, root: reading.vault.root, textSize: reading.configuration.textSize,
                                     runsFromRightToLeft: reading.configuration.runsFromRightToLeft)
    }
}

/// What a tab's preview draws once read: the file's blocks, the vault they resolve in, and the notes' text size.
struct TabFilePreviewContent {
    let blocks: [RenderedBlock]
    let root: URL
    let textSize: Double
    /// Whether the vault is set to "Right-to-left".
    let runsFromRightToLeft: Bool
}
