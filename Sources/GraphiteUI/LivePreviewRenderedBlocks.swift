/**
 * File: LivePreviewRenderedBlocks.swift
 * -------------------------------------
 * Layer: UI
 * Description: Live Preview's rendered blocks: their hosted views, heights and the environment they are given.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.50
 * Date: 31/12/2026
 */

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import SwiftUI
import GraphiteCore

#if canImport(UIKit)
/// The hosted SwiftUI view drawn over a rendered block's concealed source.
typealias RenderedBlockHost = UIHostingController<AnyView>
/// The text view the rendered blocks' views are placed in.
typealias RenderedBlockTextView = UIView
#else
typealias RenderedBlockHost = RenderedBlockHostingView
typealias RenderedBlockTextView = NSView

/// A rendered block's hosting view, which answers a secondary click with the block's
/// menu: SwiftUI's hosting view does not offer an AppKit view's `menu`.
final class RenderedBlockHostingView: NSHostingView<AnyView> {
    weak var blockMenu: RenderedBlockEditSourceMenu?
    private var pointerTrackingArea: NSTrackingArea?

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        // A view that owns the press answers it itself: a base's map with New Note Here (its own recognizer), the
        // properties with their SwiftUI context menu, which SwiftUI's hosting view gives as its own menu.
        if blockMenu?.context.ownsMenuPress?(isFlipped ? point : CGPoint(x: point.x, y: bounds.height - point.y)) == true {
            return super.menu(for: event)
        }
        if blockMenu?.context.hasContentMenu(at: isFlipped ? point : CGPoint(x: point.x, y: bounds.height - point.y)) == true,
           let contentMenu = super.menu(for: event) {
            return contentMenu
        }
        return blockMenu?.makeMenu(at: point, isFlipped: isFlipped, height: bounds.height) ?? super.menu(for: event)
    }

    /// What the block's content adds to the block's menu where `event` is, such as a table's row and column commands.
    func contentMenuItems(for event: NSEvent) -> [NSMenuItem] {
        blockMenu?.contentItems(at: convert(event.locationInWindow, from: nil), isFlipped: isFlipped, height: bounds.height) ?? []
    }

    /// The pointer over the block, for a view that follows it (a table's strips and grips): SwiftUI's own hover does not
    /// reach a view under the text selection's AppKit view, which covers a block's text (HUNT-389).
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerTrackingArea { removeTrackingArea(pointerTrackingArea) }
        let trackingArea = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                          owner: self, userInfo: nil)
        addTrackingArea(trackingArea)
        pointerTrackingArea = trackingArea
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        reportPointer(at: event.locationInWindow)
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        reportPointer(at: event.locationInWindow)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        blockMenu?.context.pointerMoved?(nil)
    }

    private func reportPointer(at locationInWindow: CGPoint) {
        guard let pointerMoved = blockMenu?.context.pointerMoved else { return }
        let point = convert(locationInWindow, from: nil)
        pointerMoved(isFlipped ? point : CGPoint(x: point.x, y: bounds.height - point.y))
    }
}
#endif

extension RenderedBlockHost {
    /// The view placed in the text view over the block.
    var placedView: RenderedBlockTextView {
        #if canImport(UIKit)
        view
        #else
        self
        #endif
    }

    /// A host whose frame comes from the text's layout, not from its content.
    /// A block's view takes no part in the window's safe areas, which it moves through on
    /// every frame of a scroll.
    /// - Parameter installsBlockMenu: False for a view whose parts have menus of their own that the block's menu would
    ///   take the long press from, as a phone's properties (Change Type, Remove Property) do.
    static func makeRenderedBlockHost(root: RenderedBlockRoot, installsBlockMenu: Bool = true) -> RenderedBlockHost {
        let menu = RenderedBlockEditSourceMenu(revealSource: root.revealSource)
        let rootView = AnyView(root.view.environment(\.renderedBlockMenuContext, menu.context))
        #if canImport(UIKit)
        let host = UIHostingController(rootView: rootView)
        host.view.backgroundColor = .clear
        host.sizingOptions = []
        host.safeAreaRegions = []
        #else
        let host = RenderedBlockHostingView(rootView: rootView)
        host.sizingOptions = []
        host.safeAreaRegions = []
        #endif
        if installsBlockMenu { menu.install(on: host.placedView) }
        objc_setAssociatedObject(host, &RenderedBlockEditSourceMenu.associationKey, menu, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return host
    }

    /// Shows another state of the block, as after an edit or a change of appearance.
    func update(root: RenderedBlockRoot) {
        guard let menu = objc_getAssociatedObject(self, &RenderedBlockEditSourceMenu.associationKey) as? RenderedBlockEditSourceMenu else {
            rootView = root.view
            return
        }
        // The same context as before, so what the view put in it stays.
        rootView = AnyView(root.view.environment(\.renderedBlockMenuContext, menu.context))
        menu.revealSource = root.revealSource
    }
}

/// When the note's properties show their YAML instead of their view.
enum PropertiesSourceVisibility: Equatable {
    /// While the cursor is in the YAML, as any rendered block's source shows.
    case whileTheCursorIsInIt
    /// Only after the view's "Edit Source" set `isShown`, until the cursor leaves the
    /// YAML, as Obsidian keeps the properties above the note.
    case afterEditSource(isShown: Bool)
}

/// Where a text view's column is: the one frame every rendered block's view takes, the
/// properties, tables, bases, embeds and image rows alike, so each lies between the text's
/// own left and right edges. With Readable Line Length on that is the readable column, and
/// a block wider than it scrolls inside it, as in Obsidian; with it off, the pane inside
/// its margins (HUNT-324).
struct RenderedBlockColumn: Equatable {
    /// The column's left edge in the text view, past the text container's padding.
    let minX: CGFloat
    /// The text container's top in the text view, which layout fragments are measured from.
    let textContainerTop: CGFloat
    let width: CGFloat
}

/// What a placement pass found in the viewport.
struct RenderedBlockPlacement {
    /// Blocks in the viewport, placed or waiting for TextKit to lay their lines out.
    var keysInUse = Set<LivePreviewBlockKey>()
    /// Blocks in the viewport whose fragment TextKit has not laid out since a restyle
    /// replaced it; their views stay where they are until it has.
    var keysAwaitingLayout = Set<LivePreviewBlockKey>()
    /// Blocks whose lines reserve another height than the one now known for them, as one
    /// measured at a new width or by another editor.
    var entriesToRestyle: [LivePreviewBlockEntry] = []
    var didMoveView = false
    /// Whether a concealed block in the viewport's characters got no view.
    var isMissingBlock = false
    /// Whether a block's line does not start where the line above it ends: its frame is from before the text was laid
    /// out again, as after a change of width, and so is its view's place. The pass after TextKit's layout corrects it.
    var isOnOutdatedLines = false

    /// Whether every view in the viewport is where it belongs, so no further pass is needed.
    var isSettled: Bool { !isMissingBlock && !didMoveView && !isOnOutdatedLines }

    /// Whether a line that starts at `top` was laid out with the line above it, which ends at `endOfLineAbove`; nil for
    /// the first line of the viewport. Lines laid out together touch, within a rounded point.
    static func isLaidOut(lineStartingAt top: CGFloat, belowLineEndingAt endOfLineAbove: CGFloat?) -> Bool {
        guard let endOfLineAbove else { return true }
        return abs(top - endOfLineAbove) <= 1
    }
}

/// Live Preview's rendered blocks, for the editor on every platform: the views drawn over
/// the concealed source of tables, math, callouts, embeds, bases, diagrams and the note's properties,
/// and the heights their lines reserve in the text. TextKit 2 lays out the viewport on the
/// iPad and the Mac alike, so the views are placed from the same layout fragments; only
/// the moment a pass runs is the platform's.
@MainActor
final class LivePreviewRenderedBlocks {
    /// Heights the views of every editor measured, so a note opened again reserves its
    /// blocks' heights at once instead of correcting estimates with visible jumps.
    private static var measuredHeights = MeasuredBlockHeightCache(capacity: 2_000)
    /// The heights the views reported in this editor, by block; and the properties view's
    /// last one, which holds across edits that give the frontmatter a new key.
    private var reportedHeights: [LivePreviewBlockKey: CGFloat] = [:]
    private var reportedPropertiesHeight: CGFloat?
    /// Estimates, kept with the width they were made for: counting a table's lines for
    /// each placement pass would cost every scroll. A note styled before its text view has
    /// a width estimates again once it has one, and a block estimates again once the blocks
    /// of its kind measured have changed their correction (`BlockEstimateLearning`).
    private var estimatedHeights: [LivePreviewBlockKey: BlockEstimate] = [:]

    private struct BlockEstimate {
        let columnWidth: CGFloat
        /// The text size it was made at, which the pictures' `|width` is zoomed by.
        let textSize: Double
        let height: CGFloat
        /// The estimate from the block's source alone, which its view's height is compared with.
        let sourceEstimate: CGFloat
        let learningKey: BlockEstimateLearning.Key?
        /// The correction the blocks of its kind measured gave, when there was one.
        let scale: CGFloat?
    }
    /// The heights the concealed blocks reserve in the text now, which their views are given.
    private var heightsKeptInText: [LivePreviewBlockKey: CGFloat] = [:]
    /// Blocks whose measured height changed while the text could not be styled.
    private var keysAwaitingRestyle: Set<LivePreviewBlockKey> = []

