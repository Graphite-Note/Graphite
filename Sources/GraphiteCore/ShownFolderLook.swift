import Foundation

/// What a folder tile shows, decided from Graphite's stored style and the folder's own
/// attributes, which Finder and the Files app draw. The attributes are the one source of what
/// a folder looks like: once Graphite's style is written there, every app shows the same.
public enum ShownFolderLook: Equatable, Sendable {
    /// A folder like any other.
    case plain
    /// A look the system cannot draw from the folder's attributes: a picture where Finder's
    /// custom icon cannot be written (iOS), a style not written yet, or a color tag whose
    /// stored number iCloud Drive rewrote, which the system's icon draws gray.
    case drawnByGraphite(FolderStyle)
    /// A look the folder's attributes hold, so the tile is the system's own icon of the folder.
    /// The style is the same look in Graphite's terms.
    case drawnByFinder(FolderStyle)

    /// The look in Graphite's terms; nil for a plain folder.
    public var style: FolderStyle? {
        switch self {
        case .plain: nil
        case .drawnByGraphite(let style), .drawnByFinder(let style): style
        }
    }

    /// The attributes' look when Graphite's style agrees with it or there is none; Graphite's
    /// style while the attributes are still plain (its write is pending); the attributes'
    /// look when they changed after Graphite's style, as Finder's is then the newer. Graphite
    /// draws a look the system's icon would draw in another color than Finder. A picture written before and gone since
    /// (`lastIcon`) was removed in Finder, so the attributes' look is the newer one then too.
    public static func resolve(stored: FolderStyle?, finder: FinderFolderLook, canWritePictures: Bool,
                               lastIcon: LastFolderIcon = .unknown) -> ShownFolderLook {
        let finderShows = FolderLookRepresentation(finder, besides: stored, canWritePictures: canWritePictures)
        let attributesLook: (FolderStyle) -> ShownFolderLook = { style in
            finder.systemIconMatchesFinder ? .drawnByFinder(style) : .drawnByGraphite(style)
        }
        guard let stored else { return finderShows.isPlain ? .plain : attributesLook(finder.style) }
        if canWritePictures, lastIcon.wasRemoved(from: finder, stored: stored) {
            let remainingStyle = stored.withoutPicture(asShownBy: finder)
            return remainingStyle.isPlain ? .plain : attributesLook(remainingStyle)
        }
        let storedShows = FolderLookRepresentation(stored, canWritePictures: canWritePictures)
        if storedShows == finderShows {
            // The system's icon is still the picture before this one.
            if canWritePictures, stored.picture != nil, lastIcon == .anotherPicture { return .drawnByGraphite(stored) }
            return stored.picture != nil && !canWritePictures ? .drawnByGraphite(stored) : attributesLook(stored)
        }
        return finderShows.isPlain || finderShows.lacksOnlyCustomIcon(of: storedShows) ? .drawnByGraphite(stored) : attributesLook(finder.style)
    }
}

/// What a folder's attributes show, compared between Graphite's style and the folder: a tag
/// color, a symbol or emoji, and Finder's custom icon.
public struct FolderLookRepresentation: Equatable, Sendable {
    public let color: FinderTagColor?
    /// A symbol or emoji; a picture is `hasCustomIcon`.
    public let mark: FolderMark?
    public let hasCustomIcon: Bool

    public var isPlain: Bool { color == nil && mark == nil && !hasCustomIcon }

    /// Whether the folder shows everything of a stored look but its picture, as on the Mac after the picture was chosen on
    /// iPad or iPhone, which write the folder's color and cannot write Finder's custom icon.
    public func lacksOnlyCustomIcon(of stored: FolderLookRepresentation) -> Bool {
        stored.hasCustomIcon && !hasCustomIcon && mark == nil && color == stored.color
    }

    public init(_ finder: FinderFolderLook) {
        color = finder.color
        mark = finder.mark
        hasCustomIcon = finder.showsCustomIconFile
    }

    /// What the attributes show, to compare with `stored`: where pictures cannot be written, Finder's custom icon is the
    /// stored picture as the Mac wrote it, not a look of its own.
    init(_ finder: FinderFolderLook, besides stored: FolderStyle?, canWritePictures: Bool) {
        color = finder.color
        mark = finder.mark
        hasCustomIcon = finder.showsCustomIconFile && (canWritePictures || stored?.picture == nil)
    }

