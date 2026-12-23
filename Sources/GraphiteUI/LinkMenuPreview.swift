/**
 * File: LinkMenuPreview.swift
 * ---------------------------
 * Layer: UI
 * Description: The preview a long press on a link shows above its menu: the linked note, its section or block, as Page Preview's
 *              card shows it, read when the menu opens.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

#if canImport(UIKit)
import SwiftUI
import UIKit
import GraphiteCore

/// The preview over a link's menu: the note's name above what the note shows at the link. It only shows: a long press on
/// the link is the person's choice among the menu's entries, so nothing in the preview takes a touch.
struct LinkMenuPreviewView: View {
    let request: LinkPreviewRequest
    let reading: LinkPreviewReading
    @State private var result: LinkMenuPreviewResult = .loading

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label(title, systemImage: "doc.text")
                .font(.headline)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
            switch result {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .nothingToShow:
                Text("No preview")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .shown(let content):
                LinkPreviewBlocks(content: content, root: reading.vault.root, textSize: reading.configuration.textSize,
                                  navigate: { _, _ in }, scrollToHeading: { _ in }, openPDF: { _, _ in })
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .background(.background)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task { result = await LinkMenuPreviewResult.read(request, from: reading) }
    }

    /// The note's name as the card gives it, or the link's target while it is read.
    private var title: String {
        if case .shown(let content) = result { return content.title }
        return request.readableTarget
    }
}

/// What the preview shows while the note is read and after.
enum LinkMenuPreviewResult {
    case loading
    case nothingToShow
    case shown(LinkPreviewContent)

    static func read(_ request: LinkPreviewRequest, from reading: LinkPreviewReading) async -> LinkMenuPreviewResult {
        await reading.content(for: request).map { content in .shown(content) } ?? .nothingToShow
    }
}

/// Makes the controller UIKit shows above a link's menu.
@MainActor
enum LinkMenuPreview {
    /// How large the preview is: as wide as a phone and a little taller than wide, which the context menu fits to the screen.
    static let preferredSize = CGSize(width: 360, height: 420)

    static func controller(for request: LinkPreviewRequest, reading: LinkPreviewReading) -> UIViewController {
        let controller = UIHostingController(rootView: LinkMenuPreviewView(request: request, reading: reading))
        controller.preferredContentSize = preferredSize
        return controller
    }
}
#endif
