/**
 * File: PictureActions.swift
 * --------------------------
 * Layer: UI
 * Description: What a picture shown in a note offers wherever it is drawn: zooming into it over the window,
 *              opening it in a tab of its own, and on the iPhone and the iPad saving it to Photos.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 29/12/2026
 */

import SwiftUI
import GraphiteCore

/// One command a picture shown in a note offers, declared once here (`FR-23`): its menu (a
/// long press, a secondary click), its buttons while the pointer rests on it and VoiceOver's
/// actions are all made from these.
enum PictureCommand: CaseIterable, Hashable {
    /// The picture fitted to the window over the note (`ImageZoomOverlay`).
    case zoomIn
    /// The picture's file in a tab of its own (`ImagePane`), the note's tab left as it is.
    case openInNewTab
    /// The picture's file on the other side of the split.
    case openOnOtherSide
    /// The picture's file added to the photo library of the iPhone or the iPad.
    case saveToPhotos
    /// A link to the picture on the pasteboard, as the file menus' Copy Link writes it.
    case copyLink
    /// The picture's file name on the pasteboard.
    case copyName
    /// The picture's name in a field, in the viewer.
    case rename
    /// The picture as the note's cover.
    case useAsCover

    /// The commands of the picture's name, whose titles need no wording of the window's.
    var title: String { title(otherSideTitle: "") }

    /// `otherSideTitle` is the window's own wording for the other side of its split.
    func title(otherSideTitle: String) -> String {
        switch self {
        case .zoomIn: "Zoom In"
        case .openInNewTab: VaultEntryAction.openInNewTab.title(otherSideTitle: otherSideTitle)
        case .openOnOtherSide: VaultEntryAction.openOnOtherSide.title(otherSideTitle: otherSideTitle)
        case .saveToPhotos: "Save Image to Photos"
        case .copyLink: "Copy Link"
        case .copyName: "Copy Name"
        case .rename: VaultEntryAction.rename.title(otherSideTitle: otherSideTitle)
        case .useAsCover: "Use as Banner"
        }
    }

    /// The command in the Copy menu of a held picture, which says the verb; nil for a command that copies nothing.
    var titleInCopyMenu: String? {
        switch self {
        case .copyLink: "Link"
        case .copyName: "Name"
        case .zoomIn, .openInNewTab, .openOnOtherSide, .saveToPhotos, .rename, .useAsCover: nil
        }
    }

    var systemImage: String {
        switch self {
        case .zoomIn: "plus.magnifyingglass"
        case .openInNewTab: VaultEntryAction.openInNewTab.systemImage
        case .openOnOtherSide: VaultEntryAction.openOnOtherSide.systemImage
        case .saveToPhotos: SaveNoteImagesCommand.systemImage
        case .copyLink: "link"
        case .copyName: "textformat"
        case .rename: VaultEntryAction.rename.systemImage
        case .useAsCover: "photo.on.rectangle"
        }
    }

    /// The two a picture shows as buttons while the pointer rests on it, as Obsidian shows
    /// its magnifier; the menu has them all.
    static let hoverButtons: [PictureCommand] = [.zoomIn, .openInNewTab]
}

/// A held picture's commands around its Copy menu, which also holds Copy Image: before it, in it and after it.
struct PictureMenuOrder {
    static let copyTitle = "Copy", copySymbol = "doc.on.doc", copyImageInCopyMenuTitle = "Image", copyImageTitle = "Copy Image"
    let beforeCopies: [PictureCommand]
    let copies: [PictureCommand]
    let afterCopies: [PictureCommand]

    init(_ commands: [PictureCommand]) {
        copies = commands.filter { command in command.titleInCopyMenu != nil }
        beforeCopies = Array(commands.prefix { command in command.titleInCopyMenu == nil })
        afterCopies = Array(commands.dropFirst(beforeCopies.count + copies.count))
    }
}

/// Opening a picture of the vault as a tab of its own, which a window with tabs provides.
struct PictureTabOpening {
    /// Opens the picture's file where `TabPlacement` says, as a link to it opens.
    let open: (VaultPath, TabPlacement) -> Void
    /// The window's wording for the other side of its split, such as "Open to the Right"; nil where there is no other
    /// side to open in (a phone).
    let otherSideTitle: String?

