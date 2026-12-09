/**
 * File: Pasteboard.swift
 * ----------------------
 * Layer: UI
 * Description: Plain text and pictures on the system pasteboard.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.2
 * Date: 09/12/2026
 */

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Plain text on the system pasteboard.
enum Pasteboard {
    static func copy(_ text: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }

    /// A picture, as a picture's Copy Image puts it there, for pasting into a note or another app.
    static func copy(_ image: CGImage) {
        #if canImport(UIKit)
        UIPasteboard.general.image = UIImage(cgImage: image)
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([NSImage(cgImage: image, size: .zero)])
        #endif
    }

    static func copy(_ image: DecodedPlatformImage) {
        #if canImport(UIKit)
        UIPasteboard.general.image = image
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
        #endif
    }

    /// The text on the pasteboard, if any. On iPad and iPhone, iOS tells the person that
    /// Graphite read it.
    static var text: String? {
        #if canImport(UIKit)
        UIPasteboard.general.string
        #else
        NSPasteboard.general.string(forType: .string)
        #endif
    }
}