    /// The views on screen, by block, and those taken off screen, kept so a block that
    /// scrolls back into view, or that the cursor leaves, shows again without being built
    /// again.
    private var hosts: [LivePreviewBlockKey: RenderedBlockHost] = [:]
    /// The views of the blocks on screen, which a dragged embed's drop place moves apart (`EmbedDropGap`).
    var placedBlockViews: [RenderedBlockTextView] { hosts.values.map(\.placedView) }

    func placedView(ofBlockWithKey key: LivePreviewBlockKey) -> RenderedBlockTextView? { hosts[key]?.placedView }

    /// Whether something is being typed in the block's own view, as in a property's field or a table's cell.
    func hasKeyboard(inViewOf entry: LivePreviewBlockEntry) -> Bool {
        (entry.block.kind == .frontmatter ? propertiesHost : hosts[entry.key])?.hasKeyboard ?? false
    }
    /// How far each placed view holding a table reaches past the column on either side
    /// (`RenderedBlockTableRoom.beside`), so its measured width can be read as the column's.
    private var roomBesideByKey: [LivePreviewBlockKey: CGFloat] = [:]
    private var detachedHosts: DetachedWidgetPool<RenderedBlockHost>
    /// Readies a block's view as it is made: on the iPhone and the iPad an embed's view becomes the handle that moves
    /// it (`TouchEmbedMoving`). A view kept off screen keeps what it was given.
    var prepareNewView: ((RenderedBlockHost, LivePreviewBlockEntry) -> Void)?
    /// The note's properties keep one view while they are edited, so a field being typed
    /// in keeps its state when the frontmatter's key changes; and the key it was built for.
    private var propertiesHost: RenderedBlockHost?
    private var propertiesHostBlockKey: LivePreviewBlockKey?
    /// The environment and appearance the views were last given.
    private var signature: LivePreviewWidgetSignature?
    /// A table whose own view is editing it: its key, where it starts in the note (moved
    /// through every edit before it), and the editor editing it. Each edit gives the table a
    /// new key, and its view, its measured height and the cell being typed in pass to the
    /// table found at the same place, as the properties keep their view.
    private(set) var blockEditedInItsView: (key: LivePreviewBlockKey, location: Int, owner: ObjectIdentifier)?
    /// Views that passed to a new key and have not yet been given that block's root view.
    private var keysAwaitingRootView: Set<LivePreviewBlockKey> = []
    /// Blocks whose view was just built and has not yet settled on its height.
    private var keysOfNewViews: Set<LivePreviewBlockKey> = []
    /// Blocks below the screen whose view was just made ahead (`makeNextViewAhead`): it stays in
    /// the text view, out of sight, until it has laid out once, then joins the views kept off
    /// screen (`keepViewsMadeAhead`).
    private var viewsMadeAhead: [LivePreviewBlockKey: LivePreviewBlock] = [:]
    /// The memory of an embed's picture once decoded (`DetachedWidgetPool.estimatedMegabytes`), nil when it is not known.
    var decodedPictureMegabytes: (EmbedReference) -> Double? = { _ in nil }
    /// Width over height of an embed's picture, nil until its file's header was read (`LivePreviewPictureShapes`).
    var pictureAspectRatio: (EmbedReference) -> CGFloat? = { _ in nil }
    /// The blocks whose views were made ahead since the note last became still, and the memory
    /// those views are estimated to take. Each is made once, and no more is made than the kept
    /// views can hold, so a view made ahead never pushes out another made the same stillness only
    /// to be made again: on the iPhone, whose kept views hold 32 MB, the third PDF embed below the
    /// screen (12 MB each) pushed out the first, which was made again, a view every 20 ms for as
    /// long as the note stayed still (`Embeds/PDFs in every form.md` of the release vault, 2026-11-27).
    private var keysMadeAheadSinceStill: Set<LivePreviewBlockKey> = []
    private var megabytesMadeAheadSinceStill: Double = 0

    init(detachedViewsBudgetMegabytes: Int) {
        detachedHosts = DetachedWidgetPool(budgetMegabytes: detachedViewsBudgetMegabytes)
    }

    // MARK: Concealment

    /// The blocks whose source is concealed under their views, in note order: those the
    /// selection is not in, while `selection` is set (nil while the note is only read), and
    /// that no folded section hides; the properties as `propertiesSource` says.
    static func concealedEntries(_ entries: [LivePreviewBlockEntry], in source: NSString, selection: NSRange?,
                                 propertiesSource: PropertiesSourceVisibility, foldedRegions: [FoldableRegion] = []) -> [LivePreviewBlockEntry] {
        entries.filter { entry in
            // A block that runs past the text is stale; styling it would raise.
            guard NSMaxRange(entry.range) <= source.length else { return false }
            guard foldedRegions.isEmpty || NoteFolding.regions(hiding: entry.range.location, in: foldedRegions).isEmpty else { return false }
            if entry.block.kind == .frontmatter, case .afterEditSource(let isShown) = propertiesSource {
                return entry.range.location == 0 && !isShown
            }
            guard let selection else { return true }
            return !LivePreviewBlockActivity.isActive(blockRange: entry.range, selection: selection, in: source)
        }
    }

    /// The concealed blocks as the styler takes them, each with the height its lines
    /// reserve. Those in `restyledRange`, the lines being styled, record that height as
    /// the one kept in the text; nil when the styling leaves the blocks alone.
    func concealedBlocks(for concealedEntries: [LivePreviewBlockEntry], columnWidth: CGFloat, configuration: EditorConfiguration,
                         restyledRange: NSRange?) -> [ConcealedBlock] {
        concealedEntries.map { entry in
            let height = reservedHeight(of: entry, columnWidth: columnWidth, configuration: configuration)
            if let restyledRange, NSIntersectionRange(entry.range, restyledRange).length > 0 || NSLocationInRange(restyledRange.location, entry.range) {
                heightsKeptInText[entry.key] = height
            }
            return ConcealedBlock(range: entry.range, reservedHeight: height)
        }
    }

    // MARK: Heights

    /// The height a block's lines reserve: the one its view last reported in this editor,
    /// else one measured at this width by any editor, else, for the properties, the height
    /// their view last had (each edit gives them a new key, and their height rarely
    /// changes), else the one last measured at another width, else an estimate. The view
    /// corrects the last three when it reports.
    func reservedHeight(of entry: LivePreviewBlockEntry, columnWidth: CGFloat, configuration: EditorConfiguration) -> CGFloat {
        adoptBlockEditedInItsView(entry)
        if let reportedHeight = reportedHeights[entry.key] { return reportedHeight }
        if let key = Self.measuredHeightKey(for: entry.key, columnWidth: columnWidth, configuration: configuration),
           let measuredHeight = Self.measuredHeights.height(for: key) {
            return measuredHeight
        }
        if entry.block.kind == .frontmatter, let reportedPropertiesHeight { return reportedPropertiesHeight }
        // A note opening is styled before its view has a width, so with estimates that a restyle
        // corrected a moment later, as the note might already scroll: the text above the screen
        // then changed height and moved what was on it once scrolled back to the top.
        let settings = MeasuredBlockHeightCache.Settings(blockKey: entry.key, textSize: configuration.textSize, typography: configuration.typography,
                                                         themeFingerprint: configuration.theme?.tokens.fingerprint ?? "")
        if let latestHeight = Self.measuredHeights.latestHeight(for: settings) { return latestHeight }
        return estimate(of: entry, columnWidth: columnWidth, configuration: configuration).height
    }

    /// The block's estimate from its source, corrected by what the blocks of its kind measured.
    private func estimate(of entry: LivePreviewBlockEntry, columnWidth: CGFloat, configuration: EditorConfiguration) -> BlockEstimate {
        let kept = estimatedHeights[entry.key].flatMap { estimate in
            estimate.columnWidth == columnWidth && estimate.textSize == configuration.textSize ? estimate : nil
        }
        let learningKey = kept?.learningKey
            ?? BlockEstimateLearning.Key(blockKind: entry.block.kind, columnWidth: columnWidth, textSize: configuration.textSize,
                                         typography: configuration.typography, themeFingerprint: configuration.theme?.tokens.fingerprint ?? "")
        let scale = learningKey.flatMap { key in Self.measuredHeights.estimates.scale(for: key) }
        if let kept, BlockEstimateLearning.isUnchanged(kept.scale, now: scale) { return kept }
        let sourceEstimate = kept?.sourceEstimate
            ?? LivePreviewBlockHeightEstimate.height(of: entry.block, columnWidth: columnWidth,
                                                     zoomScale: NoteFontSize.zoomScale(forTextSize: configuration.textSize),
                                                     drawsPictureGrids: SettingsDevice.current == .phone, pictureAspectRatio: pictureAspectRatio)
        let estimate = BlockEstimate(columnWidth: columnWidth, textSize: configuration.textSize, height: (sourceEstimate * (scale ?? 1)).rounded(),
                                     sourceEstimate: sourceEstimate, learningKey: learningKey, scale: scale)
        estimatedHeights[entry.key] = estimate
        return estimate
    }

