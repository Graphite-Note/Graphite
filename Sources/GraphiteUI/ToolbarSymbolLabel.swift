/**
 * File: ToolbarSymbolLabel.swift
 * ------------------------------
 * Layer: UI
 * Description: The label of a button in the window's toolbar, whose symbol the Mac is given as an image at the size the
 *              bar draws its symbols in rather than by name.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import SwiftUI
#if os(macOS)
import AppKit
#endif

/// A toolbar button's title and SF Symbol, drawn as `Label(_:systemImage:)` is there.
///
/// Given a name, SwiftUI looks the symbol up in the system's asset catalog for each button and each time AppKit asks for the
/// button's contents, and each search works out the preferred language again: a third of what a bar of ten buttons costs the
/// main thread (1,055 against 697 million instructions, 2026-12-31). The Mac's bar comes right after the note's text at a
/// launch and again with each document of another kind, when a person starts to type or scroll
/// (`Docs/Snappiness-Mac-todo.md` section 19).
struct ToolbarSymbolLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        #if os(macOS)
        Label { Text(title) } icon: { ToolbarSymbolImage(systemImage: systemImage) }
        #else
        Label(title, systemImage: systemImage)
        #endif
    }
}

#if os(macOS)
/// The symbol in its ordinary size, enlarged to the size the bar draws a named one in. The bar's overflow menu (») takes the
/// image without the enlarging, so its symbols are as large as every menu's.
struct ToolbarSymbolImage: View {
    let systemImage: String

    /// How the Mac's toolbar draws a named symbol, found by comparing pictures of both (`ToolbarSymbolLabelTests`).
    static let sizeInTheBar = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium, scale: .large)

    var body: some View {
        if let symbol = NSImage(systemSymbolName: systemImage, accessibilityDescription: nil),
           let size = symbol.withSymbolConfiguration(Self.sizeInTheBar)?.size {
            Image(nsImage: symbol).resizable().frame(width: size.width, height: size.height)
        } else {
            Image(systemName: systemImage)
        }
    }
}
#endif

extension Button where Label == ToolbarSymbolLabel {
    /// A button of the window's toolbar: `Button(_:systemImage:action:)` with the symbol made as an image on the Mac.
    init(_ title: String, toolbarSymbol systemImage: String, action: @escaping () -> Void) {
        self.init(action: action) { ToolbarSymbolLabel(title: title, systemImage: systemImage) }
    }
}
