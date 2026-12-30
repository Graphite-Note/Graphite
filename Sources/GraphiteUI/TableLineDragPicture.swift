/**
 * File: TableLineDragPicture.swift
 * --------------------------------
 * Layer: UI
 * Description: A Live Preview table's row or column dragged by its grip: its picture follows the finger or the pointer,
 *              the rows or columns it passes slide aside to make room, and it springs into the gap when let go, as in
 *              Notes' and Numbers' tables.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import SwiftUI

/// Where a table's lines go while one of them is dragged, along the way they are moved: down for rows, across for
/// columns, which in a table that runs from right to left are in order from the right.
struct TableLineArrangement: Equatable {
    struct Line: Equatable {
        let start: CGFloat
        let length: CGFloat
    }

    /// How far each line has moved aside to make room; nothing for the dragged one.
    let offsets: [CGFloat]
    /// Where the dragged line starts once it is in the gap.
    let landing: CGFloat

    init(lines: [Line], dragged: Int, target: Int) {
        var offsets = Array(repeating: CGFloat(0), count: lines.count)
        guard lines.indices.contains(dragged), lines.indices.contains(target), dragged != target else {
            self.offsets = offsets
            landing = lines.indices.contains(dragged) ? lines[dragged].start : 0
            return
        }
        let length = lines[dragged].length
        let goesOn = lines[target].start > lines[dragged].start
        for index in min(dragged, target)...max(dragged, target) where index != dragged {
            offsets[index] = goesOn ? -length : length
        }
        self.offsets = offsets
        landing = goesOn ? lines[target].start + lines[target].length - length : lines[target].start
    }
}

#if canImport(UIKit)
import UIKit
private typealias LineView = UIView
private typealias LineImage = UIImage
private typealias LineImageView = UIImageView
#else
import AppKit
private typealias LineImage = NSImage
private typealias LineImageView = NSImageView
private typealias LineView = TableLineDragFlippedView
#endif

/// The picture of one dragged row or column, over the table's editing layer.
@MainActor
final class TableLineDragPicture {
    /// The view of the editing layer the picture is drawn in, its corner at the table's.
    fileprivate weak var anchor: TableLineDragAnchorView?
    /// The page's colour and the table as pictured, which hide the table while a line of it is dragged.
    private var cover: LineView?
    private var lineViews: [LineView] = []
    private var lines: [TableLineArrangement.Line] = []
    private var dragged = 0
    private var target = 0
    private var isRows = true
    private var tableBounds = CGRect.zero
    #if canImport(UIKit)
    private var haptics: HapticPlayer?
    #endif

    /// How far the dragged line gives past the table's edges.
    private static let edgeGive: Double = 24

    /// The largest table pictured, in square points: about 25 MB at two pixels to the point.
    static let largestPicturedArea: CGFloat = 1_600_000
    /// Neither side of the picture reaches past what a layer can hold.
    static let largestPicturedSide: CGFloat = 4_000

    static func isSmallEnoughToPicture(_ size: CGSize) -> Bool {
        max(size.width, size.height) <= largestPicturedSide && size.width * size.height <= largestPicturedArea
    }

    var isShown: Bool { cover != nil }

    /// Lifts row or column `index` of the table, whose rows or columns are `lineFrames`.
    func lift(_ index: Int, of lineFrames: [CGRect], areRows: Bool, tableBounds: CGRect, pageColor: PlatformColor?) {
        remove()
        guard let anchor, lineFrames.indices.contains(index), let image = Self.picture(of: tableBounds, around: anchor) else { return }
        isRows = areRows
        dragged = index
        target = index
        self.tableBounds = tableBounds
        lines = lineFrames.map { frame in
            areRows ? TableLineArrangement.Line(start: frame.minY, length: frame.height) : TableLineArrangement.Line(start: frame.minX, length: frame.width)
        }
        let build = { [self] in
            let cover = Self.view(frame: tableBounds, color: pageColor ?? Self.systemPageColor)
            anchor.addSubview(cover)
            self.cover = cover
            lineViews = lines.indices.map { line in
                lineView(line, image: image, pageColor: pageColor ?? Self.systemPageColor, isLifted: line == index)
            }
            // The lifted line lies over the others.
            for (line, view) in lineViews.enumerated() where line != index { cover.addSubview(view) }
            cover.addSubview(lineViews[index])
        }
        #if os(macOS)
        // Layer colours are taken in the window's appearance, which Graphite's setting may set apart from the Mac's.
        anchor.effectiveAppearance.performAsCurrentDrawingAppearance(build)
        #else
        build()
        #endif
        #if canImport(UIKit)
        haptics = HapticPlayer(view: anchor, currentSeconds: { CACurrentMediaTime() })
        haptics?.play(.snap, at: CGPoint(x: lineFrames[index].midX, y: lineFrames[index].midY))
        #endif
    }

    /// The finger or the pointer has gone `translation` from where it took the grip.
    func follow(_ translation: CGSize) {
        guard isShown, lineViews.indices.contains(dragged) else { return }
        let line = lines[dragged]
        let tableStart = isRows ? tableBounds.minY : tableBounds.minX
        let tableEnd = isRows ? tableBounds.maxY : tableBounds.maxX
        let position = GestureMotion.rubberBanded(line.start + (isRows ? translation.height : translation.width), lower: tableStart,
                                                  upper: tableEnd - line.length, ceiling: Self.edgeGive)
        lineViews[dragged].frame = frame(ofLineAt: position, length: line.length)
    }

    /// The dragged line would now land at `newTarget`: the others make room.
    func makeRoom(at newTarget: Int) {
        guard isShown, newTarget != target, lines.indices.contains(newTarget) else { return }
        target = newTarget
        let arrangement = TableLineArrangement(lines: lines, dragged: dragged, target: target)
        for (line, view) in lineViews.enumerated() where line != dragged {
            Self.move(view, to: frame(ofLineAt: lines[line].start + arrangement.offsets[line], length: lines[line].length))
        }
        #if canImport(UIKit)
        haptics?.play(.selection, at: CGPoint(x: lineViews[dragged].frame.midX, y: lineViews[dragged].frame.midY))
        #endif
    }

    /// Let go: the line springs into the gap, or back where nothing moved, and the table shows again.
    func drop() { land(at: target) }

    /// A drag taken away: the line goes back.
    func putBack() {
        makeRoom(at: dragged)
        land(at: dragged)
    }

    private func land(at place: Int) {
        guard let cover, lineViews.indices.contains(dragged) else { return }
        let landing = TableLineArrangement(lines: lines, dragged: dragged, target: place).landing
        let view = lineViews[dragged]
        // This drag is over; the next one starts its own picture while this one still lands.
        self.cover = nil
        lineViews = []
        Self.move(view, to: frame(ofLineAt: landing, length: lines[dragged].length), thenRemoving: cover)
    }

    func remove() {
        cover?.removeFromSuperview()
        cover = nil
        lineViews = []
    }

    /// A line's frame in the cover, from where it starts in the table.
    private func frame(ofLineAt start: CGFloat, length: CGFloat) -> CGRect {
        isRows ? CGRect(x: 0, y: start - tableBounds.minY, width: tableBounds.width, height: length)
               : CGRect(x: start - tableBounds.minX, y: 0, width: length, height: tableBounds.height)
    }

    /// One row or column of the pictured table; the lifted one casts a shadow.
    private func lineView(_ line: Int, image: LineImage, pageColor: PlatformColor, isLifted: Bool) -> LineView {
        let frame = self.frame(ofLineAt: lines[line].start, length: lines[line].length)
        let view = Self.view(frame: frame, color: pageColor)
        let clip = Self.view(frame: CGRect(origin: .zero, size: frame.size), color: pageColor)
        clip.clipsToBounds = true
        let imageView = LineImageView(frame: CGRect(origin: CGPoint(x: -frame.minX, y: -frame.minY), size: tableBounds.size))
        imageView.image = image
        clip.addSubview(imageView)
        view.addSubview(clip)
        if isLifted {
            #if canImport(UIKit)
            view.layer.shadowOpacity = 0.25
            view.layer.shadowRadius = 8
            view.layer.shadowOffset = CGSize(width: 0, height: 3)
            #else
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
            shadow.shadowBlurRadius = 8
            view.shadow = shadow
            #endif
        }
        return view
    }

    private static var systemPageColor: PlatformColor {
        #if canImport(UIKit)
        .systemBackground
        #else
        .textBackgroundColor
        #endif
    }

    private static func view(frame: CGRect, color: PlatformColor) -> LineView {
        let view = LineView(frame: frame)
        #if canImport(UIKit)
        view.backgroundColor = color
        view.isUserInteractionEnabled = false
        #else
        view.wantsLayer = true
        view.layer?.backgroundColor = color.cgColor
        #endif
        return view
    }

    /// Springs `view` to `frame`; `finished` leaves the screen once it is there.
    private static func move(_ view: LineView, to frame: CGRect, thenRemoving finished: LineView? = nil) {
        #if canImport(UIKit)
        GraphiteMotion.animate(GraphiteMotion.animation(for: .control), changes: { view.frame = frame },
                               completion: { finished?.removeFromSuperview() })
        #else
        guard !GraphiteMotion.isReduced else {
            view.frame = frame
            finished?.removeFromSuperview()
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.15
            view.animator().frame = frame
        }, completionHandler: { Task { @MainActor in finished?.removeFromSuperview() } })
        #endif
    }

    /// The table as it is drawn, `tableBounds` of the editing layer, taken from the rendered block's view: the layer
    /// is over the table and doesn't draw it.
    private static func picture(of tableBounds: CGRect, around anchor: TableLineDragAnchorView) -> LineImage? {
        guard !tableBounds.isEmpty, isSmallEnoughToPicture(tableBounds.size) else { return nil }
        #if canImport(UIKit)
        var block: UIView = anchor
        while let parent = block.superview, !(parent is UITextView), !(parent is UIWindow) { block = parent }
        let frame = anchor.convert(tableBounds, to: block)
        return UIGraphicsImageRenderer(size: frame.size).image { _ in
            block.drawHierarchy(in: CGRect(x: -frame.minX, y: -frame.minY, width: block.bounds.width, height: block.bounds.height),
                                afterScreenUpdates: false)
        }
        #else
        var block: NSView = anchor
        while let parent = block.superview, !(parent is NSTextView) { block = parent }
        let frame = anchor.convert(tableBounds, to: block)
        guard let representation = block.bitmapImageRepForCachingDisplay(in: frame) else { return nil }
        block.cacheDisplay(in: frame, to: representation)
        let image = NSImage(size: frame.size)
        image.addRepresentation(representation)
        return image
        #endif
    }
}

/// Puts the picture's view in the editing layer, its corner at the table's.
struct TableLineDragAnchor {
    let picture: TableLineDragPicture
}

#if canImport(UIKit)
final class TableLineDragAnchorView: UIView {}

extension TableLineDragAnchor: UIViewRepresentable {
    func makeUIView(context: Context) -> TableLineDragAnchorView {
        let view = TableLineDragAnchorView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: TableLineDragAnchorView, context: Context) { picture.anchor = view }
}
#else
/// Top left origin, as the table's coordinates have it.
class TableLineDragFlippedView: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class TableLineDragAnchorView: TableLineDragFlippedView {}

extension TableLineDragAnchor: NSViewRepresentable {
    func makeNSView(context: Context) -> TableLineDragAnchorView { TableLineDragAnchorView() }

    func updateNSView(_ view: TableLineDragAnchorView, context: Context) { picture.anchor = view }
}
#endif