    /// Estimates a block again, whose pictures' shapes are known now. Returns whether its lines reserve another height than
    /// that: not once its view has said how high it is.
    func reservesAnotherHeight(nowThatShapesAreKnownOf entry: LivePreviewBlockEntry, columnWidth: CGFloat, configuration: EditorConfiguration) -> Bool {
        estimatedHeights[entry.key] = nil
        guard let keptHeight = heightsKeptInText[entry.key] else { return false }
        return abs(reservedHeight(of: entry, columnWidth: columnWidth, configuration: configuration) - keptHeight) > 1
    }

    private static func measuredHeightKey(for blockKey: LivePreviewBlockKey, columnWidth: CGFloat, configuration: EditorConfiguration) -> MeasuredBlockHeightCache.Key? {
        MeasuredBlockHeightCache.Key(blockKey: blockKey, columnWidth: columnWidth, textSize: configuration.textSize,
                                     typography: configuration.typography, themeFingerprint: configuration.theme?.tokens.fingerprint ?? "")
    }

    /// Records the height a block's view measured, and tells whether the block's lines must
    /// be restyled to reserve it: whether it differs from the height they reserve now.
    /// - Parameter columnWidth: The column's width, for a view not yet laid out; a view's
    ///   own width is the one it measured at, which can lag the column's.
    func recordMeasuredHeight(_ height: CGFloat, forBlockWithKey key: LivePreviewBlockKey, isFrontmatter: Bool, columnWidth: CGFloat,
                              configuration: EditorConfiguration) -> Bool {
        guard height > 1 else { return false }
        let measuredWidth = (isFrontmatter ? propertiesHost : hosts[key]).map { host in
            host.placedView.bounds.width - 2 * (roomBesideByKey[key] ?? 0)
        } ?? columnWidth
        if let measuredKey = Self.measuredHeightKey(for: key, columnWidth: measuredWidth, configuration: configuration) {
            Self.measuredHeights.record(height, for: measuredKey)
        }
        if let estimate = estimatedHeights[key], let learningKey = estimate.learningKey {
            Self.measuredHeights.estimates.record(height, estimate: estimate.sourceEstimate, forBlockWithKey: key, under: learningKey)
        }
        if isFrontmatter { reportedPropertiesHeight = height }
        // Within a point of what the text reserves, the reserved height is kept, so the
        // block is not restyled for a rounding.
        if let styledHeight = heightsKeptInText[key] ?? reportedHeights[key], abs(styledHeight - height) <= 1 {
            reportedHeights[key] = styledHeight
            return false
        }
        reportedHeights[key] = height
        return true
    }

    /// Remembers a block to restyle once the text can be styled: during an input method's
    /// composition, or while the blocks describe the text before an edit.
    func awaitRestyle(ofBlockWithKey key: LivePreviewBlockKey) {
        keysAwaitingRestyle.insert(key)
    }

    /// The blocks whose height changed while the text could not be styled, forgotten here.
    func takeKeysAwaitingRestyle() -> Set<LivePreviewBlockKey> {
        defer { keysAwaitingRestyle.removeAll() }
        return keysAwaitingRestyle
    }

    /// Whether a block with a view on screen that starts before `location` has not reported
    /// its height in this editor yet, as a base still loading its rows: the text above
    /// `location` will still change its height. The entries are in note order.
    func hasPlacedBlockAwaitingHeight(before location: Int, in entries: [LivePreviewBlockEntry]) -> Bool {
        entries.lazy.prefix { entry in entry.range.location < location }.contains { entry in
            hosts[entry.key] != nil && reportedHeights[entry.key] == nil
        }
    }

    /// Heights are kept by content, so every edited version of a measured block leaves one
    /// behind; they are forgotten once they clearly outnumber the blocks in the note.
    func forgetHeights(ofBlocksNotIn entries: [LivePreviewBlockEntry]) {
        guard reportedHeights.count + estimatedHeights.count > 4 * entries.count + 64 else { return }
        let keysInNote = Set(entries.map(\.key))
        reportedHeights = reportedHeights.filter { key, _ in keysInNote.contains(key) }
        estimatedHeights = estimatedHeights.filter { key, _ in keysInNote.contains(key) }
        heightsKeptInText = heightsKeptInText.filter { key, _ in keysInNote.contains(key) }
        keysAwaitingRestyle.formIntersection(keysInNote)
    }

    // MARK: Editing in a block's view

    /// Keeps a table's view, or a callout's whose body table is edited, across the edits its view
    /// makes, until its editor, `owner`, ends.
    func beginEditingInView(blockWithKey key: LivePreviewBlockKey, at location: Int, owner: ObjectIdentifier) {
        editingInViewGeneration += 1
        blockEditedInItsView = (key, location, owner)
    }

    /// Stops keeping the view a moment later: the edit written as editing ended gives the
    /// block a new key only once the note is styled again, and its view must pass to it.
    /// Only the editor that began keeps the view: one table's editor ending as a tap moves
    /// editing to another table must not let the other table's view go. Editing begun again
    /// meanwhile keeps it.
    func endEditingInView(owner: ObjectIdentifier) {
        guard blockEditedInItsView?.owner == owner else { return }
        let generation = editingInViewGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.editingInViewReleaseDelay) { [weak self] in
            guard let self, self.editingInViewGeneration == generation, self.blockEditedInItsView?.owner == owner else { return }
            self.blockEditedInItsView = nil
        }
    }

    /// Moves the edited table's start through a character edit: an edit before it shifts it,
    /// one at or after its start (the table's own cells) leaves it. An edit over one of its ends, as a replacement of a word
    /// all over the note or a table taken out is, is looked at in `source`, the text after it, with `entries`, the blocks
    /// before it. Once the table is gone, its editor finds no other table to write into, and its view leaves with the next blocks.
    func moveBlockEditedInItsView(through edit: CharacterEdit, in source: NSString, blocksBefore entries: [LivePreviewBlockEntry]) {
        guard let edited = blockEditedInItsView else { return }
        let replacedRange = edit.replacedRange
        if let table = entries.first(where: { entry in entry.range.location == edited.location && entry.block.kind.editsTablesInItsView }),
           edit.canMoveOtherTables(to: table.range, in: source) {
            let location = Self.location(ofTable: table, among: entries, in: source) ?? Self.locationOfTableTakenOut
            blockEditedInItsView = (edited.key, location, edited.owner)
        } else if NSMaxRange(replacedRange) <= edited.location, replacedRange.location < edited.location {
            blockEditedInItsView = (edited.key, edited.location + edit.changeInLength, edited.owner)
        } else if replacedRange.location < edited.location {
            blockEditedInItsView = (edited.key, replacedRange.location, edited.owner)
        }
    }

    /// Where `table`, one of `entries`, the blocks before an edit, is in `source`, the text after it. Nil once it is gone.
    private static func location(ofTable table: LivePreviewBlockEntry, among entries: [LivePreviewBlockEntry], in source: NSString) -> Int? {
        let tablesBefore = entries.filter { entry in entry.block.kind.editsTablesInItsView }
        let tablesNow = LivePreviewBlockScanner.blocks(in: source).filter { block in block.kind.editsTablesInItsView }
        return tablesBefore.firstIndex { entry in entry.range.location == table.range.location }
            .flatMap { index in MarkdownTable.index(ofTable: index, in: tablesBefore.map(\.block.sourceLines), after: tablesNow.map(\.sourceLines)) }
            .map { index in tablesNow[index].range.location }
    }

    /// The place kept for an edited table that is gone: no table is there, and no edit moves it.
    private static let locationOfTableTakenOut = -1

    private var editingInViewGeneration = 0
    private static let editingInViewReleaseDelay: TimeInterval = 0.5

    /// The table `owner` is editing, among `entries`: the table at its place first, since an
    /// edit gives it a new key and an identical table can then have the key it had; else by
    /// its key.
    func entryEditedInItsView(by owner: ObjectIdentifier, in entries: [LivePreviewBlockEntry]) -> LivePreviewBlockEntry? {
        guard let edited = blockEditedInItsView, edited.owner == owner, edited.location != Self.locationOfTableTakenOut else { return nil }
        return entries.first { entry in entry.range.location == edited.location && entry.block.kind.editsTablesInItsView }
            ?? entries.first { entry in entry.key == edited.key }
    }

    /// The source range of the block a view edits: while `editor` edits it, the table at the
    /// place kept for it (an identical table can have the key an edit replaced), found again
    /// in `source` when the blocks no longer list it, as when they are let go for Source mode
    /// and the editor writes its last draft; otherwise the block with `key`. Nil when neither
    /// is in the note.
    func rangeOfBlock(withKey key: LivePreviewBlockKey, editedBy editor: ObjectIdentifier, in entries: [LivePreviewBlockEntry], source: NSString) -> NSRange? {
        let range: NSRange?
        if let location = locationEditedInItsView(by: editor) {
            range = entryEditedInItsView(by: editor, in: entries)?.range
                ?? LivePreviewBlockScanner.blocks(in: source).first { block in block.kind.editsTablesInItsView && block.range.location == location }?.range
        } else {
            range = entries.first { entry in entry.key == key }?.range
        }
        guard let range, NSMaxRange(range) <= source.length else { return nil }
        return range
    }

