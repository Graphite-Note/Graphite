/**
 * File: MacLibraryTile.swift
 * --------------------------
 * Layer: UI
 * Description: One folder or file of the library's grid on the Mac, as the Finder shows it: its picture, its name and its
 *              date, in a view that is given to another file when its own is scrolled away.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import GraphiteCore

/// One tile. Its parts are plain views laid out by hand. A click highlights it, or chooses it while several are chosen; a
/// double-click opens it, as in the Finder; a drag carries it with the other chosen tiles.
final class MacLibraryTile: NSView {
    private static let cornerRadius: CGFloat = 12
    private static let artworkCornerRadius: CGFloat = 10
    /// How strongly the accent color fills a chosen tile.
    private static let markOpacity: CGFloat = 0.18
    /// How far the pointer moves with the button held before a drag begins.
    private static let dragDistance: CGFloat = 4

    let artwork = MacLibraryTileArtwork()
    let caption = MacLibraryTileCaption()
    /// The accent color behind a chosen tile.
    private let markView = MacLibraryColorView(cornerRadius: MacLibraryTile.cornerRadius)
    /// Behind the picture of a folder a drag is held over.
    private let dropTargetView = MacLibraryColorView(cornerRadius: MacLibraryTile.artworkCornerRadius)
    /// The circle of a tile that can be chosen, made once tiles are chosen.
    private var selectionMark: MacLibrarySelectionMark?
    /// The name as a field while the tile is renamed.
    private(set) var nameField: NSHostingView<MacLibraryTileNameField>?

    private(set) var entry: VaultEntry?
    private weak var grid: MacLibraryGridView?
    private(set) var selection = LibraryTileSelection.notSelecting
    /// Counts the files and readings the tile was given, so a change waited for by a former one is not taken.
    private var readingNumber = 0
    private let endOfReading = EndOfReading()
    /// Where the button went down, and whether that press has chosen the tile or begun a drag already.
    private var press: (location: CGPoint, isUsed: Bool)?

    /// Whether a drag is held over this folder.
    var isDropTargeted = false { didSet { if isDropTargeted != oldValue { showDropTarget() } } }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }

    init(grid: MacLibraryGridView) {
        self.grid = grid
        super.init(frame: .zero)
        wantsLayer = true
        markView.alphaValue = 0
        dropTargetView.alphaValue = 0
        dropTargetView.color = .secondarySystemFill
        for view in [markView, dropTargetView, artwork, caption] { addSubview(view) }
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Made in code only.") }

    // MARK: Which tile

    /// Gives the view a file, or the newer version of the one it shows.
    func show(_ newEntry: VaultEntry) {
        guard newEntry != entry, let grid else { return }
        entry = newEntry
        artwork.show(newEntry, in: grid)
        readWords()
        showSelection(isAnimated: false)
        showNameField()
    }

    /// Lets go of everything the file before showed, so none of it is seen, spoken or acted on with the next one.
    func empty() {
        entry = nil
        press = nil
        readingNumber += 1
        endOfReading.count += 1
        isDropTargeted = false
        removeNameField()
        artwork.show(nil, in: nil)
        caption.show(nil, metrics: nil, isRightToLeft: false, icons: nil)
        caption.isHidden = false
        selection = .notSelecting
        markView.alphaValue = 0
        selectionMark?.show(.notSelecting, accentColor: .controlAccentColor)
    }

    /// The library was drawn again: other words, another choice or a rename.
    func gridDidUpdate() {
        guard entry != nil else { return }
        readWords()
        artwork.update()
        showSelection(isAnimated: true)
        showNameField()
        needsLayout = true
    }

    /// Reads the words the tile shows, and again when any of them changes.
    private func readWords() {
        guard let entry, let grid, let inputs = grid.inputs, let metrics = grid.metrics else { return }
        readingNumber += 1
        endOfReading.count += 1
        let number = readingNumber
        let words = withObservationTracking {
            _ = endOfReading.count
            // A folder's look decides the picture too; it is read here with the tags.
            if entry.isDirectory { _ = (inputs.library.folderLooks.shownLook(of: entry.path), inputs.library.folderLooks.plainFolderIcon) }
            return MacLibraryTileWords(of: entry, in: grid, subtitle: LibraryTileWording.subtitle(of: entry, in: inputs.library, sortOrder: inputs.sortOrder))
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.readingNumber == number else { return }
                self.readWords()
                if entry.isDirectory { self.artwork.update() }
            }
        }
        caption.show(words, metrics: metrics, isRightToLeft: inputs.isRightToLeft, icons: inputs.noteIcons)
        // The bookmark is spoken once, as the value; the star beside the date is decoration.
        setAccessibilityValue(words.isBookmarked ? "Bookmarked" : "")
        grid.tileWordsWereRead(of: entry, words)
    }

    /// The tint behind a chosen tile, and its circle, fade in and out; a tile that comes on screen has them at once.
    private func showSelection(isAnimated: Bool) {
        guard let entry, let grid, let inputs = grid.inputs else { return }
        let newSelection = LibraryTileSelection(of: entry.path, in: inputs.selection)
        markView.color = grid.accentColor.withAlphaComponent(Self.markOpacity)
        if newSelection.isSelecting, selectionMark == nil {
            let mark = MacLibrarySelectionMark()
            selectionMark = mark
            addSubview(mark)
            needsLayout = true
        }
        let opacity: CGFloat = newSelection.isMarked ? 1 : 0
        if isAnimated, newSelection != selection, window != nil {
            Self.animate { self.markView.animator().alphaValue = opacity }
        } else {
            markView.alphaValue = opacity
        }
        selection = newSelection
        selectionMark?.show(newSelection, accentColor: grid.accentColor)
    }

    /// The mark fades in behind a folder held under a drag, and the folder swells a little, as in the Finder.
    private func showDropTarget() {
        let scale = isDropTargeted && !GraphiteMotion.isReduced ? LibraryFolderSpringLoading.targetedArtworkScale : 1
        Self.animate {
            self.dropTargetView.animator().alphaValue = self.isDropTargeted ? 1 : 0
            self.artwork.layer?.transform = self.artwork.scaledAboutItsMiddle(scale)
        }
    }

    private static func animate(_ changes: () -> Void) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = GraphiteMotion.isReduced ? 0 : GraphiteMotion.settleSeconds(for: .control)
            context.allowsImplicitAnimation = true
            changes()
        }
    }

    // MARK: Layout

    override func layout() {
        super.layout()
        guard let metrics = grid?.metrics else { return }
        let cardPadding = MacLibraryTileMetrics.cardPadding, artworkPadding = MacLibraryTileMetrics.artworkPadding
        let artworkArea = CGRect(x: cardPadding, y: cardPadding, width: bounds.width - 2 * cardPadding, height: metrics.artworkHeight + 2 * artworkPadding)
        markView.frame = bounds
        dropTargetView.frame = artworkArea
        artwork.frame = artworkArea.insetBy(dx: artworkPadding, dy: artworkPadding)
        caption.tileWidth = grid?.columns.width ?? bounds.width
        caption.frame = CGRect(x: 0, y: metrics.nameTop, width: bounds.width, height: max(bounds.height - metrics.nameTop, 0))
        selectionMark?.place(inLowerCornerOf: artworkArea, isRightToLeft: grid?.inputs?.isRightToLeft == true)
        layOutNameField()
    }

    // MARK: The name as a field

    /// On the name's line, where the hidden date below keeps it.
    private func showNameField() {
        guard let renaming = grid?.inputs?.renaming, renaming.path == entry?.path else { return removeNameField() }
        // Drawn again, the library knows the names that came or went while this one is typed.
        let field = MacLibraryTileNameField(renaming: renaming.field, width: bounds.width) { [weak self] in self?.needsLayout = true }
        if let nameField { return nameField.rootView = field }
        let hosting = NSHostingView(rootView: field)
        nameField = hosting
        caption.isHidden = true
        addSubview(hosting)
        layOutNameField()
    }

    private func removeNameField() {
        guard let nameField else { return }
        self.nameField = nil
        nameField.removeFromSuperview()
        caption.isHidden = false
    }

    private func layOutNameField() {
        guard let nameField else { return }
        if nameField.rootView.width != bounds.width { nameField.rootView.width = bounds.width }
        // It grows upwards when it says why a name cannot be used.
        let height = nameField.fittingSize.height
        nameField.frame = CGRect(x: 0, y: bounds.height - height, width: bounds.width, height: height)
    }

    // MARK: Clicks

    /// Everything but the name's field is the tile's.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return nameField.map(hit.isDescendant) == true ? hit : self
    }

    override func mouseDown(with event: NSEvent) {
        guard let entry, let inputs = grid?.inputs else { return }
        press = (event.locationInWindow, false)
        // As in the Finder, a tile is highlighted as the button goes down. One that is chosen already waits for the button to
        // come up, as the press may begin a drag of every chosen tile; so do ⌘ and ⇧.
        guard event.clickCount == 1, !selection.isMarked, !selection.isSelecting,
              event.modifierFlags.isDisjoint(with: [.command, .shift, .control]) else { return }
        press?.isUsed = true
        inputs.actions.choose(entry, .replace)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let press, let entry, nameField == nil,
              hypot(event.locationInWindow.x - press.location.x, event.locationInWindow.y - press.location.y) >= Self.dragDistance else { return }
        self.press = nil
        grid?.beginDragging(entry, with: event)
    }

    override func mouseUp(with event: NSEvent) {
        guard let press, let entry, let inputs = grid?.inputs else { return }
        self.press = nil
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        if event.modifierFlags.contains(.command) { return inputs.actions.choose(entry, .toggle) }
        if event.modifierFlags.contains(.shift) { return inputs.actions.choose(entry, .extendRange) }
        if event.clickCount == 2 { return inputs.actions.open(entry) }
        if !press.isUsed { inputs.actions.choose(entry, .replace) }
    }

    override func menu(for event: NSEvent) -> NSMenu? { entry.flatMap { entry in grid?.menu(of: entry) } }

    // MARK: Accessibility, read when an assistive technology asks

    override func accessibilityLabel() -> String? {
        guard let entry, let inputs = grid?.inputs else { return nil }
        return LibraryTileWording.spokenLabel(of: entry, displayName: inputs.entries.displayName(entry.path), in: inputs.library, sortOrder: inputs.sortOrder)
    }

    override func isAccessibilitySelected() -> Bool { selection.isMarked }

    override func accessibilityHelp() -> String? { selection.isSelecting ? (selection == .chosen ? "Deselects it." : "Selects it.") : "" }

    override func accessibilityChildren() -> [Any]? { nameField.map { field in [field] } ?? [] }

    /// VoiceOver has no double-click, so its press opens the file; it chooses the tile while several are chosen.
    override func accessibilityPerformPress() -> Bool {
        guard let entry, let actions = grid?.inputs?.actions else { return false }
        if selection.isSelecting { actions.choose(entry, .replace) } else { actions.open(entry) }
        return true
    }

    override func accessibilityPerformShowMenu() -> Bool {
        guard let entry, let menu = grid?.menu(of: entry) else { return false }
        // On a later turn: a menu holds the main thread until it closes, and the assistive technology waits for this answer.
        Task { menu.popUp(positioning: nil, at: CGPoint(x: bounds.midX, y: bounds.midY), in: self) }
        return true
    }

    /// The menu's actions, made when they are asked for; while several tiles are chosen, only the folder's own.
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        guard let entry, let grid else { return nil }
        let entryActions = selection.isSelecting ? [] : grid.inputs?.entries.accessibilityActions(entry) ?? []
        var actions = entryActions.map { entryAction in
            NSAccessibilityCustomAction(name: entryAction.title) {
                entryAction.perform()
                return true
            }
        }
        if entry.isDirectory {
            actions.append(NSAccessibilityCustomAction(name: "Customize Folder") { [weak grid] in
                grid?.customizeFolder(entry)
                return true
            })
        }
        return actions
    }
}

/// Read with a tile's words and counted on before the next ones are read. What observation waits for is let go only by a change:
/// each file a tile had shown was still waited for by the bookmarks and folder colors, about 1.6 KB for every tile scrolled by.
@MainActor @Observable
private final class EndOfReading {
    var count = 0
}

/// The name's field in a tile of a given width, so that why a name cannot be used takes the lines it needs there.
struct MacLibraryTileNameField: View {
    let renaming: LibraryTileRenaming
    var width: CGFloat
    /// Told once it has grown or shrunk: a hosting view tells the view around it nothing of that.
    let heightDidChange: () -> Void

    var body: some View {
        VStack(spacing: MacLibraryTileMetrics.spacing) {
            LibraryTileNameField(renaming: renaming)
            Text(verbatim: " ").font(.caption).hidden()
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 4)
        .frame(width: width)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.height } action: { _ in heightDidChange() }
    }
}

private extension NSView {
    /// A view's layer grows about its corner; moved, it grows about its middle.
    func scaledAboutItsMiddle(_ scale: CGFloat) -> CATransform3D {
        let anchor = layer?.anchorPoint ?? .zero
        let shift = CGPoint(x: (0.5 - anchor.x) * bounds.width * (1 - scale), y: (0.5 - anchor.y) * bounds.height * (1 - scale))
        return CATransform3DScale(CATransform3DMakeTranslation(shift.x, shift.y, 0), scale, scale, 1)
    }
}

/// A rounded area of one color, which follows the appearance.
final class MacLibraryColorView: NSView {
    var color = NSColor.clear { didSet { if color != oldValue { needsDisplay = true } } }

    override var wantsUpdateLayer: Bool { true }

    init(cornerRadius: CGFloat) {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Made in code only.") }

    override func updateLayer() { layer?.backgroundColor = color.cgColor }
}

/// The empty circle of a tile that can be chosen, and the checked one of a chosen tile, in the picture's lower corner.
final class MacLibrarySelectionMark: NSView {
    private static let padding: CGFloat = 4
    /// The empty circle's own ground, which reads on any picture.
    private static let groundOpacity: CGFloat = 0.7

    private let ground = MacLibraryColorView(cornerRadius: 0)
    private let imageView = NSImageView()
    private var shown: (selection: LibraryTileSelection, accentColor: NSColor)?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        ground.color = .windowBackgroundColor.withAlphaComponent(Self.groundOpacity)
        imageView.setAccessibilityElement(false)
        addSubview(ground)
        addSubview(imageView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Made in code only.") }

    func show(_ selection: LibraryTileSelection, accentColor: NSColor) {
        guard shown?.selection != selection || shown?.accentColor != accentColor else { return }
        let wasShown = shown?.selection.isSelecting == true
        shown = (selection, accentColor)
        isHidden = !selection.isSelecting
        guard selection.isSelecting, let image = Self.image(isChosen: selection == .chosen, accentColor: accentColor) else { return }
        ground.isHidden = selection == .chosen
        if wasShown, window != nil, !GraphiteMotion.isReduced { imageView.setSymbolImage(image, contentTransition: .replace) } else { imageView.image = image }
    }

    private static func image(isChosen: Bool, accentColor: NSColor) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(textStyle: .title3)
            .applying(isChosen ? NSImage.SymbolConfiguration(paletteColors: [.white, accentColor])
                : NSImage.SymbolConfiguration(hierarchicalColor: .secondaryLabelColor))
        return NSImage(systemSymbolName: isChosen ? "checkmark.circle.fill" : "circle", accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
    }

    /// Places the circle in the trailing lower corner of `area`.
    func place(inLowerCornerOf area: CGRect, isRightToLeft: Bool) {
        guard let size = imageView.image?.size else { return }
        let leftEdge = isRightToLeft ? area.minX + Self.padding : area.maxX - Self.padding - size.width
        frame = CGRect(x: leftEdge, y: area.maxY - Self.padding - size.height, width: size.width, height: size.height)
        imageView.frame = bounds
        ground.frame = bounds
        ground.layer?.cornerRadius = min(bounds.width, bounds.height) / 2
    }
}
#endif
