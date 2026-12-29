/**
 * File: TouchEmbedMoving.swift
 * ----------------------------
 * Layer: UI
 * Description: Moving an embed of Live Preview by touch on the iPhone and the iPad: a long press on a picture, PDF,
 *              video, base or other embed lifts it as the system lifts a photo, dragging shows where it goes with the
 *              block handles' drop line, or a bar beside a picture it would join, the note scrolls near its edges,
 *              and letting go moves the embed's line as one edit.
 *
 * Authors: Bahey Shalash
 * Version: 0.8
 * Date: 29/12/2026
 */

import CoreGraphics
import GraphiteCore
import SwiftUI

/// How fast the note scrolls while a lifted embed is held near its top or bottom edge.
enum EmbedDragAutoscroll {
    /// How far from an edge of the visible text the note starts to scroll, in points.
    static let edgeZone: CGFloat = 72
    /// The speed with the finger at the edge itself, in points a second.
    static let fastestSpeed: CGFloat = 1_400

    /// The scroll speed, in points a second, for a finger `distanceFromTop` and `distanceFromBottom` points from the
    /// visible text's edges: negative scrolls up, zero outside the edge zones, growing with the square of how far
    /// into a zone the finger is, so a finger resting just inside one creeps and one at the edge races.
    static func speed(distanceFromTop: CGFloat, distanceFromBottom: CGFloat) -> CGFloat {
        if distanceFromTop < edgeZone { return -fastestSpeed * closeness(distanceFromTop) }
        if distanceFromBottom < edgeZone { return fastestSpeed * closeness(distanceFromBottom) }
        return 0
    }

    private static func closeness(_ distance: CGFloat) -> CGFloat {
        let fraction = 1 - min(max(distance, 0), edgeZone) / edgeZone
        return fraction * fraction
    }
}

#if canImport(UIKit)
import UIKit

/// Where a lifted embed would go if the finger lifted now.
enum EmbedDropTarget: Equatable {
    /// Between blocks, or between a list's items.
    case place(EmbedDropPlace)
    /// Beside the picture whose embed is at `embed`, on its line.
    case beside(embed: NSRange, side: PictureSide)
}

/// The embeds of one iPhone or iPad note editor as their own handles (Docs/Embed-moving-todo.md). Each embed's view
/// gets a `UIDragInteraction` beside its menu's `UIContextMenuInteraction`, as a photo has in Files and Photos: a long
/// press shows the menu while the finger rests, and moving the finger turns the lift into a drag. A swipe that starts
/// without the long press stays the scroll view's, and a tap stays the view's own. The drag carries only a type no
/// other view or app reads, so the text view's own drop interaction leaves it alone and it never leaves the app;
/// this one's drop interaction, on the same text view, moves the embed's line where it is let go, with the block
/// handles' blocks, drop line and Undo (`TouchBlockHandles`).
@MainActor
final class TouchEmbedMoving: NSObject, UIDragInteractionDelegate, UIDropInteractionDelegate {
    /// The type of the drag's only item.
    static let dragTypeIdentifier = "com.graphite.study.embed-move"
    /// The part of a picture's height, at its top and at its bottom, that stays a place between blocks: only the
    /// middle puts a picture beside it, so an embed can still go just above or below a picture.
    private static let pictureEdgeBand: CGFloat = 0.2

    /// A move under way, from the lift to the drop.
    struct Move {
        let moved: MovedEmbed
        /// The note's revision when it was lifted; a note changed meanwhile moves nothing.
        let revision: Int
        let places: [EmbedDropPlace]
        /// Whether it is one picture, which can join another's line.
        let isSinglePicture: Bool
        /// The picture lifted, in its view, which the lifted preview shows alone; nil for any other embed.
        let liftedPictureFrame: CGRect?
        var target: EmbedDropTarget?
        /// The drop line or bar shown for `target`, in the text view.
        var markFrame: CGRect?
        /// The finger in the window, where the place under it is found again as the note scrolls.
        var locationInWindow: CGPoint?
        /// Whether the finger is over the note's text rather than over a bar above or below it, where nothing can be
        /// dropped but the note goes on scrolling.
        var isOverText = true
        /// Where the embed's first line starts once it was let go between blocks.
        var landedLine: Int?
    }

    private let blockHandles: TouchBlockHandles
    private weak var textView: UITextView?
    private(set) var dropInteraction: UIDropInteraction?
    private(set) var move: Move?
    private let scroller = EmbedDragScroller()
    private var haptics: HapticPlayer?
    private var cachedMovableBlocks: (revision: Int, blocks: [HandleBlock])?
    /// The rendered blocks' views, which slide apart at the drop place (`EmbedDropGap`).
    var blockViews: () -> [UIView] = { [] }
    let dropGap = EmbedDropGap()
    /// The picture alone on its line under the finger, shown beside the lifted one as the two will be laid out.
    let besidePreview = EmbedBesidePreview()
    /// The mark the gap was last opened at.
    private var gapMark: CGRect?
    /// The view of the embed let go, hidden at its new place until the dragged picture has settled there.
    private weak var landingView: UIView?
    /// Where the block with a key starts in the note now. A view's block is found by the key its drag holds: after an
    /// edit, TextKit can measure the hidden lines at a view's top as another block's for a while.
    var blockLocation: (LivePreviewBlockKey) -> Int? = { _ in nil }