    /// Where the table `owner` is editing starts, while it keeps its view.
    func locationEditedInItsView(by owner: ObjectIdentifier) -> Int? {
        guard let edited = blockEditedInItsView, edited.owner == owner else { return nil }
        return edited.location
    }

    /// Gives the table at the edited block's place the view and heights its last key had:
    /// the edit came from that view, which must not be built again (it would lose the cell
    /// being typed in) or jump to an estimated height.
    private func adoptBlockEditedInItsView(_ entry: LivePreviewBlockEntry) {
        guard let edited = blockEditedInItsView, edited.key != entry.key, edited.location == entry.range.location,
              entry.block.kind.editsTablesInItsView else { return }
        blockEditedInItsView = (entry.key, edited.location, edited.owner)
        if let height = reportedHeights.removeValue(forKey: edited.key) { reportedHeights[entry.key] = height }
        if let height = heightsKeptInText[edited.key] { heightsKeptInText[entry.key] = height }
        if let host = hosts.removeValue(forKey: edited.key) ?? detachedHosts.take(edited.key) {
            // The edit can make the table the same as one below it, which then no longer has this key: that one's view leaves
            // the note, or it stays over the text with nothing left to move or remove it. It gets a view under its new key.
            if let displacedHost = hosts.updateValue(host, forKey: entry.key) {
                viewsMadeAhead[entry.key] = nil
                displacedHost.removeFromTextView()
            }
            keysAwaitingRootView.insert(entry.key)
        }
    }

    // MARK: Placement

    /// Places the views of the concealed blocks TextKit has laid out for the viewport, over
    /// each block's first line. Only fragments laid out for the viewport are used: their
    /// frames say where the text on screen is drawn, and forcing layout elsewhere would
    /// move the estimated positions of the visible text. A hidden line is a hundredth of a
    /// point tall, so any of a block's lines starts where the block does, also for a block
    /// that begins above the viewport. Views of blocks not placed stay until
    /// `detachViews(except:entries:)`. Nil when TextKit has no viewport to place on yet.
    func placeViews(of concealedEntries: [LivePreviewBlockEntry], in textView: RenderedBlockTextView, textLayoutManager: NSTextLayoutManager,
                    column: RenderedBlockColumn, configuration: EditorConfiguration,
                    makeRootView: (LivePreviewBlockEntry) -> RenderedBlockRoot) -> RenderedBlockPlacement? {
        guard let viewportRange = textLayoutManager.textViewportLayoutController.viewportRange,
              let contentManager = textLayoutManager.textContentManager else { return nil }
        var placement = RenderedBlockPlacement()
        let documentStart = contentManager.documentRange.location
        var endOfLineAbove: CGFloat?
        textLayoutManager.enumerateTextLayoutFragments(from: viewportRange.location, options: []) { fragment in
            let isOnCurrentLines = RenderedBlockPlacement.isLaidOut(lineStartingAt: fragment.layoutFragmentFrame.minY, belowLineEndingAt: endOfLineAbove)
            endOfLineAbove = fragment.state == .layoutAvailable ? fragment.layoutFragmentFrame.maxY : nil
            // A fragment from the viewport's end on is not laid out with it; rendered
            // blocks there appear as it scrolls.
            guard fragment.rangeInElement.location.compare(viewportRange.endLocation) == .orderedAscending else { return false }
            let fragmentStart = contentManager.offset(from: documentStart, to: fragment.rangeInElement.location)
            guard let index = LivePreviewBlockLookup.index(ofElementContaining: fragmentStart, in: concealedEntries, range: { entry in entry.range }) else { return true }
            let entry = concealedEntries[index]
            guard !placement.keysInUse.contains(entry.key) else { return true }
            placement.keysInUse.insert(entry.key)
            // A view made ahead that the block scrolled to in the meantime is simply shown.
            viewsMadeAhead[entry.key] = nil
            // A paragraph a restyle changed has a new fragment, without a frame until
            // TextKit lays out the viewport again.
            guard fragment.state == .layoutAvailable else {
                placement.keysAwaitingLayout.insert(entry.key)
                return true
            }
            if !isOnCurrentLines { placement.isOnOutdatedLines = true }
            let reservedHeight = reservedHeight(of: entry, columnWidth: column.width, configuration: configuration)
            if let keptHeight = heightsKeptInText[entry.key], abs(keptHeight - reservedHeight) > 1 { placement.entriesToRestyle.append(entry) }
            // The view takes the height its lines reserve now, so it covers them exactly.
            let frame = viewFrame(of: entry, top: fragment.layoutFragmentFrame.minY + column.textContainerTop, column: column,
                                  height: heightsKeptInText[entry.key] ?? reservedHeight)
            let placedView = host(for: entry, makeRootView: makeRootView).placedView
            // A frame set is read back with its last digits changed: compared exactly, every
            // view counted as moved at every pass, which spent the passes that follow a real
            // move, and a view then stayed where an earlier pass left it.
            if !Self.isSameFrame(placedView.frame, frame) {
                placedView.frame = frame
                placement.didMoveView = true
            }
            if placedView.superview !== textView { textView.addRenderedBlockView(placedView) }
            return true
        }
        LivePreviewTableEditor.tablesMoved(in: textView)
        placement.isMissingBlock = !placement.keysAwaitingLayout.isEmpty
            || Self.hasBlock(of: concealedEntries, in: viewportRange, contentManager: contentManager, besides: placement.keysInUse)
        return placement
    }

    /// Whether the viewport holds a block that is not among those placed.
    private static func hasBlock(of entries: [LivePreviewBlockEntry], in viewportRange: NSTextRange, contentManager: NSTextContentManager,
                                 besides placedKeys: Set<LivePreviewBlockKey>) -> Bool {
        let documentStart = contentManager.documentRange.location
        let viewportStart = contentManager.offset(from: documentStart, to: viewportRange.location)
        let viewportEnd = contentManager.offset(from: documentStart, to: viewportRange.endLocation)
        let viewportCharacters = NSRange(location: viewportStart, length: max(0, viewportEnd - viewportStart))
        return entries.contains { entry in
            NSIntersectionRange(entry.range, viewportCharacters).length > 0 && !placedKeys.contains(entry.key)
        }
    }

    /// Whether a view's frame is the frame given, but for the hundredth of a point a view
    /// rounds a frame it is given to.
    static func isSameFrame(_ placedFrame: CGRect, _ frame: CGRect) -> Bool {
        let tolerance: CGFloat = 0.01
        return abs(placedFrame.minX - frame.minX) < tolerance && abs(placedFrame.minY - frame.minY) < tolerance
            && abs(placedFrame.width - frame.width) < tolerance && abs(placedFrame.height - frame.height) < tolerance
    }

    // MARK: Views

    /// Whether the block's view was just built and still lays its content out for the
    /// first time, reporting heights it then corrects, while the height it will settle on
    /// is already known, or nearly: measured by an earlier view of the block at this width,
    /// or estimated from what the blocks of its kind measured.
    func isNewViewOfMeasuredBlock(withKey key: LivePreviewBlockKey, columnWidth: CGFloat, configuration: EditorConfiguration) -> Bool {
        guard keysOfNewViews.contains(key) else { return false }
        guard knowsHeightBeforeItsView(ofBlockWithKey: key, columnWidth: columnWidth, configuration: configuration) else {
            // Never measured: each report is the best height there is, reserved at once.
            keysOfNewViews.remove(key)
            return false
        }
        return true
    }

    /// Whether the height the block reserves before its view reports comes from views: its own,
    /// measured at this width, or those of its kind, which corrected its estimate.
    func knowsHeightBeforeItsView(ofBlockWithKey key: LivePreviewBlockKey, columnWidth: CGFloat, configuration: EditorConfiguration) -> Bool {
        if let measuredKey = Self.measuredHeightKey(for: key, columnWidth: columnWidth, configuration: configuration),
           Self.measuredHeights.height(for: measuredKey) != nil {
            return true
        }
        guard let estimate = estimatedHeights[key], estimate.columnWidth == columnWidth else { return false }
        return estimate.scale != nil
    }

    func markViewSettled(forBlockWithKey key: LivePreviewBlockKey) {
        keysOfNewViews.remove(key)
    }

    var hasViews: Bool { !hosts.isEmpty || propertiesHost != nil || !detachedHosts.isEmpty }

