/**
 * File: PDFTapeInteraction.swift
 * ------------------------------
 * Layer: UI
 * Description: Tape on the iPad and the iPhone: the Tape tool's drags lay strips on a page, a tap with a finger or the
 *              pointer while the PDF is read uncovers a strip and covers it again, and the More menu's item that takes up
 *              the tool.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if canImport(UIKit)
import SwiftUI
import UIKit
import PDFKit
import GraphiteCore
import GraphiteApple

/// The tape of one PDF view. The Tape tool (`PencilToolKind.tape`, `PaletteInkSelection.Tool.tape`) turns the canvas's
/// drawing off and hands its drags here (`HistoryCanvasView.tapeDragged`): each lays one strip, one step of the PDF's
/// history, and the tool stays for the next. While the PDF is read a tap on a strip uncovers it or covers it again. While
/// it is written on, a tap with a finger selects the strip as any shape, whose menu has the same (`PDFShapeMenu`), and a
/// tap with the tool itself uncovers and covers.
@MainActor
final class PDFTapeInteraction: NSObject, UIGestureRecognizerDelegate {
    private let session: PDFSession
    private weak var pdfView: PDFView?
    /// Whether the PDF is written on now.
    private let isWriting: () -> Bool
    private(set) var tapRecognizer: UITapGestureRecognizer?
    /// Where the colour of the next strip is kept; a test gives its own.
    var preferences: UserDefaults = .standard

    /// The strip a drag is laying, shown over the page until the touch lifts.
    private var laying: (page: PDFPage, start: CGPoint, strip: PDFShape?)?
    private let stripLayer = CAShapeLayer()

    init(session: PDFSession, pdfView: PDFView, isWriting: @escaping () -> Bool) {
        self.session = session
        self.pdfView = pdfView
        self.isWriting = isWriting
        super.init()
        let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        recognizer.allowedTouchTypes = [UITouch.TouchType.direct, .indirectPointer].map { touchType in NSNumber(value: touchType.rawValue) }
        recognizer.delegate = self
        pdfView.addGestureRecognizer(recognizer)
        tapRecognizer = recognizer
    }

    func stop() {
        endLaying()
        if let tapRecognizer { tapRecognizer.view?.removeGestureRecognizer(tapRecognizer) }
        tapRecognizer = nil
    }

    // MARK: Uncovering

    /// The strip under a point of the PDF view.
    func tape(at viewPoint: CGPoint) -> (annotation: PDFAnnotation, page: PDFPage)? {
        guard let pdfView, let page = pdfView.page(for: viewPoint, nearest: false) else { return nil }
        return session.tapeAnnotation(at: pdfView.convert(viewPoint, to: page), on: page).map { annotation in (annotation, page) }
    }

    /// Uncovers the strip under a point of the view, or covers it again; says whether there was one.
    @discardableResult
    func toggleTape(at viewPoint: CGPoint) -> Bool {
        guard let found = tape(at: viewPoint) else { return false }
        session.toggleTape(found.annotation, on: found.page)
        return true
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard let pdfView, recognizer.state == .ended else { return }
        toggleTape(at: recognizer.location(in: pdfView))
    }

    /// Only a touch on tape while reading: every other touch leaves the page's recognizers waiting for nothing.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let pdfView else { return false }
        return !isWriting() && tape(at: touch.location(in: pdfView)) != nil
    }

    /// A tap on tape is the tape's alone: PDFKit's own taps, which would follow a link the strip hides, wait for it to fail.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        otherGestureRecognizer is UITapGestureRecognizer
    }

    // MARK: Laying

    /// A drag or a tap of the Tape tool on a page's canvas, in the window's points.
    func handle(_ dragEvent: TextHighlighterDrag) {
        guard let pdfView else { return }
        switch dragEvent {
        case .tapped(let windowPoint):
            toggleTape(at: pdfView.convert(windowPoint, from: nil))
        case .began(let startPoint, let currentPoint):
            let viewPoint = pdfView.convert(startPoint, from: nil)
            guard let page = pdfView.page(for: viewPoint, nearest: false) else { return }
            laying = (page, pdfView.convert(viewPoint, to: page), nil)
            moveStrip(toWindowPoint: currentPoint)
        case .moved(let windowPoint):
            moveStrip(toWindowPoint: windowPoint)
        case .lifted:
            layStrip()
        case .cancelled:
            endLaying()
        }
    }

    /// The strip under way, for tests.
    var stripUnderWay: PDFShape? { laying?.strip }

    private func moveStrip(toWindowPoint windowPoint: CGPoint) {
        guard let pdfView, let laying else { return }
        // A drag that leaves the page ends at its edge: past it the strip would be cut.
        let pageBox = laying.page.bounds(for: .cropBox)
        let dragged = pdfView.convert(pdfView.convert(windowPoint, from: nil), to: laying.page)
        let end = CGPoint(x: min(max(dragged.x, pageBox.minX), pageBox.maxX), y: min(max(dragged.y, pageBox.minY), pageBox.maxY))
        let strip = PDFShape.tape(from: laying.start, to: end, color: PDFTapeColorChoice.stored(in: preferences))
        self.laying?.strip = strip
        showStrip(strip, on: laying.page, in: pdfView)
    }

    private func showStrip(_ strip: PDFShape, on page: PDFPage, in pdfView: PDFView) {
        if stripLayer.superlayer == nil { pdfView.layer.addSublayer(stripLayer) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stripLayer.path = CGPath(rect: pdfView.convert(strip.boxRectangle, from: page), transform: nil)
        stripLayer.fillColor = strip.tapeColor.platformColor.cgColor
        CATransaction.commit()
    }

    private func layStrip() {
        guard let laying else { return }
        endLaying()
        guard let strip = laying.strip, strip.hasVisibleSize else { return }
        do { try session.addShape(strip, on: laying.page) } catch { session.reportFailedChange(error) }
    }

    private func endLaying() {
        laying = nil
        stripLayer.removeFromSuperlayer()
    }
}

extension HistoryCanvasView {
    /// Whether the canvas lays tape where it is dragged instead of drawing: PencilKit draws no ink meanwhile.
    var laysTape: Bool {
        get { tapeTool?.isActive ?? false }
        set {
            guard newValue != laysTape else { return }
            if newValue, tapeTool == nil {
                tapeTool = TextHighlighterToolController(canvas: self) { [weak self] dragEvent in self?.tapeDragged?(dragEvent) }
            }
            tapeTool?.isActive = newValue
            applyDrawingEnabled()
        }
    }
}

/// "Tape" in the PDF's More menu while it is written on: takes up the tool in the fixed bar or beside the palette, whichever
/// shows, and puts it down again, ticked meanwhile.
struct PDFTapeToolToggle: View {
    let session: PDFSession
    let toolbox: PencilToolbox
    let usesFixedToolbar: Bool

    private var paletteSelection: PaletteInkSelection { .of(session.pdfView?.window?.windowScene) }

    var body: some View {
        let paletteSelection = paletteSelection
        Toggle("Tape", systemImage: PencilToolKind.tape.symbolName, isOn: Binding(
            get: { usesFixedToolbar ? toolbox.toolInUse == .tape : paletteSelection.laysTape },
            set: { isOn in
                if !usesFixedToolbar {
                    paletteSelection.laysTape = isOn
                } else if isOn {
                    toolbox.use(.tape)
                } else if toolbox.toolInUse == .tape {
                    toolbox.switchToPreviousTool()
                }
            }))
    }
}

/// The colour of the next strip beside the fixed bar's other controls while the Tape tool is in use, with what it does:
/// the bar has no button for the tool, which is taken up from the More menu.
struct PDFTapeToolOptions: View {
    /// Whether the canvas is a PDF page's; elsewhere the options say where tape goes.
    let offersTape: Bool
    @AppStorage(PDFTapeColorChoice.preferenceKey) private var storedColor = PDFShape.defaultTapeColor.hex
    @AppStorage(GraphitePreferences.colorPaletteKey) private var storedPalette: Data?

    var body: some View {
        if offersTape {
            colorMenu
        } else {
            Text("Tape goes on PDF pages")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
        }
    }

    private var colorMenu: some View {
        let color = PDFTextColor(hex: storedColor) ?? PDFShape.defaultTapeColor
        return Menu {
            Picker("Tape Color", selection: Binding(get: { color.hex }, set: { chosen in storedColor = chosen })) {
                ForEach(PDFTapeColorChoice.choices(storedPalette: storedPalette, including: color), id: \.name) { choice in
                    Label { Text(choice.name) } icon: {
                        Image(systemName: "circle.fill").symbolRenderingMode(.palette).foregroundStyle(Color(textColor: choice.color))
                    }
                    .tag(choice.color.hex)
                }
            }
        } label: {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color(textColor: color))
                    .overlay { RoundedRectangle(cornerRadius: 2).strokeBorder(Color.primary.opacity(0.3)) }
                    .frame(width: 26, height: 14)
                Text("Drag to lay tape").font(.footnote).lineLimit(1)
            }
            .fixedSize()
            .frame(minHeight: PencilToolbarMetrics.buttonSide)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Tape Color")
        .accessibilityHint("Drag on the page to lay a strip of tape")
    }
}
#endif