    /// What Graphite writes for a style: its color as the nearest tag color, its symbol or
    /// emoji, and its picture as Finder's custom icon where that can be written.
    public init(_ style: FolderStyle, canWritePictures: Bool) {
        color = style.color.flatMap(FinderTagColor.init(nearestTo:))
        switch style.mark {
        case .symbol, .emoji: mark = style.mark
        case .picture, nil: mark = nil
        }
        hasCustomIcon = style.picture != nil && canWritePictures
    }
}

/// What the library does for a folder whose style and attributes differ, when it lists it.
public enum FolderLookReconciliation: Equatable, Sendable {
    case none
    /// The attributes are plain, or lack only the picture, or show the picture before it: Graphite's style is written to
    /// them, as when it was chosen.
    case writeAttributes(FolderStyle)
    /// The attributes changed after Graphite's style (in Finder, Files or another app): the
    /// style follows them, so both copies say the same.
    case adoptFinderLook(FolderStyle?)

    public static func action(stored: FolderStyle?, finder: FinderFolderLook, canWritePictures: Bool,
                              lastIcon: LastFolderIcon = .unknown) -> FolderLookReconciliation {
        guard let stored else { return .none }
        if canWritePictures, lastIcon.wasRemoved(from: finder, stored: stored) {
            let remainingStyle = stored.withoutPicture(asShownBy: finder)
            return .adoptFinderLook(remainingStyle.isPlain ? nil : remainingStyle)
        }
        let finderShows = FolderLookRepresentation(finder, besides: stored, canWritePictures: canWritePictures)
        let storedShows = FolderLookRepresentation(stored, canWritePictures: canWritePictures)
        if storedShows == finderShows {
            return canWritePictures && stored.picture != nil && lastIcon == .anotherPicture ? .writeAttributes(stored) : .none
        }
        if finderShows.isPlain || finderShows.lacksOnlyCustomIcon(of: storedShows) { return .writeAttributes(stored) }
        var adopted = finder.style
        // The picture stays unless a symbol or emoji took its place: another color says nothing about it, and its file goes with it.
        if finderShows.mark == nil, let picture = stored.picture { adopted.mark = .picture(picture) }
        return .adoptFinderLook(adopted.isPlain ? nil : adopted)
    }
}

extension FinderTagColor {
    /// The tag color closest to a folder color, for writing a color no tag has: by hue, or gray
    /// for a color with little saturation. Nil for a color this build does not know.
    public init?(nearestTo folderColor: FolderColor) {
        if let exact = FinderTagColor(folderColor: folderColor) {
            self = exact
            return
        }
        switch folderColor {
        case .pink: self = .red
        case .indigo: self = .purple
        case .teal: self = .blue
        case .custom(let red, let green, let blue): self = Self.nearest(red: red, green: green, blue: blue)
        case .unknown, .blue, .green, .yellow, .orange, .red, .purple, .gray: return nil
        }
    }

    private static func nearest(red: UInt8, green: UInt8, blue: UInt8) -> FinderTagColor {
        let components = [Double(red), Double(green), Double(blue)].map { component in component / 255 }
        let maximum = components.max() ?? 0, minimum = components.min() ?? 0
        let saturation = maximum == 0 ? 0 : (maximum - minimum) / maximum
        // Grays, and colors too dark to tell, read as gray.
        guard saturation >= 0.2, maximum >= 0.15 else { return .gray }
        let delta = maximum - minimum
        var hueSixths: Double
        if maximum == components[0] { hueSixths = (components[1] - components[2]) / delta }
        else if maximum == components[1] { hueSixths = 2 + (components[2] - components[0]) / delta }
        else { hueSixths = 4 + (components[0] - components[1]) / delta }
        if hueSixths < 0 { hueSixths += 6 }
        switch hueSixths * 60 {
        case ..<15, 330...: return .red
        case ..<45: return .orange
        case ..<70: return .yellow
        case ..<170: return .green
        case ..<260: return .blue
        default: return .purple
        }
    }
}