    init(blockHandles: TouchBlockHandles) {
        self.blockHandles = blockHandles
        super.init()
        scroller.didScroll = { [weak self] in
            guard let self, let move = self.move, move.isOverText, let location = move.locationInWindow else { return }
            self.updateTarget(atWindowPoint: location)
        }
    }

    /// Takes the drops of lifted embeds on `textView`.
    func attach(to textView: UITextView) {
        guard dropInteraction == nil else { return }
        self.textView = textView
        let interaction = UIDropInteraction(delegate: self)
        textView.addInteraction(interaction)
        dropInteraction = interaction
        haptics = HapticPlayer(view: textView, currentSeconds: { CACurrentMediaTime() })
    }

    /// Makes a new block view the handle of its embed: an embed's view is lifted whole, a callout's only by one of its
    /// pictures. An embed also offers VoiceOver's Move Up and Move Down.
    func prepare(_ host: RenderedBlockHost, showing entry: LivePreviewBlockEntry) {
        let block = entry.block
        guard block.kind.isMovedByTouch || block.kind == .callout else { return }
        let view = host.placedView
        let interaction = EmbedDragInteraction(delegate: self, blockKey: entry.key)
        // Off by default on the iPhone.
        interaction.isEnabled = true
        view.addInteraction(interaction)
        guard block.kind.isMovedByTouch else { return }
        RenderedBlockEditSourceMenu.installed(on: view)?.context.moveEmbed = { [weak self, weak view] isDown in
            guard let self, let view else { return }
            self.moveByAccessibility(of: view, isDown: isDown)
        }
    }

    // MARK: Lifting

    /// What a long press at `point` of a block's view lifts: one picture of a row or of a callout when the finger is on
    /// it, else the embed's whole block; nil outside Live Preview and for a callout's text.
    func movedEmbed(at point: CGPoint, in view: UIView) -> MovedEmbed? {
        guard let (block, state) = block(under: view) else { return nil }
        if block.kind == .callout {
            let pictures = EmbedMoveEditing.pictureEmbeds(inLinesOf: block.range, in: state.source)
            let drawn = drawnPictures(in: view)
            guard let index = drawn.firstIndex(where: { picture in picture.frame.contains(point) }),
                  let picture = CalloutPictures.written(pictures, drawnAs: drawn.map(\.path.name))[index] else { return nil }
            return EmbedMoveEditing.movedPicture(pictures[picture], in: block, text: state.source)
        }
        let pictures = EmbedMoveEditing.pictureEmbeds(onLineAt: block.range.location, in: state.source)
        if pictures.count >= PictureRows.minimumPictureCount,
           let frames = pictureFrames(in: view, block: block, source: state.source, count: pictures.count),
           let index = frames.firstIndex(where: { frame in frame.contains(point) }) {
            return EmbedMoveEditing.movedPicture(pictures[index], in: block, text: state.source)
        }
        return .block(block)
    }

    /// Starts moving what a press at `point` of `view` lifts; false when it lifts nothing.
    @discardableResult
    func beginMove(at point: CGPoint, in view: UIView) -> Bool {
        guard let state = blockHandles.noteState(), let moved = movedEmbed(at: point, in: view) else { return false }
        let blocks = blockHandles.currentBlocks(for: state)
        let isSinglePicture = EmbedMoveEditing.isSinglePicture(moved, in: state.source)
        // A picture is lifted alone, without the empty column beside it; any other embed with its whole view.
        move = Move(moved: moved, revision: state.revision, places: EmbedMoveEditing.places(for: moved, in: blocks, text: state.source),
                    isSinglePicture: isSinglePicture, liftedPictureFrame: isSinglePicture ? liftedFrame(at: point, in: view, source: state.source) : nil)
        haptics?.prepare(for: .selection)
        return true
    }

    private func liftedFrame(at point: CGPoint, in view: UIView, source: NSString) -> CGRect? {
        guard let (block, _) = block(under: view) else { return nil }
        if block.kind == .callout { return drawnPictures(in: view).first { picture in picture.frame.contains(point) }?.frame }
        let count = EmbedMoveEditing.pictureEmbeds(onLineAt: block.range.location, in: source).count
        let frames = pictureFrames(in: view, block: block, source: source, count: count)
        return frames?.count == 1 ? frames?.first : frames?.first { frame in frame.contains(point) }
    }

    /// The block a rendered block's view is drawn over: the one at the start of the line where the view's block starts,
    /// or, for a view of no block known, the one at the height of the view's top.
    private func block(under view: UIView) -> (HandleBlock, (source: NSString, revision: Int))? {
        guard let textView, view.superview === textView, let state = blockHandles.noteState() else { return nil }
        let key = view.interactions.lazy.compactMap { interaction in (interaction as? EmbedDragInteraction)?.blockKey }.first
        let lineStart = key.flatMap(blockLocation).flatMap { location -> Int? in
            guard location <= state.source.length else { return nil }
            return state.source.lineRange(for: NSRange(location: location, length: 0)).location
        }
        guard let offset = lineStart ?? blockHandles.characterOffset(atHeightOf: CGPoint(x: 1, y: view.frame.minY + 1), in: textView),
              let block = BlockHandleEditing.block(at: offset, in: movableBlocks(for: state)) else { return nil }
        return (block, state)
    }

