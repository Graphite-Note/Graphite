/**
 * File: EmbeddedPDFPhoneToolbar.swift
 * -----------------------------------
 * Layer: UI
 * Description: The bar of a PDF embedded in a note, laid out for the iPhone's width: thumbnails, the page field,
 *              Annotate, Add Image while annotating, a More menu with the zoom, and Open in PDF View, each at least
 *              44 points wide. The wide bar's two zoom buttons and the file's name do not fit a note's column.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

#if canImport(UIKit)
import SwiftUI

struct EmbeddedPDFPhoneToolbar<PageField: View, ImageMenu: View>: View {
    /// The bar's height: the system's smallest touch target.
    static var height: CGFloat { 44 }

    let isReady: Bool
    let showsThumbnails: Bool
    let toggleThumbnails: () -> Void
    let pageField: PageField
    /// "Saving…" or "Edited"; nil when nothing is waiting to be saved.
    let statusText: String?
    let isAnnotating: Bool
    let canToggleAnnotating: Bool
    let toggleAnnotating: () -> Void
    let imageMenu: ImageMenu
    let zoomOut: () -> Void
    let zoomIn: () -> Void
    let openInPane: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Group {
                button(showsThumbnails ? "Hide Thumbnails" : "Show Thumbnails", systemImage: "sidebar.left", isActive: showsThumbnails,
                       action: toggleThumbnails)
                pageField.fixedSize()
            }
            .disabled(!isReady)
            Spacer(minLength: 4)
            if let statusText {
                Text(statusText).font(.caption2).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                    .contentTransition(.opacity)
                    .transition(.opacity)
            }
            button(isAnnotating ? "Stop Annotating" : "Annotate", systemImage: isAnnotating ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle",
                   isActive: isAnnotating, action: toggleAnnotating)
                .disabled(!canToggleAnnotating)
            imageMenu
            Menu {
                Button("Zoom In", systemImage: "plus.magnifyingglass", action: zoomIn)
                Button("Zoom Out", systemImage: "minus.magnifyingglass", action: zoomOut)
            } label: {
                Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: Self.height)
            }
            .accessibilityLabel("More")
            .disabled(!isReady)
            button("Open in PDF View", systemImage: "arrow.up.left.and.arrow.down.right", isActive: false, action: openInPane)
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 4)
        .animation(GraphiteMotion.animation(for: .control), value: statusText)
        .frame(height: Self.height)
        // A bar stops growing at the largest standard text size, as the system's bars do.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func button(_ title: String, systemImage: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: systemImage, action: action)
            .labelStyle(.iconOnly)
            .frame(minWidth: 44, minHeight: Self.height)
            .background(isActive ? AnyShapeStyle(.tint.opacity(0.15)) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityShowsLargeContentViewer()
    }
}
#endif
