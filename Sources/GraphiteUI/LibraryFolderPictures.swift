/**
 * File: LibraryFolderPictures.swift
 * ---------------------------------
 * Layer: UI
 * Description: The folders of the library's grid on the iPad and the iPhone as pictures, each look drawn once from the same
 *              SwiftUI drawing the Mac's tiles and the folder popover show.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(iOS)
import SwiftUI
import UIKit
import GraphiteCore

/// The pictures of folder looks already drawn, bounded by count. A folder of hundreds of folders has a few looks: a cell
/// that scrolls on screen takes the picture of its look instead of drawing the folder again.
@MainActor
final class LibraryFolderPictures {
    /// What a folder's picture depends on. The folder's own picture counts by identity: another picture is another object.
    private final class Key: NSObject {
        let style: FolderStyle?
        let ownPicture: ObjectIdentifier?
        let symbolPointSize: CGFloat
        let displayScale: CGFloat
        let interfaceStyle: UIUserInterfaceStyle
        let contrast: UIAccessibilityContrast

        init(style: FolderStyle?, ownPicture: CGImage?, symbolPointSize: CGFloat, traits: UITraitCollection) {
            self.style = style
            self.ownPicture = ownPicture.map(ObjectIdentifier.init)
            self.symbolPointSize = symbolPointSize
            displayScale = traits.displayScale
            interfaceStyle = traits.userInterfaceStyle
            contrast = traits.accessibilityContrast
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
                && other.displayScale == displayScale && other.interfaceStyle == interfaceStyle && other.contrast == contrast
        }
    }

    /// A drawn folder with the picture it was drawn from, kept so that no other picture takes its identity meanwhile.
    private final class Drawing {
        let image: UIImage
        let ownPicture: CGImage?

        init(image: UIImage, ownPicture: CGImage?) {
            self.image = image
            self.ownPicture = ownPicture
        }
    }

    /// More looks than a screen of folders shows; each is about 0.2 MB.
    static let maximumDrawingCount = 80

    private let drawings = NSCache<Key, Drawing>()

    init() { drawings.countLimit = Self.maximumDrawingCount }

    /// The folder in `style`, with its own picture once it was read, for the appearance and scale of `traits`.
    func image(style: FolderStyle?, tileImage: FolderTileImage?, symbolPointSize: CGFloat, traits: UITraitCollection) -> UIImage? {
        let ownPicture: CGImage? = switch tileImage {
        case .appleArt(let art): art
        case .picture(let picture): picture
        case nil: nil
        }
        let key = Key(style: style, ownPicture: ownPicture, symbolPointSize: symbolPointSize, traits: traits)
        if let drawing = drawings.object(forKey: key) { return drawing.image }
        let folder = FolderArtView(style: style, image: tileImage, symbolPointSize: symbolPointSize,
                                   tint: Color(uiColor: UIColor((style?.color).tileColor).resolvedColor(with: traits)))
            .environment(\.colorScheme, traits.userInterfaceStyle == .dark ? .dark : .light)
            .environment(\.displayScale, traits.displayScale)
        let renderer = ImageRenderer(content: folder)
        renderer.scale = traits.displayScale
        guard let image = renderer.uiImage else { return nil }
        drawings.setObject(Drawing(image: image, ownPicture: ownPicture), forKey: key)
        return image
    }
}
#endif