    /// The note's blocks with each line of a stack of embeds as a block of its own (`EmbedMoveEditing.movableBlocks`),
    /// found once per text revision.
    private func movableBlocks(for state: (source: NSString, revision: Int)) -> [HandleBlock] {
        if let cachedMovableBlocks, cachedMovableBlocks.revision == state.revision { return cachedMovableBlocks.blocks }
        let blocks = EmbedMoveEditing.movableBlocks(blockHandles.currentBlocks(for: state), in: state.source)
        cachedMovableBlocks = (state.revision, blocks)
        return blocks
    }

    /// Where the view draws each picture of its block, in its own coordinates and in the note's order: the tiles of
    /// the phone's grid, worked out as the grid lays them out, or the frames the pictures reported to the block's
    /// menu; nil when they do not match the block's pictures one for one, as while one is still loading.
    private func pictureFrames(in view: UIView, block: HandleBlock, source: NSString, count: Int) -> [CGRect]? {
        let lineRange = source.lineRange(for: NSRange(location: block.range.location, length: 0))
        let line = source.substring(with: lineRange).trimmingCharacters(in: .newlines)
        if SettingsDevice.current == .phone, PictureRows.pictures(onLine: line) != nil {
            return PictureGridView.tileFrames(count: count, inBlockOfWidth: view.bounds.width)
        }
        let frames = drawnPictures(in: view).map(\.frame)
        return frames.count == count ? frames : nil
    }

    /// The pictures the block's view has drawn, as they reported themselves to the block's menu.
    private func drawnPictures(in view: UIView) -> [ZoomablePictureFrame] {
        RenderedBlockEditSourceMenu.installed(on: view)?.context.drawnPictures?.frames ?? []
    }

    // MARK: Dragging

    /// Finds where the embed would go with the finger at `windowPoint`, shows it, and scrolls the note when the finger
    /// is near its top or bottom edge.
    func updateTarget(atWindowPoint windowPoint: CGPoint) {
        guard var move, let textView, let state = blockHandles.noteState(), state.revision == move.revision else { return clearTarget() }
        move.locationInWindow = windowPoint
        move.isOverText = true
        let point = textView.convert(windowPoint, from: nil)
        let hover = move.isSinglePicture ? pictureHover(at: point, for: move, source: state.source) : .notOverPicture
        let found: (target: EmbedDropTarget, mark: CGRect)?
        switch hover {
        case .beside(let target, let mark): found = (target, mark)
        case .besideAlone(let target, let side, let view, let picture):
            found = (target, besidePreview.show(picture: picture, of: view, side: side, in: textView, asGrid: SettingsDevice.current == .phone))
        case .overLiftedPicture: found = nil
        case .notOverPicture: found = placeTarget(atHeight: point.y, for: move, source: state.source)
        }
        if case .besideAlone = hover {} else { besidePreview.hide(animated: true) }
        if let found, found.target != move.target { haptics?.play(.selection, at: point) }
        move.target = found?.target
        move.markFrame = found?.mark
        self.move = move
        // The preview of the two pictures shows the place itself: no gap and no mark.
        let previewsPair = besidePreview.slotFrame != nil
        showGap(at: previewsPair ? nil : found?.mark, in: textView)
        if let mark = found?.mark, !previewsPair { blockHandles.showInsertionMark(mark, in: textView) } else { blockHandles.hideInsertionMark() }
        scroller.follow(point, in: textView)
    }

    /// The place between blocks nearest the finger's height. Only places from half a screen above the visible text to
    /// half a screen below it are measured: laying out lines far away at each step of the finger would slow the drag.
    private func placeTarget(atHeight height: CGFloat, for move: Move, source: NSString) -> (target: EmbedDropTarget, mark: CGRect)? {
        guard let textView else { return nil }
        let measured = textView.bounds.insetBy(dx: 0, dy: -textView.bounds.height / 2)
        let first = blockHandles.characterOffset(atHeightOf: CGPoint(x: 1, y: max(measured.minY, 0)), in: textView) ?? 0
        let last = blockHandles.characterOffset(atHeightOf: CGPoint(x: 1, y: measured.maxY), in: textView) ?? source.length
        let candidates = move.places.filter { place in place.location >= first && place.location <= max(last, first) }
        guard let nearest = BlockHandleDrop.nearest(candidates.map(\.location), to: height, heightOf: { location in
            blockHandles.destinationHeight(location, source: source, in: textView)
        }), let place = candidates.first(where: { place in place.location == nearest.destination }) else { return nil }
        let left = textView.textContainerInset.left
        let mark = CGRect(x: left, y: nearest.height - 1, width: textView.bounds.width - left - textView.textContainerInset.right, height: 2)
        return (.place(place), mark)
    }

