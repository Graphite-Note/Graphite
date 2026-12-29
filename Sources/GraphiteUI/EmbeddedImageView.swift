/**
 * File: EmbeddedImageView.swift
 * -----------------------------
 * Layer: UI
 * Description: A picture or drawing on a line of its own in a note, in reading view and Live Preview: a tap
 *              zooms into it or edits the drawing, and its menu and hover buttons open it in a tab.
 *
 * Authors: Bahey Shalash
 * Version: 0.10
 * Date: 29/12/2026
 */

import SwiftUI
import GraphiteCore

/// An image embedded in a note. A Graphite drawing opens for editing when tapped, as in
/// Goodnotes, and carries an Edit button so that is visible; any other image zooms in over
/// the window when tapped, and opens in a new tab when ⌘-clicked on the Mac or ⌘-tapped with an iPad's keyboard, as a link does. While the
/// pointer or Apple Pencil rests on it, it shows a magnifier and an "Open in New Tab"
/// button; its menu has those and the rest.
struct EmbeddedImageView: View {
    /// What the embed was given to show.
    private enum ImageSource {
        /// Pixels already decoded away from the main thread, drawn as they are.
        case decoded(CGImage)
        /// Encoded image data, which the view decodes away from the main thread once.
        case encoded(Data)
    }

    private let imageSource: ImageSource
    let aspectRatio: CGFloat
    let displayWidth: CGFloat?
    /// Opens the drawing editor; nil for an image that is not an editable drawing.
    let edit: (() -> Void)?
    /// Whether the image is a Graphite drawing, also where it cannot be edited, as on the Mac.
    private let isDrawing: Bool
    /// Zooms into the image over the window.
    let view: (() -> Void)?
    /// Opens the drawing editor over the image; nil for drawings and where drawings are off.
    let drawOnImage: (() -> Void)?
    /// The picture's file in the vault, which opens in a tab; nil with no tabs to open it in.
    private let tabbedPicture: (path: VaultPath, opening: PictureTabOpening)?
    /// The picture's file in the vault, which a Live Preview block's menu lists the commands of.
    private let picturePath: VaultPath?
    /// Writes a width dragged at the image's corner into the note; nil where the image
    /// cannot be resized, as in reading view.
    private let resizeWidth: ((Int) -> Void)?
    /// The widest the image can be dragged, the width of the column it is in.
    private let columnWidth: CGFloat?
    /// The width the image is drawn at while its corner is dragged.
    @State private var draggedWidth: CGFloat?
    /// Set in a Live Preview block, whose own menu takes the long press and the secondary click.
    @Environment(\.renderedBlockMenuContext) private var blockMenuContext
    /// What the note's pictures can do, read for saving this one to Photos.
    @Environment(\.readingImageActions) private var imageActions
    @State private var decodedImages = DecodedImageCache()
    /// Whether the pointer or Apple Pencil rests over the image, which shows its buttons.
    @State private var isHovered = false
    #if canImport(UIKit)
    /// The keys held as the last touch on the picture began, which a tap reads for ⌘.
    @State private var heldKeys = HeldKeysAtTouch()
    #endif
    @Environment(\.colorScheme) private var colorScheme

    /// A drawing is saved as it looks on white paper, and a drawing without paper of its
    /// own is transparent: on a dark note its black ink would vanish, so it is shown on
    /// white, as it looks in every other app.
    private var showsDrawingOnWhite: Bool { PicturePage.isWhiteInWindow(isDrawing: isDrawing, isWindowDark: colorScheme == .dark) }

    /// Shows pixels already decoded at the size they are shown, off the main thread, so no
    /// evaluation of the body decodes anything and every one draws the same image.
    /// - Parameter isDrawing: Whether it is a Graphite drawing, for one that cannot be edited here; one with `edit` is.
    /// - Parameter path: The picture's file, which `tabOpening` opens in a tab.
    /// - Parameter resizeWidth: Shows a handle at the corner that resizes the image and
    ///   writes its width, in points, into the note; `columnWidth` is the widest it goes.
    init(image: CGImage, aspectRatio: CGFloat, displayWidth: CGFloat?, isDrawing: Bool = false, edit: (() -> Void)?, view: (() -> Void)?,
         drawOnImage: (() -> Void)? = nil, path: VaultPath? = nil, tabOpening: PictureTabOpening? = nil, resizeWidth: ((Int) -> Void)? = nil,
         columnWidth: CGFloat? = nil) {
        self.init(imageSource: .decoded(image), aspectRatio: aspectRatio, displayWidth: displayWidth, isDrawing: isDrawing, edit: edit, view: view,
                  drawOnImage: drawOnImage,
                  tabbedPicture: path.flatMap { path in tabOpening.map { opening in (path, opening) } }, picturePath: path,
                  resizeWidth: resizeWidth, columnWidth: columnWidth)
    }

