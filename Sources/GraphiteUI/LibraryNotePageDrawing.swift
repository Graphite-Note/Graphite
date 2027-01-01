/**
 * File: LibraryNotePageDrawing.swift
 * ----------------------------------
 * Layer: UI
 * Description: What drawing a note's page as a picture asks of UIKit or AppKit (`LibraryNotePagePicture`): the picture's
 *              context, colors as on light paper, rounded shapes, symbols and italic fonts, all off the main thread.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// The platform's side of a note's page. Heights count downwards in every context given.
nonisolated enum LibraryNotePageDrawing {
    #if canImport(UIKit)
    static let textOptions: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]

    /// A white picture that `draw` has drawn on.
    static func image(pixelSize: CGSize, draw: (CGContext) -> Void) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: pixelSize, format: format).image { rendererContext in
            UIColor.white.setFill()
            rendererContext.fill(CGRect(origin: .zero, size: pixelSize))
            draw(rendererContext.cgContext)
        }.cgImage
    }

    /// A color as it is on a light page, whatever the appearance.
    static func lightColor(_ color: Color) -> UIColor {
        UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
    }

    static func roundedPath(_ rect: CGRect, cornerRadius: CGFloat) -> UIBezierPath { UIBezierPath(roundedRect: rect, cornerRadius: cornerRadius) }

    static func draw(_ picture: CGImage, in rect: CGRect, of context: CGContext) { UIImage(cgImage: picture).draw(in: rect) }

    static func italic(_ font: UIFont) -> UIFont {
        guard let descriptor = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.traitItalic)) else { return font }
        return UIFont(descriptor: descriptor, size: font.pointSize)
    }

    /// A symbol in one color, as high as text of its point size draws it.
    struct Symbol {
        private let image: UIImage

        init?(_ systemName: String, pointSize: CGFloat, color: UIColor) {
            guard let image = UIImage(systemName: systemName, withConfiguration: UIImage.SymbolConfiguration(pointSize: pointSize)) else { return nil }
            self.image = image.withTintColor(color, renderingMode: .alwaysOriginal)
        }

        var size: CGSize { image.size }
        /// How far the symbol reaches above the line its text stands on.
        var heightAboveBaseline: CGFloat { image.size.height - (image.baselineOffsetFromBottom ?? 0) }

        func draw(in rect: CGRect) { image.draw(at: rect.origin) }
    }
    #else
    static let textOptions: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]

    /// A white picture that `draw` has drawn on; nil when there is no memory for it.
    static func image(pixelSize: CGSize, draw: (CGContext) -> Void) -> CGImage? {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(pixelSize.width), height: Int(pixelSize.height), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: pixelSize))
        context.translateBy(x: 0, y: pixelSize.height)
        context.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        draw(context)
        return graysOnly(of: context) ?? context.makeImage()
    }

    /// The same picture with one byte for a pixel instead of four, when it has no color, as most pages of notes have none; nil
    /// when it has some.
    private static func graysOnly(of context: CGContext) -> CGImage? {
        guard let data = context.data, let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let grays = CGColorSpace(indexedBaseSpace: colorSpace, last: 255,
                                       colorTable: (0...255).flatMap { gray in [UInt8](repeating: UInt8(gray), count: 3) })
        else { return nil }
        let width = context.width, height = context.height
        var bytes = Data(count: width * height)
        let hasColor = bytes.withUnsafeMutableBytes { (gray: UnsafeMutableRawBufferPointer) in
            for row in 0..<height {
                let pixels = UnsafeRawBufferPointer(start: data + row * context.bytesPerRow, count: width * 4).bindMemory(to: UInt32.self)
                var differences: UInt32 = 0
                for column in 0..<width {
                    let pixel = pixels[column] & 0xFFFFFF
                    differences |= (pixel >> 8 ^ pixel) & 0xFFFF
                    gray[row * width + column] = UInt8(truncatingIfNeeded: pixel)
                }
                if differences != 0 { return true }
            }
            return false
        }
        guard !hasColor, let provider = CGDataProvider(data: bytes as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width, space: grays, bitmapInfo: [], provider: provider,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// A color as it is on a light page, whatever the appearance. Read through AppKit: SwiftUI resolves a color of AppKit's on
    /// the main thread alone, and a page is drawn off it.
    static func lightColor(_ color: Color) -> NSColor {
        let color = NSColor(color)
        var lightColor = color
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance { lightColor = color.usingColorSpace(.sRGB) ?? color }
        return lightColor
    }

    static func roundedPath(_ rect: CGRect, cornerRadius: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)
    }

    /// The context counts downwards and a picture's rows upwards.
    static func draw(_ picture: CGImage, in rect: CGRect, of context: CGContext) {
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(picture, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }

    static func italic(_ font: NSFont) -> NSFont {
        NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.italic)), size: font.pointSize) ?? font
    }

    /// A symbol in one color, as high as text of its point size draws it.
    struct Symbol {
        private let image: NSImage
        private let color: NSColor
        private let capHeight: CGFloat

        init?(_ systemName: String, pointSize: CGFloat, color: NSColor) {
            guard let image = NSImage(systemSymbolName: systemName, accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)) else { return nil }
            self.image = image
            self.color = color
            capHeight = NSFont.systemFont(ofSize: pointSize).capHeight
        }

        var size: CGSize { image.size }
        /// How far the symbol reaches above the line its text stands on: its middle is the middle of a capital letter.
        var heightAboveBaseline: CGFloat { (image.size.height + capHeight) / 2 }

        func draw(in rect: CGRect) {
            image.drawSymbol(in: rect, color: color)
        }
    }
    #endif
}

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
extension NSImage {
    /// Draws the image in a view whose heights count downwards.
    nonisolated func drawUpright(in rect: CGRect) { draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil) }

    /// Draws a symbol in one color, as SwiftUI draws it. A symbol given a color that shows what is under it as its palette is
    /// drawn with that color's opacity twice.
    nonisolated func drawSymbol(in rect: CGRect, color: NSColor) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        (withSymbolConfiguration(symbolConfiguration.applying(.preferringMonochrome())) ?? self).drawUpright(in: rect)
        color.setFill()
        rect.fill(using: .sourceIn)
        context.endTransparencyLayer()
    }
}
#endif