    /// What a lifted picture over another picture's view would do there.
    enum PictureHover {
        /// Join the picture's line on one side of it, shown by `mark`.
        case beside(EmbedDropTarget, mark: CGRect)
        /// Join a picture alone on its line on `side`, shown by a preview of the two (`EmbedBesidePreview`): the
        /// picture is drawn at `picture` in `view`.
        case besideAlone(EmbedDropTarget, side: PictureSide, view: UIView, picture: CGRect)
        /// The finger is over the lifted picture's own place in its row: letting go changes nothing.
        case overLiftedPicture
        /// The finger is over no picture, or over a lone picture's top or bottom fifth: a place between blocks.
        case notOverPicture
    }

    /// The picture under the finger that the lifted picture would join, on the side the finger is over: a picture of
    /// its own line or of a row, not the lifted one itself. Over a lone picture only the middle of its height joins it,
    /// so an embed can still go just above or below it. Over a row of pictures the whole view chooses a gap of the row,
    /// the one nearest the finger: in a row laid out side by side the left or right half of a picture, with a bar at
    /// its edge; in a row the phone stacks into one column the upper or lower half, with a line at its top or bottom,
    /// so the order of the row is changed where the finger is rather than before or after the whole row.
    private func pictureHover(at point: CGPoint, for move: Move, source: NSString) -> PictureHover {
        guard let textView,
              let view = textView.subviews.last(where: { view in
                  !view.isHidden && view.interactions.contains { interaction in interaction is UIDragInteraction } && drawnFrame(of: view).contains(point)
              }),
              let (block, _) = block(under: view), block.kind != .callout else { return .notOverPicture }
        let pictures = EmbedMoveEditing.pictureEmbeds(onLineAt: block.range.location, in: source)
        let pointInView = textView.convert(point, to: view)
        guard !pictures.isEmpty, let frames = pictureFrames(in: view, block: block, source: source, count: pictures.count) else { return .notOverPicture }
        let isRow = pictures.count >= PictureRows.minimumPictureCount
        let index: Int
        if isRow {
            guard let nearest = frames.indices.min(by: { left, right in
                distance(from: pointInView, to: frames[left]) < distance(from: pointInView, to: frames[right])
            }) else { return .notOverPicture }
            index = nearest
        } else {
            guard let under = frames.firstIndex(where: { frame in frame.contains(pointInView) }) else { return .notOverPicture }
            let band = frames[under].height * Self.pictureEdgeBand
            guard pointInView.y > frames[under].minY + band, pointInView.y < frames[under].maxY - band else { return .notOverPicture }
            index = under
        }
        guard !isLifted(pictures[index].range, by: move.moved) else { return .overLiftedPicture }
        let frame = frames[index]
        let picture = view.convert(frame, to: textView)
        let isOneColumn = isRow && frames.allSatisfy { other in abs(other.minX - frames[0].minX) < 1 }
        if isOneColumn {
            let side: PictureSide = pointInView.y < frame.midY ? .left : .right
            let lineY = side == .left ? picture.minY - 3 : picture.maxY + 1
            return .beside(.beside(embed: pictures[index].range, side: side), mark: CGRect(x: picture.minX, y: lineY, width: picture.width, height: 2))
        }
        let side: PictureSide = pointInView.x < frame.midX ? .left : .right
        guard isRow else { return .besideAlone(.beside(embed: pictures[index].range, side: side), side: side, view: view, picture: frame) }
        let barX = side == .left ? picture.minX - 4 : picture.maxX + 2
        return .beside(.beside(embed: pictures[index].range, side: side), mark: CGRect(x: barX, y: picture.minY, width: 2, height: picture.height))
    }

    /// The view's frame with the pictures it draws: a row's view reports where its pictures go before the text view has
    /// made the view tall enough for them (421 points for three lines of photos 736 points tall on the iPad), and a
    /// finger over the lower photos meanwhile is still over the row.
    private func drawnFrame(of view: UIView) -> CGRect {
        drawnPictures(in: view).reduce(view.frame) { frame, picture in frame.union(picture.frame.offsetBy(dx: view.frame.minX, dy: view.frame.minY)) }
    }

    private func distance(from point: CGPoint, to frame: CGRect) -> CGFloat {
        let horizontal = max(frame.minX - point.x, 0, point.x - frame.maxX)
        let vertical = max(frame.minY - point.y, 0, point.y - frame.maxY)
        return (horizontal * horizontal + vertical * vertical).squareRoot()
    }

    private func isLifted(_ embed: NSRange, by moved: MovedEmbed) -> Bool {
        switch moved {
        case .block(let block): NSLocationInRange(embed.location, block.range)
        case .calloutLine(let line): NSLocationInRange(embed.location, line)
        case .pictureInRow(_, let liftedEmbed): liftedEmbed == embed
        }
    }

    private func clearTarget() {
        move?.target = nil
        move?.markFrame = nil
        closeGap()
        besidePreview.hide(animated: true)
        blockHandles.hideInsertionMark()
        scroller.stop()
    }

    /// The views on each side of the drop line or bar slide apart, opened again only when the mark moves: the drag
    /// updates many times a second, and the autoscroll each frame.
    private func showGap(at mark: CGRect?, in textView: UITextView) {
        guard let mark else { return closeGap() }
        guard mark != gapMark else { return }
        gapMark = mark
        dropGap.open(at: mark, in: textView, views: blockViews())
    }

