/**
 * File: HighlightColorAppearance.swift
 * ------------------------------------
 * Layer: UI
 * Description: How each highlight colour is drawn: behind the highlighted text in the editor and the reading view,
 *              and as a swatch in the keyboard's keys and the menus.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */

import SwiftUI
import GraphiteCore
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

extension HighlightColor {
    /// The system colour of the highlight, which follows light and dark appearance. Blue is the system's light blue:
    /// Read Aloud marks the word being read in the system blue, and a blue highlight is never to be taken for it.
    var swatch: PlatformColor {
        switch self {
        case .red: .systemRed
        case .orange: .systemOrange
        case .yellow: .systemYellow
        case .green: .systemGreen
        case .blue: .systemCyan
        case .purple: .systemPurple
        }
    }

    /// Behind the highlighted text: the swatch as light as the plain highlight's yellow
    /// (`MarkdownTextStyler.highlightBackgroundColor`), so the text on it stays as legible. Made once per colour: the
    /// editor styles every highlight of a note with it.
    var background: PlatformColor { Self.backgroundByColor[self] ?? swatch }

    private static let backgroundByColor: [HighlightColor: PlatformColor] = Dictionary(uniqueKeysWithValues: allCases.map { color in
        (color, color.swatch.withAlphaComponent(MarkdownTextStyler.highlightBackgroundOpacity))
    })
}

extension HighlightColor {
    #if canImport(UIKit)
    /// The colour's dot, before its name in a menu and on the Aa panel's highlight colour key.
    var swatchImage: UIImage? { UIImage(systemName: "circle.fill")?.withTintColor(swatch, renderingMode: .alwaysOriginal) }

    var swatchSwiftUIImage: Image { swatchImage.map { image in Image(uiImage: image) } ?? Image(systemName: "circle.fill") }
    #elseif canImport(AppKit)
    /// The colour's dot, before its name in a menu, as `ColorSwatch` draws a palette colour's.
    var swatchImage: NSImage {
        let color = swatch
        let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5)).fill()
            return true
        }
        image.isTemplate = false
        return image
    }

    var swatchSwiftUIImage: Image { Image(nsImage: swatchImage) }
    #endif
}
