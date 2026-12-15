/**
 * File: NativeMarkdownEditorMacTextView.swift
 * -------------------------------------------
 * Layer: UI
 * Description: What the Mac's note editor hands its text view at each update besides the text: reading, keys, link
 *              previews, plugins, the inline title, and the cover, icon and Add Property row around the title.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 15/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import GraphiteCore

extension NativeMarkdownEditor {
    /// What the Mac's text view reads from this editor besides the text: reading, keys, previews, plugins, the title and
    /// what stands above and under it.
    func pass(to textView: MarkdownMacTextView, coordinator: Coordinator) {
        textView.readAloudRange = readAloudRange
        textView.keyCommandTable = keyCommandTable
        textView.keyCommandOwner = coordinator
        if coordinator.linkPreviews.use(linkPreviews, sourceNote: session.path) { textView.updateTrackingAreas() }
        textView.readableColumnWidth = configuration.usesReadableLineLength
            ? configuration.readableColumnWidth : nil
        textView.suspendReadingFollow = suspendReadingFollow
        // Plugins that start, or start listening, after the editor was made reach it here.
        textView.pluginContextMenuItems = coordinator.actions.pluginContextMenuItems == nil ? nil : { [weak coordinator] in
            await coordinator?.actions.pluginContextMenuItems?() ?? []
        }
        textView.offerPasteToPlugins = coordinator.actions.pluginPaste
        textView.convertsPastedHTML = configuration.editingBehavior.convertsPastedHTML
        textView.inlineTitle = inlineTitle
        coordinator.updatePageHeader(of: textView, additions: noteAdditions)
        textView.updateAddPropertyRow(session: session, addProperty: actions.addProperty)
    }

    /// The theme's inline title, else the text font at 1.75 times, semibold, as on the iPad.
    var inlineTitle: (text: String, font: NSFont, color: NSColor)? {
        configuration.inlineTitle.map { title in
            (title, InlineTitleStyle.font(textSize: configuration.textSize, typography: configuration.typography, theme: configuration.theme),
             configuration.theme?.inlineTitleColor ?? .labelColor)
        }
    }
}
#endif