    /// The view for a block on screen, else the one kept since it was last on screen, else
    /// a new one. The properties keep one view as they are edited.
    private func host(for entry: LivePreviewBlockEntry, makeRootView: (LivePreviewBlockEntry) -> RenderedBlockRoot) -> RenderedBlockHost {
        if entry.block.kind == .frontmatter {
            // On a phone a long press on a property opens the property's own menu, not only the block's Edit Source (the
            // iPhone review of 2026-12-01); the navigation bar's Source view shows the YAML there.
            let host = propertiesHost ?? RenderedBlockHost.makeRenderedBlockHost(root: makeRootView(entry), installsBlockMenu: !PencilToolbarStyle.isPhone)
            if propertiesHost == nil {
                propertiesHost = host
                keysOfNewViews.insert(entry.key)
            } else if propertiesHostBlockKey != entry.key {
                host.update(root: makeRootView(entry))
            }
            propertiesHostBlockKey = entry.key
            return host
        }
        adoptBlockEditedInItsView(entry)
        if let host = hosts[entry.key] {
            if keysAwaitingRootView.remove(entry.key) != nil { host.update(root: makeRootView(entry)) }
            return host
        }
        let host: RenderedBlockHost
        if let keptHost = detachedHosts.take(entry.key) {
            host = keptHost
        } else {
            host = RenderedBlockHost.makeRenderedBlockHost(root: makeRootView(entry))
            prepareNewView?(host, entry)
            keysOfNewViews.insert(entry.key)
        }
        hosts[entry.key] = host
        return host
    }

    /// Takes off screen the views of blocks not in `keysInUse`, keeping those that can
    /// scroll back into view or that the cursor can leave, within the pool's memory budget.
    /// The properties' view stays while the frontmatter is in use, though its key changes
    /// with each edit, so it is not taken away for a frame and put back.
    func detachViews(except keysInUse: Set<LivePreviewBlockKey>, entries: [LivePreviewBlockEntry]) {
        if !entries.contains(where: { entry in entry.block.kind == .frontmatter && keysInUse.contains(entry.key) }) {
            propertiesHost?.removeFromTextView()
        }
        letGoOfEditedViewWithoutItsBlock(in: entries)
        // Looked up by key: searching every block for each view leaving the screen was slow
        // for a note of many blocks.
        // The view editing its block stays while that edit gives the block a new key.
        // A view made ahead stays until it has laid out once (`keepViewsMadeAhead`).
        let leavingKeys = hosts.keys.filter { key in
            !keysInUse.contains(key) && key != blockEditedInItsView?.key && viewsMadeAhead[key] == nil
        }
        guard !leavingKeys.isEmpty else { return }
        var entriesByKey: [LivePreviewBlockKey: LivePreviewBlockEntry] = [:]
        for entry in entries where entriesByKey[entry.key] == nil { entriesByKey[entry.key] = entry }
        for key in leavingKeys {
            guard let host = hosts[key] else { continue }
            host.removeFromTextView()
            hosts[key] = nil
            if let entry = entriesByKey[key],
               let estimatedMegabytes = self.estimatedMegabytes(of: entry.block) {
                detachedHosts.keep(host, for: key, estimatedMegabytes: estimatedMegabytes)
            }
        }
    }

    /// Stops keeping the view of a table that is no longer in the note, as after its insertion was undone: the view stayed
    /// over the text with the keyboard, and what was typed in it had no table to go to and was lost. The note gets the
    /// keyboard, so the next key or undo reaches it.
    private func letGoOfEditedViewWithoutItsBlock(in entries: [LivePreviewBlockEntry]) {
        guard let edited = blockEditedInItsView, entryEditedInItsView(by: edited.owner, in: entries) == nil else { return }
        hosts[edited.key]?.handKeyboardToTextView()
        blockEditedInItsView = nil
    }

    /// The memory a block's view takes while it is kept off screen, nil for one that is never kept.
    private func estimatedMegabytes(of block: LivePreviewBlock) -> Double? {
        DetachedWidgetPool<RenderedBlockHost>.estimatedMegabytes(of: block, decodedMegabytes: decodedPictureMegabytes)
    }

    func removeAllViews() {
        propertiesHost?.removeFromTextView()
        // Removing a table's view ends its cell editor, which writes its draft into the note
        // first, finding the table at the place still kept for it.
        for host in hosts.values { host.removeFromTextView() }
        blockEditedInItsView = nil
        keysAwaitingRootView.removeAll()
        viewsMadeAhead.removeAll()
        startMakingViewsAhead()
        hosts.removeAll()
        detachedHosts.removeAll()
    }

    // MARK: Views made ahead

    /// A block's view over the column at `top`. A block holding a table reaches into the side
    /// margins by its room (`RenderedBlockTableRoom.beside`), its content as wide as the column;
    /// the room is kept so the view's measured width is read as the column's.
    private func viewFrame(of entry: LivePreviewBlockEntry, top: CGFloat, column: RenderedBlockColumn, height: CGFloat) -> CGRect {
        let roomBeside = RenderedBlockTableRoom.beside(entry.block)
        roomBesideByKey[entry.key] = roomBeside > 0 ? roomBeside : nil
        return CGRect(x: column.minX - roomBeside, y: top, width: column.width + 2 * roomBeside, height: height)
    }

    /// The note has become still: the views made ahead from now on are counted afresh.
    func startMakingViewsAhead() {
        keysMadeAheadSinceStill.removeAll()
        megabytesMadeAheadSinceStill = 0
    }

    /// Makes the view of the next block below the screen that has none (`RenderedBlockLookahead`
    /// says which and when), before it scrolls in, so the scroll that shows it does not build it
    /// within a frame. The view goes into the text view left of the column, where nothing shows,
    /// and lays out there; it reports its height as any new view does, so the block reserves it
    /// before it is seen. False when no block near enough needs one.
    func makeNextViewAhead(below viewport: NSRange, in concealedEntries: [LivePreviewBlockEntry], textView: RenderedBlockTextView,
                           column: RenderedBlockColumn, configuration: EditorConfiguration,
                           makeRootView: (LivePreviewBlockEntry) -> RenderedBlockRoot) -> Bool {
        let candidates = RenderedBlockLookahead.blocksWorthMakingAhead(below: viewport, in: concealedEntries)
        guard let (entry, estimatedMegabytes) = candidates.lazy.compactMap({ entry -> (LivePreviewBlockEntry, Double)? in
            self.keysMadeAheadSinceStill.contains(entry.key) ? nil : self.megabytesOfViewToMake(of: entry).map { megabytes in (entry, megabytes) }
        }).first, megabytesMadeAheadSinceStill + estimatedMegabytes <= Double(detachedHosts.budgetMegabytes) else { return false }
        keysMadeAheadSinceStill.insert(entry.key)
        megabytesMadeAheadSinceStill += estimatedMegabytes
        makeViewAhead(of: entry, in: textView, column: column, configuration: configuration, makeRootView: makeRootView)
        return true
    }

    /// Makes the view of a block the note scrolls to, unless it has one or is never kept off screen.
    func makeViewAheadOfScroll(of entry: LivePreviewBlockEntry, in textView: RenderedBlockTextView, column: RenderedBlockColumn,
                               configuration: EditorConfiguration, makeRootView: (LivePreviewBlockEntry) -> RenderedBlockRoot) {
        guard let megabytes = megabytesOfViewToMake(of: entry), megabytes <= Double(detachedHosts.budgetMegabytes) else { return }
        makeViewAhead(of: entry, in: textView, column: column, configuration: configuration, makeRootView: makeRootView)
    }

    /// Nil for a block that has a view, or whose view is never kept off screen.
    private func megabytesOfViewToMake(of entry: LivePreviewBlockEntry) -> Double? {
        let hasView = entry.block.kind == .frontmatter || hosts[entry.key] != nil || detachedHosts.host(for: entry.key) != nil
        return hasView ? nil : estimatedMegabytes(of: entry.block)
    }

    private func makeViewAhead(of entry: LivePreviewBlockEntry, in textView: RenderedBlockTextView, column: RenderedBlockColumn,
                               configuration: EditorConfiguration, makeRootView: (LivePreviewBlockEntry) -> RenderedBlockRoot) {
        let host = RenderedBlockHost.makeRenderedBlockHost(root: makeRootView(entry))
        prepareNewView?(host, entry)
        keysOfNewViews.insert(entry.key)
        hosts[entry.key] = host
        viewsMadeAhead[entry.key] = entry.block
        host.placedView.frame = viewFrame(of: entry, top: column.textContainerTop, column: column,
                                          height: reservedHeight(of: entry, columnWidth: column.width, configuration: configuration))
            .offsetBy(dx: -column.width - 1_000, dy: 0)
        textView.addRenderedBlockView(host.placedView)
        #if canImport(UIKit)
        host.placedView.layoutIfNeeded()
        #else
        host.placedView.layoutSubtreeIfNeeded()
        #endif
    }

    /// The views made ahead, which have laid out, leave the text view for the views kept off
    /// screen, from which a block's view is taken when it scrolls in.
    func keepViewsMadeAhead() {
        for (key, block) in viewsMadeAhead {
            guard let host = hosts.removeValue(forKey: key) else { continue }
            host.removeFromTextView()
            // Estimated again: its pictures may have been decoded since the view was made.
            guard let estimatedMegabytes = self.estimatedMegabytes(of: block) else { continue }
            detachedHosts.keep(host, for: key, estimatedMegabytes: estimatedMegabytes)
        }
        viewsMadeAhead.removeAll()
    }

