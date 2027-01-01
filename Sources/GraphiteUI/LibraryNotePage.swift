/**
 * File: LibraryNotePage.swift
 * ---------------------------
 * Layer: UI
 * Description: A note's tile in the library, drawn as a page of its reading view.
 *
 * Authors: Bahey Shalash, felixchvl
 * Version: 0.5
 * Date: 31/12/2026
 */

import SwiftUI
import GraphiteCore

/// A note's tile drawn as a page of its reading view: the start of the note laid out at a
/// document's width, in its real type sizes and wrapping, then scaled down to the tile, as
/// the Files app shows a document's first page. The page is light whatever the appearance,
/// as paper is. In a vault that runs from right to left (`vaultSide`) its blocks start at its right, and each block with a
/// letter starts from that letter's side, as in the note.
struct LibraryNotePage: View {
    let summary: NotePreviewSummary
    let picture: CGImage?
    let displayScale: CGFloat
    /// Width over height: a portrait page in the library, the card's shape in the tab overview.
    var pageAspectRatio: CGFloat = Self.portraitAspectRatio
    @Environment(\.vaultSide) private var vaultSide

    /// The width the note is laid out at before scaling, in points: about a phone's reading
    /// width, so lines wrap as they would on a page.
    /// These sizes are shared with `LibraryNotePagePicture`, which draws the same page off the main thread for the
    /// library's grid.
    nonisolated static let pageWidthPoints: CGFloat = 300
    nonisolated static let portraitAspectRatio: CGFloat = 0.77
    nonisolated static let pageMarginPoints: CGFloat = 20
    nonisolated static let blockSpacingPoints: CGFloat = 7
    nonisolated static let textPointSize: CGFloat = 12
    nonisolated static let listIndentPoints: CGFloat = 16
    nonisolated static let listMarkerSpacingPoints: CGFloat = 6
    nonisolated static let maximumPictureHeightPoints: CGFloat = 140

    var body: some View {
        Color.white
            .aspectRatio(pageAspectRatio, contentMode: .fit)
            .overlay(alignment: .topLeading) {
                GeometryReader { geometry in
                    page
                        .frame(width: Self.pageWidthPoints, height: Self.pageWidthPoints / pageAspectRatio, alignment: .topLeading)
                        .scaleEffect(geometry.size.width / Self.pageWidthPoints, anchor: .topLeading)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
            .environment(\.colorScheme, .light)
            .accessibilityHidden(true)
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: Self.blockSpacingPoints) {
            ForEach(Array(summary.blocks.enumerated()), id: \.offset) { _, block in
                blockView(block).startingFromTheSide(ofFirstLetterIn: block.readText)
            }
        }
        .laidOutFromTheRight(vaultSide == .rightToLeft)
        // Text without a letter reads from the block's side too (`LaidOutFromItsSide`).
        .writingDirection(strategy: vaultSide == .rightToLeft ? .layoutBased : .default)
        .padding(Self.pageMarginPoints)
        .foregroundStyle(Color.black)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Every line wraps to its full height, as on a page; what passes the page's bottom
        // edge is cut there rather than squeezing each line to one.
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func blockView(_ block: NotePreviewSummary.Block) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(text)
                .font(.system(size: Self.headingPointSize(level: level), weight: level <= 2 ? .bold : .semibold))
                .padding(.top, level <= 2 ? 4 : 2)
        case .paragraph(let text):
            Text(text).font(.system(size: Self.textPointSize))
        case .listItem(let marker, let depth, let text):
            listRow(depth: depth) { Text(marker).font(.system(size: Self.textPointSize)).foregroundStyle(.secondary) } text: { Text(text) }
        case .task(let isDone, let depth, let text):
            taskRow(isDone: isDone, depth: depth, text: text)
        case .quote(let text):
            Text(text)
                .font(.system(size: Self.textPointSize))
                .foregroundStyle(.secondary)
                .padding(.leading, 10)
                .overlay(alignment: .leading) { Rectangle().fill(.quaternary).frame(width: 3) }
        case .callout(let type, let title):
            calloutHeader(type: type, title: title)
        case .code(let code):
            Text(code)
                .font(.system(size: 10, design: .monospaced))
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(white: 0.95), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .environment(\.layoutDirection, .leftToRight)
        case .rule:
            Rectangle().fill(.quaternary).frame(height: 1).padding(.vertical, 3)
        case .picture:
            if let picture {
                Image(decorative: picture, scale: displayScale)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxHeight: Self.maximumPictureHeightPoints, alignment: .leading)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
        }
    }

    private func taskRow(isDone: Bool, depth: Int, text: AttributedString) -> some View {
        listRow(depth: depth) {
            Image(systemName: isDone ? "checkmark.square.fill" : "square")
                .font(.system(size: 11))
                .foregroundStyle(isDone ? Color.accentColor : Color.secondary)
        } text: {
            Text(text).strikethrough(isDone).foregroundStyle(isDone ? .secondary : .primary)
        }
    }

    private func calloutHeader(type: String, title: AttributedString) -> some View {
        // The icon and colors the note itself draws the callout with.
        let appearance = CalloutAppearance(type: type.lowercased())
        return Label { Text(title).font(.system(size: Self.textPointSize, weight: .semibold)) } icon: {
            Image(systemName: appearance.systemImage).font(.system(size: 11))
        }
        .foregroundStyle(appearance.titleColor)
        .padding(.horizontal, 10).padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(appearance.color.opacity(CalloutAppearance.tintOpacity), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func listRow<Marker: View, Content: View>(depth: Int, @ViewBuilder marker: () -> Marker, @ViewBuilder text: () -> Content) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Self.listMarkerSpacingPoints) {
            marker()
            text().font(.system(size: Self.textPointSize))
        }
        .padding(.leading, CGFloat(depth) * Self.listIndentPoints)
    }

    nonisolated static func headingPointSize(level: Int) -> CGFloat {
        switch level {
        case 1: 22
        case 2: 18
        case 3: 15
        default: 13
        }
    }
}

extension NotePreviewSummary.Block {
    /// The words whose first letter says which side of the page the block starts from; none for code and pictures.
    var readText: String {
        switch self {
        case .heading(_, let text), .paragraph(let text), .listItem(_, _, let text), .task(_, _, let text), .quote(let text), .callout(_, let text):
            String(text.characters)
        case .code, .rule, .picture: ""
        }
    }
}