    private func closeGap() {
        gapMark = nil
        dropGap.close(animated: true)
    }

    // MARK: Dropping

    /// Moves the embed where it was let go, as one edit Undo takes back; false when that changes nothing.
    @discardableResult
    func dropMove() -> Bool {
        guard let move, let target = move.target, let state = blockHandles.noteState(), state.revision == move.revision else { return false }
        let edit: MarkdownTextEdit? = switch target {
        case .place(let place): EmbedMoveEditing.moving(move.moved, to: place, in: state.source)
        case .beside(let embed, let side): EmbedMoveEditing.placing(move.moved, beside: embed, on: side, in: state.source)
        }
        guard let edit else { return false }
        // The note stays where the embed was let go: the autoscroll stops now rather than when the drop's animation
        // ends, and the edit does not scroll to the cursor, which goes to the line after the embed, below the screen
        // for an embed let go low on it.
        scroller.stop()
        // The views go back at once: the edit lays them out again where the moved lines put them.
        gapMark = nil
        dropGap.close(animated: false)
        if case .place = target { self.move?.landedLine = EmbedMoveEditing.movedLineStart(of: move.moved, after: edit, in: state.source) }
        // The preview of two pictures stays until the dropped picture has settled into its slot (`endMove`).
        guard let textView else {
            blockHandles.performInPlace(edit)
            return true
        }
        let kept = lineKeptStill(for: move.moved, at: target, after: edit, source: state.source, in: textView)
        let offsetBefore = textView.contentOffset
        blockHandles.performInPlace(edit)
        let wanted = kept.flatMap { kept in offset(puttingBack: kept, in: textView) } ?? offsetBefore
        if let markdownView = textView as? MarkdownTextView {
            markdownView.holdContentOffset(wanted, for: Self.holdSeconds)
        } else {
            textView.contentOffset = wanted
        }
        return true
    }

    // MARK: Keeping the note still

    /// How long after a drop the note keeps its scroll offset, while the moved lines are laid out and drawn again.
    private static let holdSeconds: CFTimeInterval = 1

    /// A line kept at its height on the screen across a drop, by where it starts after the edit.
    private struct KeptLine {
        let location: Int
        let heightOnScreen: CGFloat
    }

    /// The line a drop keeps at its height on the screen. Carried down from above the visible text, the embed keeps the
    /// line just above the place it was let go, or, beside a picture, that picture's line, so the text above the drop
    /// line stays and the embed opens its room below it. Carried up from below the visible text, the screen's first
    /// line stays. Nil when the embed was on the screen: every change is then below the screen's first line, and the
    /// scroll offset itself stays.
    private func lineKeptStill(for moved: MovedEmbed, at target: EmbedDropTarget, after edit: MarkdownTextEdit, source: NSString,
                               in textView: UITextView) -> KeptLine? {
        let visible = textView.bounds.inset(by: textView.adjustedContentInset)
        let movedStart = switch moved {
        case .block(let block): block.range.location
        case .calloutLine(let line), .pictureInRow(let line, _): line.location
        }
        // Where the embed was is read from the characters at the screen's top and bottom, which are laid out, rather
        // than by measuring the embed, which lays out all the text before it.
        guard let firstOnScreen = blockHandles.characterOffset(atHeightOf: CGPoint(x: 1, y: visible.minY), in: textView),
              let lastOnScreen = blockHandles.characterOffset(atHeightOf: CGPoint(x: 1, y: visible.maxY), in: textView) else { return nil }
        if movedStart > lastOnScreen {
            // Taking out text below the screen changed TextKit's estimate of the lines not laid out, by a screen or more
            // (1,573 points after a picture carried up past 30 paragraphs on the iPad), and the same scroll offset then
            // showed other text, the end of the note.
            let inserted = switch target {
            case .place(let place): place.location
            case .beside(let embed, _): source.lineRange(for: NSRange(location: embed.location, length: 0)).location
            }
            let line = source.lineRange(for: NSRange(location: min(firstOnScreen, source.length), length: 0)).location
            guard line <= inserted, let height = blockHandles.destinationHeight(line, source: source, in: textView) else { return nil }
            return KeptLine(location: line, heightOnScreen: height - textView.contentOffset.y)
        }
        guard movedStart < firstOnScreen else { return nil }
        let movedLine = EmbedMoveEditing.movedLineStart(of: moved, after: edit, in: source)
        let kept: (before: Int, after: Int)
        switch target {
        case .beside(let embed, _):
            kept = (source.lineRange(for: NSRange(location: embed.location, length: 0)).location, movedLine)
        case .place(let place):
            // The text from the line before the place up to the place comes just before the moved lines.
            guard place.location > 0 else { return nil }
            let lineBefore = source.lineRange(for: NSRange(location: place.location - 1, length: 0)).location
            kept = (lineBefore, movedLine - (place.location - lineBefore))
        }
        guard kept.after >= 0, let height = blockHandles.destinationHeight(kept.before, source: source, in: textView) else { return nil }
        return KeptLine(location: kept.after, heightOnScreen: height - textView.contentOffset.y)
    }