    /// Shows encoded image data, decoded away from the main thread when the view appears.
    init(imageData: Data, aspectRatio: CGFloat, displayWidth: CGFloat?, edit: (() -> Void)?, view: (() -> Void)?, drawOnImage: (() -> Void)? = nil) {
        self.init(imageSource: .encoded(imageData), aspectRatio: aspectRatio, displayWidth: displayWidth, edit: edit, view: view, drawOnImage: drawOnImage,
                  tabbedPicture: nil, picturePath: nil)
    }

    private init(imageSource: ImageSource, aspectRatio: CGFloat, displayWidth: CGFloat?, isDrawing: Bool = false, edit: (() -> Void)?, view: (() -> Void)?,
                 drawOnImage: (() -> Void)?, tabbedPicture: (path: VaultPath, opening: PictureTabOpening)?, picturePath: VaultPath?,
                 resizeWidth: ((Int) -> Void)? = nil, columnWidth: CGFloat? = nil) {
        self.imageSource = imageSource
        self.aspectRatio = aspectRatio
        self.displayWidth = displayWidth
        self.edit = edit
        self.isDrawing = isDrawing || edit != nil
        self.view = view
        self.drawOnImage = edit == nil ? drawOnImage : nil
        self.tabbedPicture = tabbedPicture
        self.picturePath = picturePath
        self.resizeWidth = resizeWidth
        self.columnWidth = columnWidth
    }

    var body: some View {
        image
            .overlay(alignment: .topTrailing) {
                if let edit {
                    Button(action: edit) {
                        Label("Edit", systemImage: "pencil.tip.crop.circle")
                            .font(.callout.weight(.semibold))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(.regularMaterial, in: Capsule())
                    }
                    .buttonStyle(.pressedFeedback)
                    .padding(10)
                    // At the largest text sizes the button covered half the drawing in a phone's width.
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .accessibilityLabel("Edit Drawing")
                } else if let view, isHovered {
                    PictureHoverButtons(zoom: view, openInNewTab: tabbedPicture.map { picture in { picture.opening.open(picture.path, .newTab) } })
                }
            }
            .contentShape(Rectangle())
            .onHover { isPointerOver in isHovered = isPointerOver }
            .onTapGesture(perform: tapped)
            #if os(macOS)
            // ⌘-click opens the picture in a tab, as for a link; the gesture waits for ⌘.
            .highPriorityGesture(TapGesture().modifiers(.command).onEnded { commandClicked() }, including: tabbedPicture == nil ? .none : .all)
            #else
            // SwiftUI's taps on the iPad carry no modifier keys: the keys held as the touch began
            // are noted, so a ⌘-tap with a keyboard opens the picture in a new tab, as for a link.
            .gesture(HeldKeysGesture(heldKeys: heldKeys))
            #endif
            .modifier(PictureMenu(blockPicture: blockPicture) { menuItems })
    }

    /// The picture's own element is a button that zooms or edits it, with the picture's commands. It is given to the
    /// picture alone: given around the resize handle too, it would make the handle a second picture.
    private func pictureAccessibility(_ content: some View) -> some View {
        let open = edit ?? view
        return content
            .accessibilityAddTraits(open == nil ? [] : .isButton)
            .accessibilityHint(open == nil ? "" : edit != nil ? "Opens the drawing to edit" : "Opens the image to zoom")
            // A tap gesture is no accessibility action: on the Mac a press did nothing.
            .accessibilityAction { open?() }
            .accessibilityActions {
                if let drawOnImage { Button("Draw on Image", action: drawOnImage) }
                // Zooming is the image's own action; the tabs are named.
                ForEach(offeredCommands.filter { command in command != .zoomIn }, id: \.self) { command in
                    Button(command.title(otherSideTitle: otherSideTitle)) { perform(command) }
                }
            }
    }

