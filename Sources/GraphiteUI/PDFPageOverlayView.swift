/**
 * File: PDFPageOverlayView.swift
 * ------------------------------
 * Layer: UI
 * Description: What PDFKit places over a PDF page on the iPad: the page's Pencil canvas, drawn at the zoom
 *              over the whole page or the part of it on screen, the writing guides, the pictures of the page's combined
 *              ink groups and the objects over the ink.
 *
 * Authors: Bahey Shalash
 * Version: 0.8
 * Date: 23/12/2026
 */
#if canImport(UIKit)
import UIKit
import GraphiteApple
import GraphiteCore

/// What PDFKit places over a page: the page's canvas, and the writing guides under it.
///
/// PDFKit zooms a page by scaling the view that draws it, overlays included, so a canvas
/// the size of the page drew its ink at the screen's resolution and PDFKit magnified it:
/// zoomed in to write on a slide, the ink was soft and showed the edges of PencilKit's
/// tiles. PencilKit draws its tiles at its own zoom, so the canvas is made
/// `renderingScale` times the part of the page it covers, zoomed by as much, and scaled back
/// down to the page: its ink is drawn at the resolution it is seen at, and its drawing stays
/// in the page's points. It covers the whole page while that fits its bound of pixels, and
/// otherwise the part around what is on screen (`PDFCanvasShownRegion`), scrolled within its
/// drawing to that part, so zoomed far in it is as sharp as at any other zoom (HUNT-320).
/// The writing guides stay at the page's size; they are only a guide.
final class PDFPageOverlayView: UIView {
    let canvas: PDFPageCanvasView
    private let guideView = DrawingPaperView()
    /// The pictures of the page's combined ink groups (`PDFCombinedInkPictures`), under the canvas: a layer's contents,
    /// which Core Animation shows without the main thread drawing anything.
    private let combinedInkView = PDFCombinedInkView()
    /// The page's objects over the ink: text boxes, pictures and shapes (`PDFPageObjectsOverInkView`).
    let objectsOverInkView = PDFPageObjectsOverInkView(frame: .zero)
    /// How many times the page's size the canvas draws at (`renderingScale(forZoom:)`).
    private(set) var renderingScale: CGFloat = 1
    /// The part of the page the canvas covers, in the page's points; null before the first layout.
    private(set) var shownRegion: CGRect = .null
    /// The most pixels the canvas takes (`PDFCanvasShownRegion.maximumCanvasPixelCount`, less
    /// after a memory warning). Only the pages on screen are drawn at the zoom
    /// (`PDFAnnotationCoordinator.updateRenderingScale`).
    var canvasPixelBudget = PDFCanvasShownRegion.maximumCanvasPixelCount {
        didSet { if canvasPixelBudget != oldValue { setNeedsLayout() } }
    }
    /// The view whose bounds are what is on screen: the PDF view; the window without it.
    weak var visibleAreaView: UIView?
    /// Whether a replay shows the page's ink instead of the canvas (`InkReplayPages`): the canvas, and the pictures laid
    /// over it while it is drawn again, are clear. Its ink is not touched.
    var isInkHidden = false {
        didSet {
            guard isInkHidden != oldValue else { return }
            for subview in subviews where showsInk(subview) { subview.alpha = isInkHidden ? 0 : 1 }
        }
    }

    private func showsInk(_ subview: UIView) -> Bool {
        subview !== guideView && subview !== combinedInkView && subview !== objectsOverInkView
    }

    override func didAddSubview(_ subview: UIView) {
        super.didAddSubview(subview)
        if isInkHidden, showsInk(subview) { subview.alpha = 0 }
    }

    /// Whether the canvas's content size was set for a part of the page, to be set back.
    private var hasContentSizeForAPart = false

    /// A change of zoom smaller than this, as a fraction, is not worth drawing the page again.
    static let smallestScaleChange: CGFloat = 0.01

    /// The scale to draw ink at for a PDF view's zoom: the zoom itself, so a pixel of the ink's
    /// tiles is a pixel of the screen and settled ink is as sharp as a line can be, at any zoom;
    /// the memory a page may take bounds the part drawn instead (`PDFCanvasShownRegion`). It
    /// does not depend on the tool in hand: a tool's width is its width in the drawing at any
    /// zoom of the canvas (`Docs/solid/invariants.md`, INK-22).
    static func renderingScale(forZoom zoom: CGFloat) -> CGFloat {
        PDFCanvasShownRegion.renderingScale(forZoom: zoom)
    }

