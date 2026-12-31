/**
 * File: GuideVideoMacRecorder.swift
 * ---------------------------------
 * Layer: Tests
 * Description: Pictures of Graphite's window on the Mac for the Guide's videos, drawn by the window's own views inside the
 *              app, so nothing reads the screen and no permission is needed: the window with its toolbar on a plain
 *              ground, with its sheets and popovers, and a picture after each change while a scene plays.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
import ImageIO
import PDFKit
import UniformTypeIdentifiers
@testable import GraphiteUI

/// Draws the window as `cacheDisplay` gives it, two pixels a point. The window itself can be transparent on the screen.
@MainActor
final class GuideVideoMacPicture {
    /// The ground seen around the window, in points: enough for its shadow.
    static let ground: CGFloat = 16
    private static let scale: CGFloat = 2
    private static let groundColor = CGColor(srgbRed: 0.87, green: 0.89, blue: 0.93, alpha: 1)
    /// The corners of a window with a toolbar, and of a sheet or a popover, as macOS 27 rounds them.
    private static let windowCornerRadius: CGFloat = 20, panelCornerRadius: CGFloat = 14

    private let window: NSWindow
    private let workspace: WorkspaceModel
    private let frameSize: NSSize
    private let context: CGContext
    private let space: CGColorSpace
    /// The pictures views draw into, kept for each size, as each holds 14 MB.
    private var representations: [String: NSBitmapImageRep] = [:]

    /// PDF pages as drawn, by the page, its size and its marks.
    private var pageImages: [String: CGImage] = [:]

    init(window: NSWindow, workspace: WorkspaceModel) throws {
        self.window = window
        self.workspace = workspace
        frameSize = window.frame.size
        space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let size = Self.stageSize(of: window)
        context = try XCTUnwrap(CGContext(data: nil, width: Int(size.width * Self.scale), height: Int(size.height * Self.scale), bitsPerComponent: 8,
                                          bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
        context.scaleBy(x: Self.scale, y: Self.scale)
    }

    static func stageSize(of window: NSWindow) -> CGSize {
        CGSize(width: window.frame.width + 2 * ground, height: window.frame.height + 2 * ground)
    }

    /// The bytes of the picture drawn last, to tell whether the next one differs.
    var bytes: UnsafeRawBufferPointer { UnsafeRawBufferPointer(start: context.data, count: context.bytesPerRow * context.height) }

    func draw() {
        removeLeftToolbarItems()
        // The window grew wider than the picture once as the inspector came into it.
        if window.frame.size != frameSize { window.setFrame(NSRect(origin: window.frame.origin, size: frameSize), display: true) }
        context.setFillColor(Self.groundColor)
        context.fill(CGRect(origin: .zero, size: Self.stageSize(of: window)))
        draw(window, cornerRadius: Self.windowCornerRadius)
        for panel in panels() { draw(panel, cornerRadius: Self.panelCornerRadius) }
    }

    /// In this unseen window the toolbar of the vault just left stays beside the new one's (seen 2026-12-31): the older of two
    /// items of one name goes, so that the clip shows the toolbar as the app opens a vault with.
    private func removeLeftToolbarItems() {
        guard let toolbar = window.toolbar else { return }
        for index in toolbar.items.indices.reversed() {
            let item = toolbar.items[index]
            guard item.view != nil, toolbar.items[(index + 1)...].contains(where: { later in later.view != nil && later.label == item.label }) else { continue }
            toolbar.removeItem(at: index)
        }
    }

    func image() -> CGImage? { context.makeImage() }

    /// The window's sheets, popovers and lists of suggestions, back to front.
    func panels() -> [NSWindow] {
        NSApp.orderedWindows.reversed().filter { panel in panel !== window && panel.isVisible && belongs(panel) }
    }

    private func belongs(_ panel: NSWindow) -> Bool {
        var current: NSWindow? = panel
        while let shown = current {
            if shown === window { return true }
            current = shown.sheetParent ?? shown.parent
        }
        return false
    }

    private func draw(_ shown: NSWindow, cornerRadius: CGFloat) {
        guard let content = shown.contentView, let frameView = content.superview, let representation = representation(for: frameView) else { return }
        if let bytes = representation.bitmapData { memset(bytes, 0, representation.bytesPerRow * representation.pixelsHigh) }
        shown.displayIfNeeded()
        var backgroundColor = CGColor(gray: 1, alpha: 1)
        shown.effectiveAppearance.performAsCurrentDrawingAppearance {
            // The pages are drawn below, and drawing them here as well took most of a picture's time. A text box being typed in
            // would lose the keyboard as its pages hide.
            let pages = ReleaseVaultViews.descendants(of: frameView, ofType: PDFView.self).compactMap(\.documentView).filter { document in
                !document.isHidden && ReleaseVaultViews.descendants(of: document, ofType: NSTextView.self).isEmpty
            }
            for document in pages { document.isHidden = true }
            frameView.cacheDisplay(in: frameView.bounds, to: representation)
            for document in pages { document.isHidden = false }
            backgroundColor = shown.isOpaque ? shown.backgroundColor.cgColor : NSColor.windowBackgroundColor.cgColor
        }
        guard let drawn = representation.cgImage else { return }
        let area = CGRect(x: shown.frame.minX - window.frame.minX + Self.ground, y: shown.frame.minY - window.frame.minY + Self.ground,
                          width: frameView.bounds.width, height: frameView.bounds.height)
        let outline = CGPath(roundedRect: area, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -3), blur: 14, color: CGColor(gray: 0, alpha: 0.35))
        context.setFillColor(backgroundColor)
        context.addPath(outline)
        context.fillPath()
        context.restoreGState()
        context.saveGState()
        context.addPath(outline)
        context.clip()
        context.draw(drawn, in: area)
        context.translateBy(x: area.minX, y: area.minY)
        shown.effectiveAppearance.performAsCurrentDrawingAppearance { drawPDFPages(in: frameView) }
        context.scaleBy(x: 1, y: frameView.isFlipped ? -1 : 1)
        if frameView.isFlipped { context.translateBy(x: 0, y: -area.height) }
        shown.effectiveAppearance.performAsCurrentDrawingAppearance {
            drawSelectedRows(in: frameView, on: backgroundColor, asIn: representation)
            drawSidebarButton(of: shown, in: frameView)
            drawNewNoteButton(of: shown, in: frameView, asIn: representation)
            if shown === window {
                drawVaultsNameBar(in: frameView, on: backgroundColor)
                drawInspectorIcons(in: frameView)
            }
        }
        context.restoreGState()
    }

    /// PDFKit draws pages in layers of its own, which a view's own drawing leaves blank (`ReleaseVaultWindow.drawPDFPages`). A
    /// page is drawn once for each state of its marks, as drawing it takes longer than the rest of the window; what is selected
    /// and a text box being typed in are drawn over it.
    private func drawPDFPages(in frameView: NSView) {
        for pdfView in ReleaseVaultViews.descendants(of: frameView, ofType: PDFView.self) where ReleaseVaultViews.isShown(pdfView) {
            context.saveGState()
            context.clip(to: ReleaseVaultWindow.shownArea(of: pdfView, in: frameView))
            for page in pdfView.visiblePages {
                let pageBox = page.bounds(for: pdfView.displayBox)
                let pageArea = pdfView.convert(pdfView.convert(pageBox, from: page), to: frameView)
                if let drawn = drawnPage(page, box: pdfView.displayBox, size: pageArea.size) { context.draw(drawn, in: pageArea) }
                guard let selection = pdfView.currentSelection, selection.pages.contains(page) else { continue }
                context.setBlendMode(.multiply)
                context.setFillColor(NSColor.selectedTextBackgroundColor.cgColor)
                for line in selection.selectionsByLine() where line.pages.contains(page) {
                    context.fill(pdfView.convert(pdfView.convert(line.bounds(for: page), from: page), to: frameView))
                }
                context.setBlendMode(.normal)
            }
            for editor in ReleaseVaultViews.descendants(of: pdfView, ofType: NSTextView.self) where ReleaseVaultViews.isShown(editor) {
                guard let editorRepresentation = representation(for: editor) else { continue }
                if let bytes = editorRepresentation.bitmapData { memset(bytes, 0, editorRepresentation.bytesPerRow * editorRepresentation.pixelsHigh) }
                editor.cacheDisplay(in: editor.bounds, to: editorRepresentation)
                if let drawn = editorRepresentation.cgImage { context.draw(drawn, in: frameArea(of: editor.bounds, in: editor, of: frameView)) }
            }
            context.restoreGState()
        }
    }

    private func drawnPage(_ page: PDFPage, box: PDFDisplayBox, size: CGSize) -> CGImage? {
        let marks = page.annotations.map { mark in "\(mark.type ?? "") \(mark.bounds) \(mark.contents ?? "") \(mark.shouldDisplay)" }
        let state = "\(ObjectIdentifier(page)) \(size) \(marks)"
        if let kept = pageImages[state] { return kept }
        let pageBox = page.bounds(for: box)
        guard let pageContext = CGContext(data: nil, width: Int(size.width * Self.scale), height: Int(size.height * Self.scale), bitsPerComponent: 8,
                                          bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        pageContext.setFillColor(CGColor(gray: 1, alpha: 1))
        pageContext.fill(CGRect(x: 0, y: 0, width: pageContext.width, height: pageContext.height))
        pageContext.scaleBy(x: CGFloat(pageContext.width) / pageBox.width, y: CGFloat(pageContext.height) / pageBox.height)
        pageContext.translateBy(x: -pageBox.minX, y: -pageBox.minY)
        page.draw(with: box, to: pageContext)
        pageImages[state] = pageContext.makeImage()
        return pageImages[state]
    }

    /// The bar with the vault's name stands on glass at the foot of the sidebar. A view's own drawing leaves glass out, so the
    /// rows of a panel that go on under it would show: the bar is drawn again without them.
    private func drawVaultsNameBar(in frameView: NSView, on backgroundColor: CGColor) {
        for panel in ReleaseVaultViews.descendants(of: frameView, ofType: NSScrollView.self) where ReleaseVaultViews.isShown(panel) {
            guard let glass = panel.subviews.first(where: { view in
                "\(type(of: view))" == "BackdropView" && view.bounds.height > 1 && view.convert(view.bounds, to: nil).minY < 1
            }) else { continue }
            let area = frameArea(of: glass.bounds, in: glass, of: frameView)
            guard area.minX < 1, area.width < window.frame.width / 2, let bar = representation(ofSize: area.size) else { continue }
            if let bytes = bar.bitmapData { memset(bytes, 0, bar.bytesPerRow * bar.pixelsHigh) }
            panel.isHidden = true
            frameView.cacheDisplay(in: area, to: bar)
            panel.isHidden = false
            context.setFillColor(backgroundColor)
            context.fill(area)
            if let drawn = bar.cgImage { context.draw(drawn, in: area) }
        }
    }

    /// The row of the open file while its list has not the keyboard: a material of the window server's, black in a view's own
    /// drawing. It is drawn again in the colour that material has, with the row's cell on it.
    private func drawSelectedRows(in frameView: NSView, on backgroundColor: CGColor, asIn drawnWindow: NSBitmapImageRep) {
        for row in ReleaseVaultViews.descendants(of: frameView, ofType: NSTableRowView.self)
        where row.isSelected && !row.isEmphasized && ReleaseVaultViews.isShown(row) {
            guard let list = row.superview, let cell = row.view(atColumn: 0) as? NSView, let cellRepresentation = representation(for: cell) else { continue }
            if let bytes = cellRepresentation.bitmapData { memset(bytes, 0, cellRepresentation.bytesPerRow * cellRepresentation.pixelsHigh) }
            cell.cacheDisplay(in: cell.bounds, to: cellRepresentation)
            // A palette in front dims the window: the row is dimmed as the list beside it is.
            let rowArea = frameArea(of: row.bounds, in: row, of: frameView)
            let distanceFromTop = frameView.isFlipped ? rowArea.midY : frameView.bounds.height - rowArea.midY
            let margin = drawnWindow.colorAt(x: Int((rowArea.minX + 4) * Self.scale), y: Int(distanceFromTop * Self.scale))
            context.saveGState()
            context.clip(to: frameArea(of: list.visibleRect, in: list, of: frameView))
            context.setFillColor(backgroundColor)
            context.fill(rowArea)
            context.setFillColor(NSColor.unemphasizedSelectedContentBackgroundColor.cgColor)
            context.addPath(CGPath(roundedRect: frameArea(of: row.bounds.insetBy(dx: 10, dy: 0), in: row, of: frameView), cornerWidth: 7, cornerHeight: 7, transform: nil))
            context.fillPath()
            let cellArea = frameArea(of: cell.bounds, in: cell, of: frameView)
            if let drawn = cellRepresentation.cgImage { drawUpright(drawn, in: cellArea, isFlipped: frameView.isFlipped) }
            if let shade = margin.flatMap(Self.shade), shade > 0.02 {
                context.setFillColor(CGColor(gray: 0, alpha: shade))
                context.fill(rowArea)
            }
            context.restoreGState()
        }
    }

    /// The button that hides the file list, whose symbol stands on glass and is white in a view's own drawing.
    private func drawSidebarButton(of shown: NSWindow, in frameView: NSView) {
        guard let button = shown.toolbar?.items.first(where: { item in item.label.hasSuffix("Sidebar") })?.view, button.window === shown,
              let symbol = NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: nil)?
              .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 15, weight: .medium).applying(.init(paletteColors: [shown.attachedSheet == nil ? .labelColor : .tertiaryLabelColor]))) else { return }
        let area = frameArea(of: button.bounds, in: button, of: frameView)
        var symbolArea = CGRect(x: area.midX - symbol.size.width / 2, y: area.midY - symbol.size.height / 2, width: symbol.size.width, height: symbol.size.height)
        guard let drawn = symbol.cgImage(forProposedRect: &symbolArea, context: NSGraphicsContext(cgContext: context, flipped: false), hints: nil) else { return }
        drawUpright(drawn, in: symbolArea, isFlipped: frameView.isFlipped)
    }

    /// New Note's pencil and the arrow of its menu are now and then white as well: they are drawn only when nothing dark is there.
    private func drawNewNoteButton(of shown: NSWindow, in frameView: NSView, asIn drawnWindow: NSBitmapImageRep) {
        guard let button = shown.toolbar?.items.last(where: { item in item.label == "New Note" && item.view?.window === shown })?.view else { return }
        let area = frameArea(of: button.bounds, in: button, of: frameView)
        let row = Int((frameView.isFlipped ? area.midY : frameView.bounds.height - area.midY) * Self.scale)
        let isDrawn = stride(from: Int((area.minX + 12) * Self.scale), to: Int((area.minX + 30) * Self.scale), by: 1).contains { column in
            guard let color = drawnWindow.colorAt(x: column, y: row)?.usingColorSpace(.sRGB) else { return false }
            return color.alphaComponent > 0.5 && color.greenComponent < 0.75
        }
        guard !isDrawn else { return }
        let color: NSColor = shown.attachedSheet == nil ? .labelColor : .tertiaryLabelColor
        for (name, size, place) in [("square.and.pencil", 15.0, 21.0), ("chevron.down", 10.0, area.width - 20)] {
            guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: size, weight: .medium).applying(.init(paletteColors: [color]))) else { continue }
            var symbolArea = CGRect(x: area.minX + place - symbol.size.width / 2, y: area.midY - symbol.size.height / 2, width: symbol.size.width, height: symbol.size.height)
            guard let drawn = symbol.cgImage(forProposedRect: &symbolArea, context: NSGraphicsContext(cgContext: context, flipped: false), hints: nil) else { continue }
            drawUpright(drawn, in: symbolArea, isFlipped: frameView.isFlipped)
        }
        context.setFillColor(NSColor.separatorColor.cgColor)
        context.fill(CGRect(x: area.minX + 37, y: area.midY - 9, width: 1, height: 18))
    }

    /// The icons over the inspector (`SidebarNavigatorBar`) but the chosen one stand on glass too, and are white as well.
    private func drawInspectorIcons(in frameView: NSView) {
        guard window.attachedSheet == nil, let inspector = ReleaseVaultViews.descendants(of: frameView, ofType: NSSplitView.self).lazy.filter(ReleaseVaultViews.isShown)
            .compactMap({ split in split.subviews.last { side in !side.isHidden && side.frame.width > 200 && side.convert(side.bounds, to: nil).minX > self.window.frame.width / 2 } })
            .first else { return }
        let panels = NoteLinksInspector.InspectorPanel.allCases.filter { panel in workspace.preferences.isEnabled(panel.plugin) }
        let side = frameArea(of: inspector.bounds, in: inspector, of: frameView)
        let inset = SidebarNavigatorBarLayout.horizontalInset, step = (side.width - 2 * inset) / CGFloat(max(panels.count, 1))
        let toolbarHeight = window.frame.height - window.contentLayoutRect.height, fromTop = toolbarHeight + SidebarNavigatorBarLayout.rowHeight / 2
        let configuration = NSImage.SymbolConfiguration(pointSize: SidebarNavigatorBarLayout.iconPointSize, weight: .regular).applying(.init(paletteColors: [.secondaryLabelColor]))
        for (index, panel) in panels.enumerated() where panel != workspace.sidePanels.inspectorPanel {
            guard let symbol = NSImage(systemSymbolName: panel.plugin.systemImage, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) else { continue }
            let center = CGPoint(x: side.minX + inset + step * (CGFloat(index) + 0.5), y: frameView.isFlipped ? fromTop : frameView.bounds.height - fromTop)
            var area = CGRect(x: center.x - symbol.size.width / 2, y: center.y - symbol.size.height / 2, width: symbol.size.width, height: symbol.size.height)
            guard let drawn = symbol.cgImage(forProposedRect: &area, context: NSGraphicsContext(cgContext: context, flipped: false), hints: nil) else { continue }
            drawUpright(drawn, in: area, isFlipped: frameView.isFlipped)
        }
    }

    /// How dark a palette has made the sidebar's margin, which is clear where nothing lies over it, or nearly white.
    private static func shade(of margin: NSColor) -> CGFloat? {
        guard let color = margin.usingColorSpace(.sRGB) else { return nil }
        return color.alphaComponent * (1 - color.greenComponent)
    }

    private func frameArea(of area: CGRect, in view: NSView, of frameView: NSView) -> CGRect { view.convert(area, to: frameView) }

    private func drawUpright(_ drawn: CGImage, in area: CGRect, isFlipped: Bool) {
        context.saveGState()
        if isFlipped {
            context.translateBy(x: 0, y: 2 * area.midY)
            context.scaleBy(x: 1, y: -1)
        }
        context.draw(drawn, in: area)
        context.restoreGState()
    }

    private func representation(for view: NSView) -> NSBitmapImageRep? { representation(ofSize: view.bounds.size) }

    private func representation(ofSize size: CGSize) -> NSBitmapImageRep? {
        let name = "\(Int(size.width))x\(Int(size.height))"
        if let kept = representations[name] { return kept }
        guard size.width >= 1, size.height >= 1,
              let made = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * Self.scale), pixelsHigh: Int(size.height * Self.scale),
                                          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                          bytesPerRow: 0, bitsPerPixel: 0)?.retagging(with: .sRGB) else { return nil }
        made.size = size
        representations[name] = made
        return made
    }

    static func write(_ image: CGImage, to location: URL) {
        guard let destination = CGImageDestinationCreateWithURL(location as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
    }
}

/// Writes a picture of the window after each change into a folder, and `frames.txt`, which tells ffmpeg how long each
/// stays (its concat list), for `scripts/record-guide-videos-mac.sh`.
@MainActor
final class GuideVideoMacRecorder {
    /// Pictures are taken no more often than this. Drawing one takes the main thread, so the app gets as long again.
    private static let shortestInterval = 1.0 / 20

    private let picture: GuideVideoMacPicture
    private let folder: URL
    private let times: GuideVideoTimes
    private var timer: Timer?
    private var frameSeconds: [Double] = []
    private var drawingSeconds: [Double] = []
    private var previousBytes = Data()
    private let writing = OperationQueue()

    init(picture: GuideVideoMacPicture, folder: URL, times: GuideVideoTimes) {
        self.picture = picture
        self.folder = folder
        self.times = times
        writing.maxConcurrentOperationCount = 6
    }

    func start() {
        takePicture()
        schedule(after: Self.shortestInterval)
    }

    /// The pictures' count and how long the slowest and the middle one took to draw, in milliseconds.
    func stop() throws -> String {
        timer?.invalidate()
        takePicture()
        let end = times.seconds
        writing.waitUntilAllOperationsAreFinished()
        var lines = ["ffconcat version 1.0"]
        for (index, second) in frameSeconds.enumerated() {
            let next = frameSeconds.indices.contains(index + 1) ? frameSeconds[index + 1] : max(end, second + 0.1)
            // Without a frame rate of its own ffmpeg rounds a picture's time to 1/25 of a second.
            lines += ["file '\(Self.name(of: index))'", "option framerate 1000", String(format: "duration %.4f", next - second)]
        }
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: folder.appendingPathComponent("frames.txt"))
        let sorted = drawingSeconds.sorted()
        return "\(frameSeconds.count) pictures of \(drawingSeconds.count) drawn, \(Int(sorted[sorted.count / 2] * 1_000)) ms in the middle, "
            + "\(Int((sorted.last ?? 0) * 1_000)) ms at most"
    }

    private static func name(of index: Int) -> String { String(format: "frame-%05d.png", index) }

    /// A timer in the common modes goes on while a press is tracked, when no task of the main actor runs.
    private func schedule(after seconds: Double) {
        let next = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let taken = self.takePicture()
                self.schedule(after: max(Self.shortestInterval - taken, taken * 0.6, 0.01))
            }
        }
        timer = next
        RunLoop.main.add(next, forMode: .common)
    }

    @discardableResult
    private func takePicture() -> Double {
        let second = times.seconds
        autoreleasepool {
            picture.draw()
            let bytes = picture.bytes
            let isSame = previousBytes.count == bytes.count && previousBytes.withUnsafeBytes { previous in
                memcmp(previous.baseAddress, bytes.baseAddress, bytes.count) == 0
            }
            if !isSame, let image = picture.image() {
                previousBytes = Data(bytes)
                let location = folder.appendingPathComponent(Self.name(of: frameSeconds.count))
                frameSeconds.append(second)
                writing.addOperation { GuideVideoMacPicture.write(image, to: location) }
            }
        }
        let taken = times.seconds - second
        drawingSeconds.append(taken)
        return taken
    }
}
#endif