    /// In a Live Preview block, the picture as the block's menu lists it: the block's view
    /// carries its own menu, which took the long press and the secondary click from the picture's,
    /// so a picture offered only "Edit Source" there (HUNT-330). Nil outside a block.
    private var blockPicture: ZoomablePictureFrame? {
        guard blockMenuContext != nil, let picturePath else { return nil }
        return ZoomablePictureFrame(path: picturePath, frame: .zero, isEditableDrawing: edit != nil, shownImage: shownDecodedImage)
    }

    @ViewBuilder private var menuItems: some View {
        if let edit { Button("Edit Drawing", systemImage: "pencil.tip.crop.circle", action: edit) }
        if let drawOnImage { Button("Draw on Image", systemImage: "pencil.tip.crop.circle.badge.plus", action: drawOnImage) }
        let order = PictureMenuOrder(offeredCommands)
        menuButtons(order.beforeCopies)
        if order.copies.isEmpty {
            Button(PictureMenuOrder.copyImageTitle, systemImage: PictureMenuOrder.copySymbol) { copyImage() }
        } else {
            Menu(PictureMenuOrder.copyTitle, systemImage: PictureMenuOrder.copySymbol) {
                Button(PictureMenuOrder.copyImageInCopyMenuTitle, systemImage: PictureMenuOrder.copySymbol) { copyImage() }
                menuButtons(order.copies)
            }
        }
        menuButtons(order.afterCopies)
    }

    private func menuButtons(_ commands: [PictureCommand]) -> some View {
        ForEach(commands, id: \.self) { command in
            Button(command.titleInCopyMenu ?? command.title(otherSideTitle: otherSideTitle), systemImage: command.systemImage) { perform(command) }
        }
    }

    /// The picture's commands for its menu: zooming where it zooms, tabs where it has them, saving to Photos where the device does,
    /// and those of its name where the window offers them.
    private var offeredCommands: [PictureCommand] {
        PictureCommand.allCases.filter { command in
            switch command {
            case .zoomIn: view != nil
            case .openInNewTab: tabbedPicture != nil
            case .openOnOtherSide: tabbedPicture?.opening.otherSideTitle != nil
            case .saveToPhotos, .copyLink, .copyName, .rename, .useAsCover:
                picturePath.map { path in imageActions?.offeredCommands(for: path).contains(command) ?? false } ?? false
            }
        }
    }

    private var otherSideTitle: String { tabbedPicture?.opening.otherSideTitle ?? "" }

    private func perform(_ command: PictureCommand) {
        switch command {
        case .zoomIn: view?()
        case .openInNewTab: open(at: .newTab)
        case .openOnOtherSide: open(at: .otherGroup)
        case .saveToPhotos, .copyLink, .copyName, .rename, .useAsCover: if let picturePath { imageActions?.perform(command, on: picturePath) }
        }
    }

    /// A tap zooms into the picture or edits the drawing; on the iPad, one with ⌘ held opens the
    /// picture where ⌘ opens a link (⌥⌘ the other side, ⇧⌥⌘ a new window), as ⌘-click does on the Mac.
    private func tapped() {
        #if canImport(UIKit)
        if tabbedPicture != nil, let placement = PictureTabOpening.placement(forClickWith: heldKeys.modifiers) {
            return open(at: placement)
        }
        #else
        if tabbedPicture != nil, NSEvent.modifierFlags.contains(.command) { return commandClicked() }
        #endif
        (edit ?? view)?()
    }

    #if os(macOS)
    /// Opens the picture where a link clicked with ⌘ and the other keys held opens. The gesture tells only that ⌘ was held.
    private func commandClicked() {
        let heldKeys = NSEvent.modifierFlags
        open(at: TabPlacement.forLink(command: true, option: heldKeys.contains(.option), shift: heldKeys.contains(.shift)))
    }
    #endif

    private func open(at placement: TabPlacement) {
        guard let tabbedPicture else { return }
        tabbedPicture.opening.open(tabbedPicture.path, placement)
    }

    /// Copies the image as shown, so it can be pasted into another note or app.
    private func copyImage() {
        switch imageSource {
        case .decoded(let decodedImage):
            Pasteboard.copy(decodedImage)
        case .encoded(let imageData):
            guard let image = decodedImages.image(for: imageData) else { return }
            Pasteboard.copy(image)
        }
    }

    /// The pixels shown, when they were given decoded.
    private var shownDecodedImage: CGImage? {
        if case .decoded(let decodedImage) = imageSource { decodedImage } else { nil }
    }

