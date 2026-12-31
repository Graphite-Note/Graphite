/**
 * File: DocumentCard.swift
 * ------------------------
 * Layer: UI
 * Description: The phone's drawing of an embedded file Graphite cannot show inside a note (a Word or Excel file, an
 *              archive): a card with the file's kind, name and size and an Open button, the Markdown left as written.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 31/12/2026
 */

import SwiftUI
import GraphiteCore

/// A document added from Files lands as `![[Report.docx]]`, plain Obsidian Markdown; on the phone
/// it is drawn as a card, as Messages and Mail show an attachment, rather than as its bare name.
struct DocumentCard: View {
    let path: VaultPath
    /// The file, whose size the card reads once; nil while the embed is still looked up.
    let location: URL?
    let open: () -> Void
    @State private var byteCount: Int64?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // At the largest text sizes Open goes under the name, which keeps the card's width.
        let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            HStack(spacing: 12) {
                Image(systemName: Self.systemImage(forExtension: path.fileExtension))
                    .font(.title2)
                    .foregroundStyle(.tint)
                    .frame(width: 36)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(path.name).font(.body.weight(.medium)).lineLimit(3)
                    Text(Self.details(forExtension: path.fileExtension, byteCount: byteCount))
                        .font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }
            Button("Open", action: open)
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .fixedSize()
                .frame(minHeight: GraphiteChrome.minimumTarget)
                .accessibilityLabel("Open \(path.name)")
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: GraphiteChrome.blockCornerRadius))
        .accessibilityElement(children: .contain)
        .task(id: location) {
            guard let location else { return }
            let size = await Task.detached(priority: .utility) {
                (try? FileManager.default.attributesOfItem(atPath: location.path)[.size] as? NSNumber)?.int64Value // Unreadable: the kind alone.
            }.value
            byteCount = size
        }
    }

    /// "Word document · 48 KB": the file's kind, then its size once read.
    static func details(forExtension fileExtension: String, byteCount: Int64?) -> String {
        let kind = kindName(forExtension: fileExtension)
        guard let byteCount else { return kind }
        return kind + " · " + ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file)
    }

    static func kindName(forExtension fileExtension: String) -> String {
        switch fileExtension.lowercased() {
        case "doc", "docx", "pages", "rtf", "odt": "Document"
        case "xls", "xlsx", "numbers", "csv", "ods": "Spreadsheet"
        case "ppt", "pptx", "key", "odp": "Presentation"
        case "zip", "gz", "tar", "rar", "7z": "Archive"
        case "txt", "json", "xml", "html", "css", "js", "py", "swift": "Text"
        case "": "File"
        default: fileExtension.uppercased() + " file"
        }
    }

    static func systemImage(forExtension fileExtension: String) -> String {
        switch kindName(forExtension: fileExtension) {
        case "Document": "doc.richtext"
        case "Spreadsheet": "tablecells"
        case "Presentation": "rectangle.on.rectangle"
        case "Archive": "doc.zipper"
        case "Text": "doc.plaintext"
        default: "doc"
        }
    }
}

/// The reading view's drawing of the phone's embeds: a line of pictures as a grid, a document as its card.
struct PhoneEmbedBlock: View {
    let block: RenderedBlock
    let navigate: (String, Bool) -> Void

    var body: some View {
        if case .pictureRow(_, let pictures) = block {
            PictureGridView(pictures: pictures.map { picture in .resolved(picture) })
                .modifier(ReadingPicturesAheadOfBlock(blockIdentifier: block.id))
        } else if case .documentCard(_, let path, let location) = block {
            DocumentCard(path: path, location: location) { navigate(WikiLinkResolver.markdownTarget(for: path), false) }
        }
    }
}