    init(canvas: PDFPageCanvasView) {
        self.canvas = canvas
        super.init(frame: canvas.frame)
        backgroundColor = .clear
        isOpaque = false
        addSubview(guideView)
        addSubview(combinedInkView)
        addSubview(canvas)
        addSubview(objectsOverInkView)
        canvas.placeIn(self)
    }

    required init?(coder: NSCoder) { nil }

    /// Shows the pictures of the page's combined ink groups, over each other, each hidden while `shown` says so (while the
    /// canvas shows that ink).
    func showCombinedInk(_ pictures: [PDFCombinedInkGroup.Picture], shown: [Bool]) {
        combinedInkView.show(pictures, shown: shown)
    }

    /// The pictures shown, which a test asks.
    var shownCombinedInk: [CGImage] { combinedInkView.isHidden ? [] : combinedInkView.shownPictures.map(\.image) }

    /// The layers of the pictures shown, whose place on the page a test asks.
    var shownCombinedInkLayers: [CALayer] {
        combinedInkView.isHidden ? [] : (combinedInkView.layer.sublayers ?? []).filter { pictureLayer in !pictureLayer.isHidden }
    }

    /// Writing guides under the ink, which the page's file never gets.
    var writingGuides: DrawingPaper {
        get { guideView.paper }
        set { guideView.paper = newValue }
    }

    /// Whether the guides show: only while writing, like the canvas over them.
    var showsWritingGuides = true {
        didSet { guideView.alpha = showsWritingGuides ? 1 : 0 }
    }

    /// The scale the canvas is to draw at.
    func setRenderingScale(_ scale: CGFloat) {
        guard abs(scale - renderingScale) / renderingScale >= Self.smallestScaleChange else { return }
        renderingScale = scale
        setNeedsLayout()
    }

    /// Moves the part of the page the canvas covers with what is on screen, once that nears
    /// its edge; nothing changes while the canvas covers the whole page. Returns whether it moved.
    @discardableResult
    func followVisibleArea() -> Bool {
        guard wantedRegion() != shownRegion else { return false }
        setNeedsLayout()
        layoutIfNeeded()
        return true
    }

    private func wantedRegion() -> CGRect {
        let screenScale = window?.screen.scale ?? traitCollection.displayScale
        return PDFCanvasShownRegion.region(pageSize: bounds.size, visibleRegion: visibleRegion, currentRegion: shownRegion.isNull ? nil : shownRegion,
                                           scale: renderingScale, screenScale: screenScale, pixelBudget: canvasPixelBudget)
    }

    /// Whether any of the page is on screen: PDFKit can stop displaying a page's view that it keeps on screen, as it
    /// cycles the views of pages during a zoom.
    var showsAnyOfThePage: Bool {
        guard let visibleRegion else { return false }
        return visibleRegion.intersects(bounds)
    }