    /// Where a click on a picture with `modifiers` held opens it, as for a link: ⌘ a new tab,
    /// ⌥⌘ the other side, ⇧⌥⌘ a new window; nil without ⌘, which zooms.
    static func placement(forClickWith modifiers: EventModifiers) -> TabPlacement? {
        guard modifiers.contains(.command) else { return nil }
        return TabPlacement.forLink(command: true, option: modifiers.contains(.option), shift: modifiers.contains(.shift))
    }
}

/// What a note's pictures can do, in reading view, in Live Preview's rendered blocks and on a
/// canvas's cards. Closures cannot be compared, so two values are equal when the same
/// workspace provides them with the same abilities; views that read them then do not
/// update each time the note is drawn again.
struct ReadingImageActions: Equatable {
    let providerIdentity: ObjectIdentifier
    /// Zooms into a picture over the window (`ImageZoomOverlay`).
    let viewImage: (VaultPath) -> Void
    /// Opens a Graphite drawing in the drawing editor; nil where drawings cannot be edited.
    let editDrawing: ((VaultPath) -> Void)?
    /// Opens the drawing editor over an image; nil where drawings are off.
    var drawOnImage: ((VaultPath) -> Void)? = nil
    /// Opens a picture in a tab of its own; nil where there are no tabs to open it in.
    var tabOpening: PictureTabOpening? = nil
    /// Shows a video full screen among the note's pictures and videos (the phone's and the iPad's picture viewer), playing
    /// in its embed's player; nil where a video full screen shows alone.
    var viewVideo: ((VaultPath, EmbeddedMediaPlayback) -> Void)? = nil
    /// Adds a picture to the photo library; nil where Graphite does not save to it (the Mac).
    var saveToPhotos: ((VaultPath) -> Void)? = nil
    /// Takes a picture out of the note, or deletes its file; nil where the note is read, not written.
    var removal: PictureRemovalActions? = nil
    /// Copies a picture's name or a link to it, renames it and makes it the cover; nil where none of it is offered.
    var naming: PictureNameActions? = nil

    static func == (leftActions: ReadingImageActions, rightActions: ReadingImageActions) -> Bool {
        leftActions.providerIdentity == rightActions.providerIdentity && (leftActions.editDrawing == nil) == (rightActions.editDrawing == nil)
            && (leftActions.drawOnImage == nil) == (rightActions.drawOnImage == nil)
            && leftActions.tabOpening?.otherSideTitle == rightActions.tabOpening?.otherSideTitle
            && (leftActions.viewVideo == nil) == (rightActions.viewVideo == nil)
            && (leftActions.saveToPhotos == nil) == (rightActions.saveToPhotos == nil)
            && (leftActions.removal == nil) == (rightActions.removal == nil)
            && (leftActions.naming == nil) == (rightActions.naming == nil)
            && (leftActions.naming?.useAsCover == nil) == (rightActions.naming?.useAsCover == nil)
    }

    /// The commands the picture at `path` offers, in menu order: zooming always, tabs where the window has them, saving
    /// to Photos where the device does and Photos takes the picture's format, then those of its name.
    func offeredCommands(for path: VaultPath) -> [PictureCommand] {
        PictureCommand.allCases.filter { command in
            switch command {
            case .zoomIn: true
            case .openInNewTab: tabOpening != nil
            case .openOnOtherSide: tabOpening?.otherSideTitle != nil
            case .saveToPhotos: saveToPhotos != nil && PhotoLibraryPictures.isTaken(path)
            case .copyLink, .copyName, .rename: naming != nil
            case .useAsCover: naming?.useAsCover != nil
            }
        }
    }

    func title(of command: PictureCommand) -> String {
        command.title(otherSideTitle: tabOpening?.otherSideTitle ?? "")
    }

    func perform(_ command: PictureCommand, on path: VaultPath) {
        switch command {
        case .zoomIn: viewImage(path)
        case .openInNewTab: tabOpening?.open(path, .newTab)
        case .openOnOtherSide: tabOpening?.open(path, .otherGroup)
        case .saveToPhotos: saveToPhotos?(path)
        case .copyLink: naming?.copyLink(path)
        case .copyName: naming?.copyName(path)
        case .rename: naming?.rename(path)
        case .useAsCover: naming?.useAsCover?(path)
        }
    }

    /// Opens a picture clicked or tapped with `modifiers` held where they say; false without
    /// ⌘ or tabs, which leaves the click to zoom.
    func open(_ path: VaultPath, clickedWith modifiers: EventModifiers) -> Bool {
        guard let tabOpening, let placement = PictureTabOpening.placement(forClickWith: modifiers) else { return false }
        tabOpening.open(path, placement)
        return true
    }