    /// The scroll offset that puts the kept line back at its height, with the move laid out. UIKit keeps the screen's
    /// first line in place itself when text above it is taken out, but it found that line again by its character
    /// offset, which the embed's text taken out moved into another line: the note jumped by a line or more (60 to 190
    /// points with a picture on the iPad).
    private func offset(puttingBack kept: KeptLine, in textView: UITextView) -> CGPoint? {
        textView.layoutIfNeeded()
        guard let state = blockHandles.noteState(),
              let height = blockHandles.destinationHeight(kept.location, source: state.source, in: textView) else { return nil }
        return CGPoint(x: textView.contentOffset.x, y: clamped(height - kept.heightOnScreen, in: textView))
    }

    private func clamped(_ offset: CGFloat, in textView: UITextView) -> CGFloat {
        let lowest = -textView.adjustedContentInset.top
        let highest = max(lowest, textView.contentSize.height + textView.adjustedContentInset.bottom - textView.bounds.height)
        return min(max(offset, lowest), highest)
    }

    func endMove() {
        move = nil
        showLandedEmbed()
        gapMark = nil
        scroller.stop()
        dropGap.reset()
        besidePreview.hide(animated: false)
        blockHandles.hideInsertionMark()
    }

    /// VoiceOver's Move Up or Move Down on the embed `view` draws.
    private func moveByAccessibility(of view: UIView, isDown: Bool) {
        guard let state = blockHandles.noteState(), let moved = movedEmbed(at: CGPoint(x: -1, y: -1), in: view),
              let edit = EmbedMoveEditing.movingPastNeighbour(moved, isDown: isDown, in: blockHandles.currentBlocks(for: state), text: state.source)
        else { return }
        blockHandles.perform(edit)
        UIAccessibility.post(notification: .announcement, argument: isDown ? "Moved down" : "Moved up")
    }

    // MARK: UIDragInteractionDelegate

