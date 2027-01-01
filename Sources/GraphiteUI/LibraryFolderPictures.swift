/**
 * File: LibraryFolderPictures.swift
 * ---------------------------------
 * Layer: UI
 * Description: The folders of the library's grid as pictures, each look drawn once from the SwiftUI drawing the folder
 *              popover shows.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 31/12/2026
 */

import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif
import GraphiteCore

/// What a folder is drawn for.
struct LibraryFolderSurroundings: Hashable {
    let displayScale: CGFloat
    let isDark: Bool
    let hasIncreasedContrast: Bool
}

/// The pictures of folder looks already drawn, bounded by count. A folder of hundreds of folders has a few looks: a cell
/// that scrolls on screen takes the picture of its look instead of drawing the folder again.
@MainActor
final class LibraryFolderPictures {
    /// What a folder's picture depends on. The folder's own picture counts by identity: another picture is another object.
    private final class Key: NSObject {
        let style: FolderStyle?
        let ownPicture: ObjectIdentifier?
        let symbolPointSize: CGFloat
        let surroundings: LibraryFolderSurroundings

        init(style: FolderStyle?, ownPicture: CGImage?, symbolPointSize: CGFloat, surroundings: LibraryFolderSurroundings) {
            self.style = style
            self.ownPicture = ownPicture.map(ObjectIdentifier.init)
            self.symbolPointSize = symbolPointSize
            self.surroundings = surroundings
        }

        override var hash: Int {
            var hasher = Hasher()
            hasher.combine(style?.color)
            hasher.combine(style?.mark)
            hasher.combine(ownPicture)
            return hasher.finalize()
        }

        override func isEqual(_ object: Any?) -> Bool {
            guard let other = object as? Key else { return false }
            return other.style == style && other.ownPicture == ownPicture && other.symbolPointSize == symbolPointSize
                && other.surroundings == surroundings
        }
    }

    /// A drawn folder with the picture it was drawn from, kept so that no other picture takes its identity meanwhile.
    private final class Drawing {
        let image: CGImage
        let ownPicture: CGImage?

        init(image: CGImage, ownPicture: CGImage?) {
            self.image = image
            self.ownPicture = ownPicture
        }
    }

    /// More looks than a screen of folders shows; each is about 0.2 MB.
    static let maximumDrawingCount = 80

    private let drawings = NSCache<Key, Drawing>()

    init() { drawings.countLimit = Self.maximumDrawingCount }

    /// The folder in `style`, with its own picture once it was read, in the color `tint` has in its surroundings.
    func picture(style: FolderStyle?, tileImage: FolderTileImage?, symbolPointSize: CGFloat, surroundings: LibraryFolderSurroundings,
                 tint: () -> Color) -> CGImage? {
        let ownPicture: CGImage? = switch tileImage {
        case .appleArt(let art): art
        case .picture(let picture): picture
        case nil: nil
        }
        let key = Key(style: style, ownPicture: ownPicture, symbolPointSize: symbolPointSize, surroundings: surroundings)
        if let drawing = drawings.object(forKey: key) { return drawing.image }
        #if os(macOS)
        // A folder without a mark, or whose picture is being read. SwiftUI's renderer would take about 200 MB for some seconds to draw what stands in for it.
        if tileImage == nil, style?.mark == nil,
           let symbol = Self.symbolPicture(pointSize: symbolPointSize, scale: surroundings.displayScale, color: NSColor(tint())) {
            drawings.setObject(Drawing(image: symbol, ownPicture: nil), forKey: key)
            return symbol
        }
        #endif
        let folder = FolderArtView(style: style, image: tileImage, symbolPointSize: symbolPointSize, tint: tint())
            .environment(\.colorScheme, surroundings.isDark ? .dark : .light)
            .environment(\.displayScale, surroundings.displayScale)
        let renderer = ImageRenderer(content: folder)
        renderer.scale = surroundings.displayScale
        guard let image = renderer.cgImage else { return nil }
        drawings.setObject(Drawing(image: image, ownPicture: ownPicture), forKey: key)
        return image
    }

    #if os(macOS)
    private static func symbolPicture(pointSize: CGFloat, scale: CGFloat, color: NSColor) -> CGImage? {
        guard let symbol = NSImage(systemSymbolName: "folder.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int((symbol.size.width * scale).rounded(.up)), height: Int((symbol.size.height * scale).rounded(.up)),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        symbol.drawSymbol(in: CGRect(origin: .zero, size: symbol.size), color: color)
        return context.makeImage()
    }
    #endif

    #if os(iOS)
    /// The folder for the appearance and scale of `traits`.
    func image(style: FolderStyle?, tileImage: FolderTileImage?, symbolPointSize: CGFloat, traits: UITraitCollection) -> UIImage? {
        let surroundings = LibraryFolderSurroundings(displayScale: traits.displayScale, isDark: traits.userInterfaceStyle == .dark,
                                                     hasIncreasedContrast: traits.accessibilityContrast == .high)
        return picture(style: style, tileImage: tileImage, symbolPointSize: symbolPointSize, surroundings: surroundings) {
            Color(uiColor: UIColor((style?.color).tileColor).resolvedColor(with: traits))
        }
        .map { picture in UIImage(cgImage: picture, scale: traits.displayScale, orientation: .up) }
    }
    #endif
}