    /// The picture's commands as items of a rendered block's menu in Live Preview, as the
    /// picture's own menu in the reading view lists them (`EmbeddedImageView`): editing a drawing
    /// or drawing on an image, zooming, the tabs and saving to Photos, then copying (the image where the picture says what it shows), renaming and the cover.
    func blockMenuItems(for picture: ZoomablePictureFrame) -> [RenderedBlockMenuItem] {
        let path = picture.path
        var items: [RenderedBlockMenuItem] = []
        if picture.isEditableDrawing, let editDrawing {
            items.append(RenderedBlockMenuItem(title: "Edit Drawing", symbolName: "pencil.tip.crop.circle", action: { editDrawing(path) }))
        } else if !picture.isEditableDrawing, let drawOnImage, DrawableImages.canDrawOn(path) {
            items.append(RenderedBlockMenuItem(title: "Draw on Image", symbolName: "pencil.tip.crop.circle.badge.plus", action: { drawOnImage(path) }))
        }
        func item(for command: PictureCommand) -> RenderedBlockMenuItem {
            RenderedBlockMenuItem(title: command.titleInCopyMenu ?? title(of: command), symbolName: command.systemImage,
                                  action: { perform(command, on: path) })
        }
        let order = PictureMenuOrder(offeredCommands(for: path))
        items += order.beforeCopies.map(item(for:))
        let copyImage = picture.shownImage.map { shownImage in
            RenderedBlockMenuItem(title: order.copies.isEmpty ? PictureMenuOrder.copyImageTitle : PictureMenuOrder.copyImageInCopyMenuTitle,
                                  symbolName: PictureMenuOrder.copySymbol, action: { Pasteboard.copy(shownImage) })
        }
        if order.copies.isEmpty {
            if let copyImage { items.append(copyImage) }
        } else {
            items.append(RenderedBlockMenuItem(title: PictureMenuOrder.copyTitle, symbolName: PictureMenuOrder.copySymbol,
                                               children: (copyImage.map { [$0] } ?? []) + order.copies.map(item(for:))))
        }
        return items + order.afterCopies.map(item(for:))
    }
}

extension EnvironmentValues {
    @Entry var readingImageActions: ReadingImageActions? = nil
}

/// VoiceOver's actions for a picture: each of its commands by name, so a picture inside a
/// sentence or a table cell, which the text draws, can be zoomed and opened like any other.
struct PictureAccessibilityActions: ViewModifier {
    let path: VaultPath?
    let actions: ReadingImageActions?

    func body(content: Content) -> some View {
        content.accessibilityActions {
            if let path, let actions {
                ForEach(actions.offeredCommands(for: path), id: \.self) { command in
                    Button(actions.title(of: command)) { actions.perform(command, on: path) }
                }
            }
        }
    }
}

/// A picture of the vault drawn inside text, in a sentence or a table cell. The text takes
/// its taps and clicks (its run links to its zoom), so the picture adds only VoiceOver's
/// actions and the frame a rendered block's own tap target and menu need.
struct InlinePictureView: View {
    let image: CGImage
    let description: String
    /// The picture's path in the vault; nil outside it.
    let path: VaultPath?
    /// Whether it is a Graphite drawing with see-through parts.
    let isDrawing: Bool
    @Environment(\.readingImageActions) private var imageActions
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Image(image, scale: 1, label: Text(description)).resizable().scaledToFit()
            .background { if PicturePage.isWhiteInWindow(isDrawing: isDrawing, isWindowDark: colorScheme == .dark) { Color.white } }
            .pictureAnchor(path: path, shownImage: image)
            // Where it is drawn, for a table's cell editor in Live Preview, whose tap target
            // covers the table and leaves a tap on a picture to its zoom, and for the block's menu.
            .background {
                if let path {
                    GeometryReader { geometry in
                        let frameInBlock = geometry.frame(in: .named(LivePreviewTableEditor.blockCoordinateSpaceName))
                        Color.clear.preference(key: ZoomablePictureFrame.Key.self, value: [ZoomablePictureFrame(path: path, frame: frameInBlock)])
                    }
                }
            }
            .modifier(PictureAccessibilityActions(path: path, actions: imageActions))
    }
}