    func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: any UIDragSession) -> [UIDragItem] {
        guard let view = interaction.view else { return [] }
        let location = session.location(in: view)
        // A long press on a base's map drops New Note Here's pin instead of lifting the embed.
        if RenderedBlockEditSourceMenu.installed(on: view)?.context.takeLongPress?(location) == true { return [] }
        guard beginMove(at: location, in: view) else { return [] }
        session.localContext = self
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: Self.dragTypeIdentifier, visibility: .ownProcess) { completion in
            completion(Data(), nil)
            return nil
        }
        // Let go on a property instead, a picture is linked there and stays where it is.
        if let moved = move?.moved, let state = blockHandles.noteState(), let picture = moved.picture(in: state.source) {
            NotePictureDragItem(target: picture.target, isWiki: picture.isWiki).register(on: provider)
        }
        let item = UIDragItem(itemProvider: provider)
        item.previewProvider = { [weak self, weak view] in
            guard let self, let view else { return nil }
            return self.draggedPreview(of: view)
        }
        return [item]
    }

    /// The longest side of the picture under the finger once the lift turns into a drag: a photo drawn the width of the
    /// note, about 980 points tall on the iPad, would cover the drop line and the text it is moved through.
    static let draggedPreviewLongestSide: CGFloat = 220

    /// The lifted picture, or the embed's whole view, drawn small enough to see where it goes past it, as Photos shrinks
    /// a photo once it is dragged. An embed already that small is drawn at its size: a provider that answers nil does not
    /// keep the lifted preview, it leaves nothing under the finger, as it did for a photo of the phone's grid.
    func draggedPreview(of view: UIView) -> UIDragPreview? {
        Self.draggedPreview(showing: draggedImage(of: view))
    }

    private func draggedImage(of view: UIView) -> UIImage? {
        let lifted = move?.liftedPictureFrame ?? view.bounds
        guard lifted.width > 0, lifted.height > 0 else { return nil }
        let scale = min(Self.draggedPreviewLongestSide / max(lifted.width, lifted.height), 1)
        let size = CGSize(width: (lifted.width * scale).rounded(), height: (lifted.height * scale).rounded())
        // A picture is drawn from its own pixels: the system hides a view it lifts, on the screen only, while it is
        // dragged (on the iPad as soon as the drag begins), so drawing what the screen shows of it drew nothing.
        if move?.liftedPictureFrame != nil { return LiftedPictureImage.image(in: lifted, of: view, size: size) }
        return UIGraphicsImageRenderer(size: size).image { context in
            guard view.alpha < 1 else {
                let drawn = CGRect(x: -lifted.minX * scale, y: -lifted.minY * scale, width: view.bounds.width * scale, height: view.bounds.height * scale)
                view.drawHierarchy(in: drawn, afterScreenUpdates: false)
                return
            }
            // Also hidden behind its copies moved apart (`EmbedDropGap`), as when UIKit asks for the image after the
            // drop place opened: the view is shown for the drawing only.
            let alpha = view.alpha
            view.alpha = 1
            defer { view.alpha = alpha }
            context.cgContext.translateBy(x: -lifted.minX * scale, y: -lifted.minY * scale)
            context.cgContext.scaleBy(x: scale, y: scale)
            view.layer.render(in: context.cgContext)
        }
    }

    private static func draggedPreview(showing image: UIImage?) -> UIDragPreview? {
        guard let image, image.size.width > 0 else { return nil }
        let imageView = UIImageView(image: image)
        imageView.frame = CGRect(origin: .zero, size: image.size)
        let parameters = UIDragPreviewParameters()
        parameters.visiblePath = UIBezierPath(roundedRect: imageView.bounds, cornerRadius: 6)
        return UIDragPreview(view: imageView, parameters: parameters)
    }

    /// A picture is lifted alone, out of its row or callout or without the column beside it; any other embed with its
    /// whole view.
    func dragInteraction(_ interaction: UIDragInteraction, previewForLifting item: UIDragItem, session: any UIDragSession) -> UITargetedDragPreview? {
        guard let view = interaction.view, view.window != nil else { return nil }
        let parameters = UIDragPreviewParameters()
        guard let pictureFrame = move?.liftedPictureFrame else { return UITargetedDragPreview(view: view, parameters: parameters) }
        if let move, case .block = move.moved {
            parameters.visiblePath = UIBezierPath(roundedRect: pictureFrame, cornerRadius: 6)
            return UITargetedDragPreview(view: view, parameters: parameters)
        }
        // One picture of a row or a callout: the system hides the view it lifts while the drag lasts, which here would
        // hide the row's other pictures, the very places the picture can be let go beside. A copy of the picture is
        // lifted instead, and the row stays drawn.
        guard let copy = LiftedPictureImage.liftedView(of: pictureFrame, in: view) else { return nil }
        parameters.visiblePath = UIBezierPath(roundedRect: copy.bounds, cornerRadius: 6)
        let target = UIDragPreviewTarget(container: view, center: CGPoint(x: pictureFrame.midX, y: pictureFrame.midY))
        return UITargetedDragPreview(view: copy, parameters: parameters, target: target)
    }

    func dragInteraction(_ interaction: UIDragInteraction, sessionIsRestrictedToDraggingApplication session: any UIDragSession) -> Bool { true }

    /// Once the lift turns into a drag, the lifted picture, or the whole embed, fades where it was, so the note shows
    /// which one is moving: its view stays drawn while it is dragged.
    func dragInteraction(_ interaction: UIDragInteraction, sessionWillBegin session: any UIDragSession) {
        guard let view = interaction.view, let move else { return }
        dropGap.fadeLifted(at: move.liftedPictureFrame ?? view.bounds, in: view)
    }

    func dragInteraction(_ interaction: UIDragInteraction, sessionAllowsMoveOperation session: any UIDragSession) -> Bool { true }

    /// Over a bar above or below the note, which hides the text view from the drop, the finger keeps the note
    /// scrolling: a finger dragged to the top of the screen ends on the toolbar.
    func dragInteraction(_ interaction: UIDragInteraction, sessionDidMove session: any UIDragSession) {
        guard let move, !move.isOverText, let textView, let window = textView.window else { return }
        let windowPoint = session.location(in: window)
        self.move?.locationInWindow = windowPoint
        scroller.follow(textView.convert(windowPoint, from: nil), in: textView)
    }

    func dragInteraction(_ interaction: UIDragInteraction, session: any UIDragSession, didEndWith operation: UIDropOperation) {
        endMove()
    }

    // MARK: UIDropInteractionDelegate

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: any UIDropSession) -> Bool {
        move != nil && (session.localDragSession?.localContext as AnyObject?) === self
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: any UIDropSession) -> UIDropProposal {
        guard move != nil, let window = textView?.window else { return UIDropProposal(operation: .cancel) }
        updateTarget(atWindowPoint: session.location(in: window))
        return UIDropProposal(operation: move?.target == nil ? .cancel : .move)
    }

    /// The finger left the note's text, for a bar or another view: nothing is dropped there, and the session's moves
    /// keep the note scrolling (`dragInteraction(_:sessionDidMove:)`).
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: any UIDropSession) {
        move?.isOverText = false
        move?.target = nil
        move?.markFrame = nil
        closeGap()
        besidePreview.hide(animated: true)
        blockHandles.hideInsertionMark()
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: any UIDropSession) {
        dropMove()
    }

    /// Where the embed just let go between blocks is drawn now, in the text view: the picture alone, or its whole view.
    func landedPlace() -> (view: UIView, frame: CGRect)? {
        guard let textView, let landedLine = move?.landedLine, let state = blockHandles.noteState() else { return nil }
        textView.layoutIfNeeded()
        for view in blockViews() where !view.isHidden {
            guard let (block, _) = block(under: view), block.kind != .callout,
                  state.source.lineRange(for: NSRange(location: block.range.location, length: 0)).location == landedLine else { continue }
            let liftedPicture = move?.liftedPictureFrame
            guard var drawn = liftedPicture == nil ? view.bounds : pictureFrames(in: view, block: block, source: state.source, count: 1)?.first else {
                return nil
            }
            // A view just made keeps the column's whole width free until its picture is read: the picture is as large as it was.
            let isRead = RenderedBlockEditSourceMenu.installed(on: view)?.context.drawnPictures?.frames.first?.shownImage != nil
            if let liftedPicture, !isRead { drawn.size = liftedPicture.size }
            let frame = textView.convert(drawn, from: view)
            return frame.width > 0 && frame.intersects(textView.bounds) ? (view, frame) : nil
        }
        return nil
    }

    func dropInteraction(_ interaction: UIDropInteraction, item: UIDragItem, willAnimateDropWith animator: any UIDragAnimating) {
        landingView?.alpha = 0
        animator.addCompletion { [weak self] _ in self?.showLandedEmbed() }
    }

    private func showLandedEmbed() {
        landingView?.alpha = 1
        landingView = nil
    }

    /// The lifted embed settles into its new place, or into the slot beside a picture alone on its line. In a row, and
    /// where its new place is not drawn yet, it shrinks into the drop line or the bar it was let go at.
    func dropInteraction(_ interaction: UIDropInteraction, previewForDropping item: UIDragItem,
                         withDefault defaultPreview: UITargetedDragPreview) -> UITargetedDragPreview? {
        guard let textView, let mark = move?.markFrame else { return nil }
        let size = defaultPreview.size
        if size.width > 0, let landed = landedPlace() {
            landingView = landed.view
            let scale = landed.frame.width / size.width
            let place = UIDragPreviewTarget(container: textView, center: CGPoint(x: landed.frame.midX, y: landed.frame.midY),
                                            transform: CGAffineTransform(scaleX: scale, y: scale))
            return defaultPreview.retargetedPreview(with: place)
        }
        let isSlot = mark.width > 20 && mark.height > 20 && size.width > 0 && size.height > 0
        let scale = isSlot ? min(mark.width / size.width, mark.height / size.height) : 0.4
        let target = UIDragPreviewTarget(container: textView, center: CGPoint(x: mark.midX, y: mark.midY),
                                         transform: CGAffineTransform(scaleX: scale, y: scale))
        return defaultPreview.retargetedPreview(with: target)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: any UIDropSession) {
        endMove()
    }
}