    @ViewBuilder private var image: some View {
        switch imageSource {
        case .decoded(let decodedImage):
            // By its name, as in the phone's grid: several photos side by side were all "Image" to VoiceOver.
            sized(Image(decodedImage, scale: 1, label: Text(picturePath?.stem ?? "Image")).resizable())
        case .encoded(let imageData):
            decodingImage(from: imageData)
        }
    }

    /// The last decoded image stays on screen while changed data decodes, so an edited
    /// drawing does not blink; data that does not decode shows nothing.
    @ViewBuilder private func decodingImage(from imageData: Data) -> some View {
        if let decodedImage = decodedImages.latestImage {
            #if canImport(UIKit)
            decoding(imageData, in: sized(Image(uiImage: decodedImage).resizable()))
            #else
            decoding(imageData, in: sized(Image(nsImage: decodedImage).resizable()))
            #endif
        } else if !decodedImages.hasDecoded(imageData) {
            // Takes the image's place while it decodes, at its size, so the note does not
            // move when the image appears.
            decoding(imageData, in: sized(Rectangle().fill(.quaternary.opacity(0.4))))
        } else {
            // Takes no space, but stays to decode the next data the embed is given.
            decoding(imageData, in: Color.clear.frame(width: 0, height: 0))
        }
    }

    private func decoding(_ imageData: Data, in content: some View) -> some View {
        content.task(id: imageData) { await decodedImages.prepareImage(for: imageData) }
    }

    private func sized(_ content: some View) -> some View {
        pictureAccessibility(content
            .aspectRatio(aspectRatio, contentMode: .fit)
            .background { if showsDrawingOnWhite { Color.white } }
            .clipShape(RoundedRectangle(cornerRadius: showsDrawingOnWhite ? 6 : 0))
            // Where the phone's picture viewer zooms out of and back into.
            .pictureAnchor(path: picturePath, shownImage: shownDecodedImage))
            .modifier(PictureEdgeTapBand())
            .modifier(EmbeddedImageResizeHandle(commitWidth: resizeWidth, isPointerOver: isHovered, columnWidth: columnWidth, draggedWidth: $draggedWidth))
            .frame(maxWidth: draggedWidth ?? displayWidth ?? .infinity, alignment: .leading)
            // The note now gives the dragged width, or the drag changed nothing.
            .onChange(of: displayWidth) { draggedWidth = nil }
            // A line of pictures side by side lays its row out again as one is dragged.
            .preference(key: DraggedPictureWidthKey.self, value: draggedWidth)
    }
}

/// The buttons at a picture's top-right corner while the pointer or Apple Pencil rests on
/// it: Obsidian's magnifier, then "Open in New Tab" where the window has tabs. They exist
/// only while the pointer is there.
struct PictureHoverButtons: View {
    let zoom: () -> Void
    let openInNewTab: (() -> Void)?

    var body: some View {
        HStack(spacing: 6) {
            button(.zoomIn, help: "Zoom in", action: zoom)
            if let openInNewTab { button(.openInNewTab, help: "Open in new tab", action: openInNewTab) }
        }
        .padding(8)
    }

    private func button(_ command: PictureCommand, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: command.systemImage)
                .font(.body.weight(.semibold))
                .frame(width: 32, height: 32)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.pressedFeedback)
        .help(help)
        .accessibilityLabel(command.title(otherSideTitle: ""))
    }
}

/// A picture's own menu, or, in a Live Preview block, the place its commands take in the
/// block's menu (`RenderedBlockPictureMenu`): reported where the picture is drawn, in the
/// block's coordinates. A block's picture stays in its block, so the choice never changes for
/// a view.
private struct PictureMenu<MenuItems: View>: ViewModifier {
    let blockPicture: ZoomablePictureFrame?
    @ViewBuilder let menuItems: () -> MenuItems

    func body(content: Content) -> some View {
        if let blockPicture {
            content.background {
                GeometryReader { geometry in
                    let frameInBlock = geometry.frame(in: .named(LivePreviewTableEditor.blockCoordinateSpaceName))
                    Color.clear.preference(key: ZoomablePictureFrame.Key.self, value: [ZoomablePictureFrame(
                        path: blockPicture.path, frame: frameInBlock, isEditableDrawing: blockPicture.isEditableDrawing, shownImage: blockPicture.shownImage)])
                }
            }
        } else {
            content.contextMenu { menuItems() }
        }
    }
}