    /// What is on screen, in the page's points; nil outside a window.
    private var visibleRegion: CGRect? {
        guard let window else { return nil }
        let areaView = visibleAreaView.flatMap { view in view.window === window ? view : nil } ?? window
        return convert(areaView.bounds, from: areaView)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // The guides and the objects over the ink start at the page's top-left corner, in its points.
        guideView.frame = bounds
        guideView.drawingRegion = bounds
        combinedInkView.frame = bounds
        objectsOverInkView.frame = bounds
        // A box with emoji, a picture or a shape is drawn at the zoom's resolution once the zoom settles.
        objectsOverInkView.screenPixelsPerPagePoint = renderingScale * (window?.screen.scale ?? traitCollection.displayScale)
        let scale = renderingScale
        let region = wantedRegion()
        shownRegion = region
        let canvasBounds = CGRect(x: 0, y: 0, width: region.width * scale, height: region.height * scale)
        let contentOffset = CGPoint(x: region.minX * scale, y: region.minY * scale)
        let changesSize = canvas.bounds.size != canvasBounds.size || canvas.zoomScale != scale
        // PencilKit draws a canvas laid out at a new size, zoom or part of the page again, and showed none of its ink
        // meanwhile, and part of it again as the next stroke began: the ink blinked after a zoom (`CanvasRenderCover`).
        // The picture is of the part the canvas covered until now: after a fast scroll it may not hold what is on screen,
        // whose ink then stayed hidden until the cover expired (HUNT-433), so the part on screen goes with it.
        if changesSize || canvas.contentOffset != contentOffset { canvas.laidOutAgain(showing: visibleRegion?.intersection(bounds)) }
        if changesSize {
            canvas.transform = .identity
            canvas.bounds = canvasBounds
            canvas.minimumZoomScale = min(scale, canvas.zoomScale)
            canvas.maximumZoomScale = max(scale, canvas.zoomScale)
            canvas.zoomScale = scale
            canvas.minimumZoomScale = scale
            canvas.maximumZoomScale = scale
            canvas.contentOffset = .zero
            canvas.transform = CGAffineTransform(scaleX: 1 / scale, y: 1 / scale)
        }
        // A part of the page is the canvas scrolled to it within the page's drawing, as a
        // scrolling canvas is: the drawing keeps the page's points.
        let isWholePage = region.size == bounds.size
        if !isWholePage {
            let pageContentSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
            if canvas.contentSize != pageContentSize { canvas.contentSize = pageContentSize }
            hasContentSizeForAPart = true
        } else if hasContentSizeForAPart {
            canvas.contentSize = canvasBounds.size
            hasContentSizeForAPart = false
        }
        if canvas.contentOffset != contentOffset { canvas.contentOffset = contentOffset }
        canvas.center = CGPoint(x: region.midX, y: region.midY)
    }

    /// Touches outside the canvas are the page's: PDFKit's scrolling and selection.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let touchedView = super.hitTest(point, with: event)
        return touchedView === self ? nil : touchedView
    }
}

/// The pictures of a page's combined ink groups, each a layer filling the page.
///
/// PDFKit turns the overlay with its page, so the overlay is the page before its turn, and a picture is the page as shown,
/// turned already: its layer is turned back by the picture's own turn, or the ink of a page turned by a quarter would lie
/// turned twice and squeezed into the page's other shape.
private final class PDFCombinedInkView: UIView {
    private var pictures: [PDFCombinedInkGroup.Picture] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    func show(_ pictures: [PDFCombinedInkGroup.Picture], shown: [Bool]) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if !pictures.elementsEqual(self.pictures, by: { newPicture, oldPicture in newPicture.image === oldPicture.image }) {
            self.pictures = pictures
            layer.sublayers?.forEach { sublayer in sublayer.removeFromSuperlayer() }
            for picture in pictures {
                let pictureLayer = CALayer()
                pictureLayer.contents = picture.image
                // The picture is the whole page as shown; magnified while a zoom settles, as PDFKit's tiles are.
                pictureLayer.contentsGravity = .resize
                place(pictureLayer, showing: picture)
                layer.addSublayer(pictureLayer)
            }
        }
        for (pictureLayer, isShown) in zip(layer.sublayers ?? [], shown) where pictureLayer.isHidden == isShown { pictureLayer.isHidden = !isShown }
        isHidden = !shown.contains(true)
        CATransaction.commit()
    }

    /// Fills the page with the picture's layer, turned back by the page's turn the picture was drawn with.
    private func place(_ pictureLayer: CALayer, showing picture: PDFCombinedInkGroup.Picture) {
        let isOnItsSide = picture.rotation % 180 != 0
        pictureLayer.bounds = CGRect(origin: .zero, size: isOnItsSide ? CGSize(width: bounds.height, height: bounds.width) : bounds.size)
        pictureLayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
        pictureLayer.setAffineTransform(CGAffineTransform(rotationAngle: -CGFloat(picture.rotation) * .pi / 180))
    }

    /// The pictures whose layers show.
    var shownPictures: [PDFCombinedInkGroup.Picture] {
        zip(pictures, layer.sublayers ?? []).compactMap { picture, pictureLayer in pictureLayer.isHidden ? nil : picture }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (picture, pictureLayer) in zip(pictures, layer.sublayers ?? []) { place(pictureLayer, showing: picture) }
        CATransaction.commit()
    }
}
#endif
