/**
 * File: ColorSwatch.swift
 * -----------------------
 * Layer: UI
 * Description: A small filled circle in a palette colour, drawn before the colour's name in menus so the colour is seen as
 *              well as read, in the Aa panel's color menu, Format › Color and the Mac's menus alike.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */

import SwiftUI
import GraphiteCore
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// The swatch of a hex colour, as an image that keeps its colour in a menu (a menu draws a symbol in one colour otherwise).
enum ColorSwatch {
    private static func platformColor(hex: String) -> PlatformColor {
        ThemeColor(hex: hex).map(NoteThemeStyle.platformColor) ?? .gray
    }

    #if canImport(UIKit)
    static func uiImage(hex: String) -> UIImage? {
        UIImage(systemName: "circle.fill")?.withTintColor(platformColor(hex: hex), renderingMode: .alwaysOriginal)
    }

    static func image(hex: String) -> Image {
        uiImage(hex: hex).map { image in Image(uiImage: image) } ?? Image(systemName: "circle.fill")
    }
    #elseif canImport(AppKit)
    static func nsImage(hex: String) -> NSImage {
        let color = platformColor(hex: hex)
        let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5)).fill()
            return true
        }
        image.isTemplate = false
        return image
    }

    static func image(hex: String) -> Image { Image(nsImage: nsImage(hex: hex)) }
    #endif
}