/// Scrolls a note's text view once a frame while a lifted embed is held near its edges (`EmbedDragAutoscroll`).
@MainActor
private final class EmbedDragScroller: NSObject {
    private weak var textView: UITextView?
    private var displayLink: CADisplayLink?
    private var speed: CGFloat = 0
    /// Runs after each step, so the place under the still finger is found again.
    var didScroll: () -> Void = {}

    func follow(_ point: CGPoint, in textView: UITextView) {
        self.textView = textView
        let visibleTop = textView.bounds.minY + textView.adjustedContentInset.top
        let visibleBottom = textView.bounds.maxY - textView.adjustedContentInset.bottom
        speed = EmbedDragAutoscroll.speed(distanceFromTop: point.y - visibleTop, distanceFromBottom: visibleBottom - point.y)
        guard speed != 0 else { return stop() }
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
        speed = 0
    }

    @objc private func step(_ link: CADisplayLink) {
        guard let textView, speed != 0 else { return stop() }
        // A late frame scrolls no further than a thirtieth of a second's worth.
        let elapsed = min(link.targetTimestamp - link.timestamp, 1.0 / 30)
        let lowest = -textView.adjustedContentInset.top
        let highest = max(lowest, textView.contentSize.height + textView.adjustedContentInset.bottom - textView.bounds.height)
        let offset = min(max(textView.contentOffset.y + speed * CGFloat(elapsed), lowest), highest)
        guard offset != textView.contentOffset.y else { return }
        textView.contentOffset.y = offset
        didScroll()
    }
}

/// The drag on a rendered block's view, holding the key of the block the view draws, which a view keeps for its life.
final class EmbedDragInteraction: UIDragInteraction {
    let blockKey: LivePreviewBlockKey

    init(delegate: any UIDragInteractionDelegate, blockKey: LivePreviewBlockKey) {
        self.blockKey = blockKey
        super.init(delegate: delegate)
    }
}

extension RenderedBlockEditSourceMenu {
    /// The menu installed on a block's view, which also holds what the view tells about itself.
    static func installed(on view: UIView) -> RenderedBlockEditSourceMenu? {
        view.interactions.lazy.compactMap { interaction in (interaction as? UIContextMenuInteraction)?.delegate as? RenderedBlockEditSourceMenu }.first
    }
}
#endif

/// A rendered block's VoiceOver actions: "Edit Source", as its menu has, and on the iPhone and the iPad, for an embed,
/// Move Up and Move Down, which move it past the block before or after it (`TouchEmbedMoving`,
/// Docs/Embed-moving-todo.md section 1).
struct RenderedBlockAccessibilityActions: ViewModifier {
    let block: LivePreviewBlock
    let menuContext: RenderedBlockMenuContext?
    let revealSource: () -> Void

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .accessibilityAction(named: "Edit Source", revealSource)
            .accessibilityActions {
                if let menuContext, block.kind.isMovedByTouch {
                    Button("Move Up") { menuContext.moveEmbed?(false) }
                    Button("Move Down") { menuContext.moveEmbed?(true) }
                }
            }
        #else
        content.accessibilityAction(named: "Edit Source", revealSource)
        #endif
    }
}