    /// Whether a view made ahead is still waiting to join the kept views.
    var hasViewsMadeAhead: Bool { !viewsMadeAhead.isEmpty }

    /// Whether the block's view is kept off screen, ready to show again.
    func hasKeptView(forBlockWithKey key: LivePreviewBlockKey) -> Bool { detachedHosts.host(for: key) != nil }

    /// Lets go of the views kept off screen, as when the system runs low on memory.
    func dropDetachedViews() {
        detachedHosts.removeAll()
    }

    /// Gives the views the environment and appearance `signature` describes, in place,
    /// keeping their own state (a base's chosen view, a property being typed in); only
    /// those that read the index when nothing else changed. Returns whether it changed.
    func refreshViews(for signature: LivePreviewWidgetSignature, entries: [LivePreviewBlockEntry], makeRootView: (LivePreviewBlockEntry) -> RenderedBlockRoot) -> Bool {
        guard signature != self.signature else { return false }
        let changesOnlyIndex = self.signature?.appearance == signature.appearance && self.signature?.drawingVersion == signature.drawingVersion
        self.signature = signature
        refreshViews(entries: entries, onlyThoseReadingIndex: changesOnlyIndex, makeRootView: makeRootView)
        return true
    }

    /// Gives the views on screen, and those kept off screen, new root views. Kept views of
    /// blocks no longer in the note are dropped, so none shows again with an older environment.
    func refreshViews(entries: [LivePreviewBlockEntry], onlyThoseReadingIndex: Bool = false, makeRootView: (LivePreviewBlockEntry) -> RenderedBlockRoot) {
        guard hasViews else { return }
        detachedHosts.removeHosts(notIn: Set(entries.map(\.key)))
        for entry in entries where !onlyThoseReadingIndex || LivePreviewWidgetSignature.readsIndex(entry.block) {
            if entry.block.kind == .frontmatter {
                guard let propertiesHost else { continue }
                propertiesHost.update(root: makeRootView(entry))
                propertiesHostBlockKey = entry.key
            } else if let host = hosts[entry.key] ?? detachedHosts.host(for: entry.key) {
                host.update(root: makeRootView(entry))
            }
        }
    }

    /// A block's view, with the vault's fonts, theme and accent passed in: a hosted view
    /// does not inherit SwiftUI's environment from the editor. A view is kept while its
    /// block moves with edits elsewhere, so its actions find the block by key when they run.
    /// - Parameter colorScheme: Passed where the hosted view does not take the appearance
    ///   from the text view it is in, as on the iPad.
    /// - Parameter sourceEditing: How a table's view, or a callout's for the tables of its body,
    ///   edits cells in the note; nil leaves the table to be edited as source, as one a comment
    ///   runs out of always is.
    /// - Parameter currentLocation: Where the block starts in the note now, found by its key.
    static func rootView(for entry: LivePreviewBlockEntry, environment: LivePreviewEnvironment, accentHex: String, colorScheme: ColorScheme?,
                         pictureShapes: LivePreviewPictureShapes? = nil, revealSource: @escaping () -> Void, reportHeight: @escaping (CGFloat) -> Void,
                         sourceEditing: RenderedBlockSourceEditing? = nil, currentLocation: (@MainActor () -> Int?)? = nil) -> RenderedBlockRoot {
        let accent = GraphitePreferences.accentColor(forHex: accentHex)
        let formulaDefinitions = FormulaDefinitionReading(macros: entry.block.formulaMacros, showsDefinitions: true)
        let widget = LivePreviewWidgetView(block: entry.block, environment: environment.with(formulaDefinitions),
                                           revealSource: revealSource, reportHeight: reportHeight,
                                           sourceEditing: entry.block.editsSourceInItsView ? sourceEditing : nil,
                                           currentLocation: currentLocation)
            .environment(\.livePreviewPictureShapes, pictureShapes)
            .environment(\.lassoNoteDestination, environment.lassoNoteDestination)
            .environment(\.stickers, environment.stickers).environment(\.sidePencilToolbox, environment.sidePencilToolbox)
            .environment(\.embeddedPDFSessions, environment.embeddedPDFSessions)
            .environment(\.readingMediaPlayers, environment.mediaPlayers).environment(\.transcribeRecording, environment.transcribeRecording)
            // Pictures inside a table or a sentence zoom when tapped, as in the reading view.
            .environment(\.readingImageActions, environment.viewImage.map { viewImage in
                let providerIdentity = environment.embeddedPDFSessions.map(ObjectIdentifier.init) ?? ObjectIdentifier(LivePreviewWidgetView.self)
                return ReadingImageActions(providerIdentity: providerIdentity, viewImage: viewImage, editDrawing: environment.editDrawing,
                                           drawOnImage: environment.drawOnImage, tabOpening: environment.pictureTabOpening,
                                           viewVideo: environment.viewVideo, saveToPhotos: environment.saveImageToPhotos,
                                           removal: environment.pictureRemoval, naming: environment.pictureNaming)
            })
            .environment(\.readingNoteLinkOpening, environment.noteLinkOpening)
            .environment(\.communityPluginCodeBlocks, environment.pluginCodeBlocks)
            .environment(\.communityPluginsTurnOnOffer, environment.pluginsTurnOnOffer)
            .environment(\.noteTypography, environment.typography)
            .environment(\.noteTheme, environment.theme)
            .environment(\.codeColorTheme, environment.codeColorTheme)
            .tint(accent)
            .environment(\.accent, accent)
        guard let colorScheme else { return RenderedBlockRoot(view: AnyView(widget), revealSource: revealSource) }
        return RenderedBlockRoot(view: AnyView(widget.environment(\.colorScheme, colorScheme)), revealSource: revealSource)
    }
}

/// A rendered block's view, and how it shows the block's source, for its "Edit Source" menu.
struct RenderedBlockRoot {
    let view: AnyView
    let revealSource: () -> Void
}

/// An item a rendered block's view adds to its menu, above "Edit Source".
struct RenderedBlockMenuItem {
    let title: String
    var symbolName: String? = nil
    var isEnabled = true
    /// Shown in red, as what deletes a file is.
    var isDestructive = false
    /// Shown with a checkmark, as a table column's alignment is.
    var isChosen = false
    /// Shown as a submenu when not empty.
    var children: [RenderedBlockMenuItem] = []
    var action: (() -> Void)? = nil
}

/// What a block's view adds to its menu, for the point the menu opens at, in the view's
/// coordinates. Each block view's menu keeps one and gives it to the view through the
/// environment, so the view fills it in once and it stays across new root views.
@MainActor
final class RenderedBlockMenuContext {
    /// Shows the block's Markdown, as the menu's Edit Source does (`RenderedBlockEditSourceMenu`).
    fileprivate(set) var revealSource: (() -> Void)?
    var itemsAtPoint: ((CGPoint) -> [RenderedBlockMenuItem])?
    /// The commands of a picture at the point, before the view's own (`RenderedBlockPictureMenu`).
    var pictureItemsAtPoint: ((CGPoint) -> [RenderedBlockMenuItem])?
    /// What takes the picture at the point away, in a group of its own at the menu's end: the farthest from the commands used
    /// every day, so a finger does not land on it by accident (`RenderedBlockPictureMenu`).
    var removalItemsAtPoint: ((CGPoint) -> [RenderedBlockMenuItem])?
    /// The videos drawn in the block, whose commands come first when the menu opens on one (`EmbeddedVideoMenuPlacement`).
    let videoMenus = RenderedBlockVideoMenus()
    /// The pointer at a point of the block, in its top-down coordinates, or off the block (nil); told by the
    /// block's own view, for a view that SwiftUI's hover does not reach (HUNT-389) or would cover (HUNT-445).
    var pointerMoved: ((CGPoint?) -> Void)?
    /// The cursor of a handle of the block at a point (a table's grip), which the note's text view shows (`RenderedBlockDragCursor`).
    var dragCursorAtPoint: ((CGPoint) -> DragCursor?)?
    /// False where a long press belongs to the block's own content, as the phone's Properties rows, which it drags.
    var opensMenuOnLongPress = true
    /// True at a point (top-down, in the block) whose secondary click on the Mac belongs to the block's content, as a
    /// base's map, which answers it with New Note Here; the block's menu does not open there.
    var ownsMenuPress: ((CGPoint) -> Bool)?
    /// Where the block draws bases, whose rows, cards and column headers have menus of their own: there the Mac opens theirs,
    /// and the block's menu where the base has none.
    var contentMenuFrames: [UUID: CGRect] = [:]
    /// Takes a long press (iOS) at a point the block's content owns, as a base's map drops New Note Here's pin; true when
    /// it did, and neither the block's menu opens nor the embed is lifted (`TouchEmbedMoving`).
    var takeLongPress: ((CGPoint) -> Bool)?
    /// The pictures the view draws, where a finger lifting one of a row, or letting another go beside one, finds them.
    var drawnPictures: RenderedBlockPictures?
    /// Puts the cursor beside the picture nearest a point of the block, for a tap on none of them; set for a line of pictures
    /// (`CaretBesidePictures`).
    var placeCaretBesidePicture: ((CGPoint) -> Void)?
    /// Write Before and Write After for one of `drawnPictures`; set for a line of pictures (`CaretBesidePictures`).
    var writingItemsOfPicture: ((Int) -> [RenderedBlockMenuItem])?
    /// Moves the block's embed past the block after it (true) or before it, as VoiceOver's Move Down and Move Up do;
    /// set on the iPhone and the iPad by `TouchEmbedMoving`.
    var moveEmbed: ((Bool) -> Void)?

    func hasContentMenu(at point: CGPoint) -> Bool { contentMenuFrames.values.contains { frame in frame.contains(point) } }

    /// What writes beside the picture at `point`, first in the menu in a group of its own.
    func writingItems(at point: CGPoint) -> [RenderedBlockMenuItem] {
        drawnPictures?.pictureIndex(at: point).flatMap { index in writingItemsOfPicture?(index) } ?? []
    }

    /// Everything the view adds to its menu at `point`, after `writingItems(at:)`.
    func items(at point: CGPoint) -> [RenderedBlockMenuItem] {
        videoMenus.items(at: point) + (pictureItemsAtPoint?(point) ?? []) + (itemsAtPoint?(point) ?? [])
    }
}

extension EnvironmentValues {
    @Entry var renderedBlockMenuContext: RenderedBlockMenuContext? = nil
}

/// A rendered block's menu (a long press on the iPad, a secondary click on the Mac), on the
/// block's view itself: what the view adds for the point, such as a table's row and column
/// commands, then "Edit Source". SwiftUI's context menu worked out its menu, symbol image
/// included, every time the block's view was drawn, which on the iPad was a large part of
/// every frame of a scroll; this menu is made when it opens.
@MainActor
final class RenderedBlockEditSourceMenu: NSObject {
    nonisolated(unsafe) static var associationKey: UInt8 = 0
    static let title = "Edit Source"
    static let symbolName = "chevron.left.forwardslash.chevron.right"
    var revealSource: () -> Void
    let context = RenderedBlockMenuContext()

    init(revealSource: @escaping () -> Void) {
        self.revealSource = revealSource
        super.init()
        context.revealSource = { [weak self] in self?.revealSource() }
    }

    #if canImport(UIKit)
    /// Whether `view` is a rendered block's, also one whose view was given no menu of its own.
    static func belongsToRenderedBlock(_ view: UIView) -> Bool {
        // SwiftUI can put a responder of its own, for the keys, between the block's view and its controller.
        var responder = view.next
        while let next = responder, !(next is UIView) {
            if let host = next as? RenderedBlockHost { return objc_getAssociatedObject(host, &associationKey) is RenderedBlockEditSourceMenu }
            responder = next.next
        }
        return false
    }

    func install(on view: UIView) {
        view.addInteraction(UIContextMenuInteraction(delegate: self))
        view.addGestureRecognizer(RenderedBlockPointerFollower(context: context))
    }
    #else
    func install(on view: NSView) {
        if let hostingView = view as? RenderedBlockHostingView {
            hostingView.blockMenu = self
        } else {
            view.menu = makeMenu(at: nil)
        }
    }

    /// - Parameter point: Where the menu opens, in the view; nil for the menu without the
    ///   view's own items. AppKit measures from the bottom of a view that is not flipped.
    func makeMenu(at point: CGPoint?, isFlipped: Bool = true, height: CGFloat = 0) -> NSMenu {
        let menu = NSMenu()
        // Items say themselves whether they can be chosen (a header row cannot be deleted).
        menu.autoenablesItems = false
        if let point {
            let items = contentItems(at: point, isFlipped: isFlipped, height: height)
            for group in [writingItems(at: point, isFlipped: isFlipped, height: height), items] where !group.isEmpty {
                for item in group { menu.addItem(item) }
                menu.addItem(.separator())
            }
        }
        menu.addItem(menuItem(for: RenderedBlockMenuItem(title: Self.title, symbolName: Self.symbolName, action: { [weak self] in self?.revealSource() })))
        let removalItems = point.map { point in removalItems(at: point, isFlipped: isFlipped, height: height) } ?? []
        if !removalItems.isEmpty { menu.addItem(.separator()) }
        for item in removalItems { menu.addItem(item) }
        return menu
    }

    /// The view's own items for a point, as `makeMenu` puts them first.
    func contentItems(at point: CGPoint, isFlipped: Bool, height: CGFloat) -> [NSMenuItem] {
        context.items(at: isFlipped ? point : CGPoint(x: point.x, y: height - point.y)).map(menuItem(for:))
    }

    /// What writes beside the picture at a point, as `makeMenu` puts it before everything else.
    private func writingItems(at point: CGPoint, isFlipped: Bool, height: CGFloat) -> [NSMenuItem] {
        context.writingItems(at: isFlipped ? point : CGPoint(x: point.x, y: height - point.y)).map(menuItem(for:))
    }

    /// What takes the picture at a point away, as `makeMenu` puts it last.
    private func removalItems(at point: CGPoint, isFlipped: Bool, height: CGFloat) -> [NSMenuItem] {
        (context.removalItemsAtPoint?(isFlipped ? point : CGPoint(x: point.x, y: height - point.y)) ?? []).map(menuItem(for:))
    }

    private func menuItem(for item: RenderedBlockMenuItem) -> NSMenuItem {
        let nativeItem = NSMenuItem(title: item.title, action: nil, keyEquivalent: "")
        if item.children.isEmpty, let action = item.action {
            // The item's target is weak; the item keeps it as its represented object.
            let target = RenderedBlockMenuAction(action)
            nativeItem.target = target
            nativeItem.action = #selector(RenderedBlockMenuAction.performAction)
            nativeItem.representedObject = target
        }
        nativeItem.isEnabled = item.isEnabled
        nativeItem.state = item.isChosen ? .on : .off
        if let symbolName = item.symbolName { nativeItem.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) }
        if !item.children.isEmpty {
            let submenu = NSMenu(title: item.title)
            submenu.autoenablesItems = false
            for child in item.children { submenu.addItem(menuItem(for: child)) }
            nativeItem.submenu = submenu
        }
        return nativeItem
    }

    #endif
}

extension RenderedBlockTextView {
    /// Adds a block's view to the note's text view. On iOS it goes just above the view that draws the text, under the
    /// scroll view's own views: added on top, a callout or a table covered the soft edge effect that fades the iPhone's
    /// text out under the bottom bar, and showed through the bar's glass until the first scroll put the effect back in
    /// front (persona review, 2026-12-05).
    func addRenderedBlockView(_ view: RenderedBlockTextView) {
        #if canImport(UIKit)
        if let textInputView = (self as? UITextView)?.textInputView, textInputView.superview === self {
            insertSubview(view, aboveSubview: textInputView)
            return
        }
        #endif
        addSubview(view)
    }
}

#if canImport(AppKit) && !canImport(UIKit)
/// A menu item's action, kept by the item: AppKit menu items take a selector, not a closure.
private final class RenderedBlockMenuAction: NSObject {
    let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func performAction() { action() }
}
#endif

#if canImport(UIKit)
extension RenderedBlockEditSourceMenu: UIContextMenuInteractionDelegate {
    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        // A long press on a base's map drops New Note Here's pin instead of opening the menu.
        guard context.opensMenuOnLongPress, context.takeLongPress?(location) != true else { return nil }
        // The press's point names the menu, so its preview can be the picture pressed (`RenderedBlockPictureMenu.swift`).
        let configuration = UIContextMenuConfiguration(identifier: NSValue(cgPoint: location), previewProvider: nil) { [weak self] _ in
            self?.makeMenu(at: location)
        }
        // A menu that opens above the picture has its end at the finger, where Delete Picture… stands: the order then turns, so
        // that taking a picture away is the farthest from the finger on either side.
        if context.removalItemsAtPoint?(location).isEmpty == false { configuration.preferredMenuElementOrder = .priority }
        return configuration
    }

    func makeMenu(at point: CGPoint? = nil) -> UIMenu {
        let groups = (point.map { point in [context.writingItems(at: point), context.items(at: point)] } ?? []).filter { items in !items.isEmpty }
        let editSource = UIAction(title: Self.title, image: UIImage(systemName: Self.symbolName)) { [weak self] _ in self?.revealSource() }
        guard !groups.isEmpty else { return UIMenu(children: [editSource]) }
        let removalItems = point.flatMap { point in context.removalItemsAtPoint?(point) } ?? []
        let removalGroup = removalItems.isEmpty ? [] : [UIMenu(options: .displayInline, children: removalItems.map(Self.menuElement(for:)))]
        let viewGroups = groups.map { items in UIMenu(options: .displayInline, children: items.map(Self.menuElement(for:))) }
        return UIMenu(children: viewGroups + [editSource] + removalGroup)
    }

    private static func menuElement(for item: RenderedBlockMenuItem) -> UIMenuElement {
        let image = item.symbolName.flatMap { symbolName in UIImage(systemName: symbolName) }
        if !item.children.isEmpty { return UIMenu(title: item.title, image: image, children: item.children.map(menuElement(for:))) }
        let action = item.action
        var attributes: UIMenuElement.Attributes = item.isEnabled ? [] : .disabled
        if item.isDestructive { attributes.insert(.destructive) }
        return UIAction(title: item.title, image: image, attributes: attributes, state: item.isChosen ? .on : .off) { _ in action?() }
    }
}
#endif

/// What Live Preview's rendered blocks show besides their source, in two parts: the
/// appearance and settings every block shows, and the index state that only some blocks
/// read. A save changes the index state, so after each pause in typing only the blocks
/// that read it are given the new state; the others keep their views untouched.
struct LivePreviewWidgetSignature: Equatable {
    /// The appearance and settings every block shows, compared as values: the editor makes a
    /// signature at each of its updates, several in every push and pop of a phone's note, and
    /// the description of the vault's fonts this once was a string of took 8 to 14 ms of the
    /// main thread each time (simulator, 2026-12-03), with the palette and property types
    /// sorted and joined as well.
    struct Appearance: Equatable {
        let textSize: Double
        let typography: NoteTypography
        let themeFingerprint: String
        let colorsEnabled: Bool
        let paletteHexByName: [String: String]
        let accentHex: String
        let updatesProperties: Bool
        let declaredPropertyTypes: [String: PropertyType]
        let notePath: String
        /// The settings of code, callouts, line breaks and pictures, which a callout's body and an embedded note are drawn with.
        let codeColorTheme: CodeColorTheme
        let drawsCalloutLayouts: Bool
        let usesStrictLineBreaks: Bool
        let runsFromRightToLeft: Bool
        let embeddedImageColumnWidth: CGFloat?
        /// Whether pictures offer to be drawn on, and drawings to be edited.
        let editsDrawings: Bool
        /// Plugins turned on or off: a base shown meanwhile draws a plugin's view, or offers to turn them on.
        let communityPlugins: CommunityPluginsState
    }

    /// What a block's view knows of the vault's community plugins. A window draws its note
    /// before it takes the vault's plugin host, with neither the host nor the offer to turn
    /// plugins on, so a base of a plugin's type called it unsupported until it was drawn again:
    /// plugins off, nothing else changed, and the message stayed.
    enum CommunityPluginsState: Equatable {
        /// The window has not taken the vault's plugins yet.
        case unknown
        /// Off for the vault: a base offers to turn them on.
        case off
        /// On, through this host.
        case on(host: ObjectIdentifier)

        init(host: CommunityPluginHost?, offersToTurnOn: Bool) {
            if let host { self = .on(host: ObjectIdentifier(host)) } else { self = offersToTurnOn ? .off : .unknown }
        }
    }

    /// Nil without an environment.
    let appearance: Appearance?
    let index: String
    /// Changes when a file the vault shows changes, such as a drawing saved; every block
    /// that shows a file looks it up again.
    let drawingVersion: Int

    /// `notePath` is where the blocks' links are followed from; the note can be renamed.
    init(environment: LivePreviewEnvironment?, accentHex: String, notePath: String) {
        guard let environment else {
            appearance = nil
            index = ""
            drawingVersion = 0
            return
        }
        drawingVersion = environment.drawingVersion
        appearance = Appearance(textSize: environment.textSize, typography: environment.typography,
                                themeFingerprint: environment.theme?.tokens.fingerprint ?? "", colorsEnabled: environment.colorsEnabled,
                                paletteHexByName: environment.paletteHexByName, accentHex: accentHex,
                                updatesProperties: environment.updateProperties != nil, declaredPropertyTypes: environment.declaredPropertyTypes,
                                notePath: notePath, codeColorTheme: environment.codeColorTheme, drawsCalloutLayouts: environment.drawsCalloutLayouts,
                                usesStrictLineBreaks: environment.usesStrictLineBreaks, runsFromRightToLeft: environment.runsFromRightToLeft,
                                embeddedImageColumnWidth: environment.embeddedImageColumnWidth,
                                editsDrawings: environment.editDrawing != nil,
                                communityPlugins: CommunityPluginsState(host: environment.pluginCodeBlocks,
                                                                        offersToTurnOn: environment.pluginsTurnOnOffer != nil))
        index = "\(environment.indexVersion)|\(environment.baseContext?.isIndexComplete ?? false)"
    }

    /// Whether a block's view reads the index: a base runs its query again, an embed not
    /// found yet looks for its file again, and a callout can contain either. The index
    /// changes with every save, so a callout of text only was drawn again each time typing
    /// paused.
    static func readsIndex(_ block: LivePreviewBlock) -> Bool {
        switch block.kind {
        case .embed, .baseDefinition, .imageLine: true
        case .callout: block.markdown.contains("![") || block.markdown.contains("base")
        // A picture in a cell that the index has not read yet is looked up again once it has:
        // a table of photos opened while the vault was indexing kept them as text.
        case .table, .htmlTable: block.markdown.contains("![")
        case .frontmatter, .mathBlock, .horizontalRule, .pluginCodeBlock, .mermaidDiagram, .webFrame: false
        }
    }
}

/// The height a rendered block's view is given before it has measured itself, from what its
/// source says of its size; the view's own height replaces it.
enum LivePreviewBlockHeightEstimate {
    /// - Parameter zoomScale: How much the note's text is zoomed, which the `|width` of its pictures follows.
    /// - Parameter drawsPictureGrids: Whether a line of pictures is a grid (`PictureRows`), as on the phone.
    /// - Parameter pictureAspectRatio: Width over height of an embed's picture, nil where it is not known.
    static func height(of block: LivePreviewBlock, columnWidth: CGFloat, zoomScale: Double = 1, drawsPictureGrids: Bool = false,
                       pictureAspectRatio: (EmbedReference) -> CGFloat? = { _ in nil }) -> CGFloat {
        switch block.kind {
        case .frontmatter: return 44 + 34 * CGFloat(block.markdown.components(separatedBy: "\n").count - 2)
        case .table: return 40 * CGFloat(block.markdown.components(separatedBy: "\n").count - 1) + 16
        case .mathBlock: return 72
        case .horizontalRule: return 28
        case .callout: return 56 + 30 * CGFloat(block.markdown.components(separatedBy: "\n").count - 1)
        case .baseDefinition: return EmbeddedBaseView.defaultHeight
        case .pluginCodeBlock: return 120
        // A diagram's height comes from its layout, not from its lines: a few ranks of a flowchart, or a pie chart's
        // disc under its title.
        case .mermaidDiagram: return 300
        // The tag gives the height, so the lines below are where they will stay before the page loads; the view's
        // vertical padding is the rest.
        case .webFrame(let frame): return CGFloat(frame.shownHeight(columnWidth: Double(columnWidth))) + 8
        // A row a `<tr>`, the header's included.
        case .htmlTable: return 40 * CGFloat(max(1, block.markdown.components(separatedBy: "<tr").count - 1)) + 16
        case .embed(let embed):
            // The picture at 16:9 and a line of title under it.
            if WebVideo(embed: embed) != nil { return min(columnWidth, WebVideoCard.maximumWidth) * 9 / 16 + 44 }
            let fileExtension = (WikiLinkResolver.pathPart(embed.target) as NSString).pathExtension.lowercased()
            if DocumentKind.videoFileExtensions.contains(fileExtension) { return columnWidth * 9 / 16 + 8 }
            if DocumentKind.audioFileExtensions.contains(fileExtension) { return 96 }
            if fileExtension == "pdf" { return 570 }
            if fileExtension == "base" { return EmbeddedBaseView.defaultHeight }
            if DocumentKind(fileExtension: fileExtension) == .image {
                guard let aspectRatio = pictureAspectRatio(embed), aspectRatio > 0 else { return 280 }
                let writtenWidth = embed.displaySize.map { size in CGFloat(size.scaled(by: zoomScale).fittedWidth(aspectRatio: aspectRatio)) }
                return min(writtenWidth ?? columnWidth, columnWidth) / aspectRatio + 2 * RenderedBlockTableRoom.aroundOtherBlocks
            }
            return 60
        case .imageLine(let pieces):
            if drawsPictureGrids, let pictures = PictureRows.pictures(in: pieces) {
                return PictureGridLayout.height(count: pictures.count, width: columnWidth) + 8
            }
            return LivePreviewImageLineView.estimatedHeight(of: pieces, columnWidth: columnWidth, zoomScale: zoomScale, pictureAspectRatio: pictureAspectRatio)
        }
    }
}

private extension LivePreviewBlock {
    /// Whether the block's view edits its source itself: table cells, its own or those of a
    /// callout's body, and a picture's width when its corner is dragged, alone on its line or
    /// beside others. A block a comment runs out of is edited as source.
    var editsSourceInItsView: Bool {
        guard !isCutByComment else { return false }
        switch kind {
        case .embed, .imageLine: return true
        case .table, .callout, .frontmatter, .mathBlock, .baseDefinition, .horizontalRule, .pluginCodeBlock, .mermaidDiagram, .webFrame, .htmlTable:
            return kind.editsTablesInItsView
        }
    }
}
