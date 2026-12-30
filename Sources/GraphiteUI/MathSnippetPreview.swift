/**
 * File: MathSnippetPreview.swift
 * ------------------------------
 * Layer: UI
 * Description: The formula being typed, typeset on a card above or below its lines.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import SwiftUI
import GraphiteCore
import Textual

/// Where the card goes: beside the formula and never over the line being written.
enum MathSnippetPreviewPlacement {
    static let gap: CGFloat = 4

    /// - Parameters:
    ///   - formula: All the lines of the formula, in the text view.
    ///   - cursorLine: The line the cursor is on.
    ///   - visible: The part of the text view on screen.
    static func frame(size: CGSize, formula: CGRect, cursorLine: CGRect, visible: CGRect, prefersAbove: Bool) -> CGRect {
        let x = max(visible.minX + gap, min(formula.minX, visible.maxX - gap - size.width))
        let above = CGRect(origin: CGPoint(x: x, y: formula.minY - gap - size.height), size: size)
        let below = CGRect(origin: CGPoint(x: x, y: formula.maxY + gap), size: size)
        func fits(_ frame: CGRect) -> Bool { frame.minY >= visible.minY && frame.maxY <= visible.maxY }
        for frame in prefersAbove ? [above, below] : [below, above] where fits(frame) { return frame }
        // A formula taller than the screen: at the edge of the screen away from the cursor.
        let top = CGRect(origin: CGPoint(x: x, y: visible.minY + gap), size: size)
        let bottom = CGRect(origin: CGPoint(x: x, y: visible.maxY - gap - size.height), size: size)
        let isTopNearer = cursorLine.midY - visible.minY < visible.maxY - cursorLine.midY
        return isTopNearer ? bottom : top
    }
}

/// Shows and moves the card of one editor. It is a view in the text view, so it scrolls with the text.
@MainActor
final class MathSnippetPreviewPresenter {
    private struct Request {
        weak var textView: MathSnippetTextView?
        let configuration: EditorConfiguration
        let wholeRange: NSRange
        let isDisplayed: Bool
        let prefersAbove: Bool
        let source: (_ groupColor: String) -> MathSnippetPreviewSource
    }

    private static let padding = EdgeInsets(top: 5, leading: 8, bottom: 5, trailing: 8)
    private static let largestShareOfScreen: CGFloat = 0.4
    private static let smallestScale: CGFloat = 0.5

    private var host: MathSnippetPreviewHost?
    /// Where the formula shown starts, so a half-typed one keeps the last drawing of itself only.
    private var shownLocation: Int?
    private var request: Request?
    private var drawing: Task<Void, Never>?

    var isShowing: Bool { host != nil || isWaitingToDraw }
    var isWaitingToDraw: Bool { drawing != nil }
    /// The card's frame in the text view, for tests.
    var cardFrame: CGRect? { host?.cardView.frame }

    /// Asks for a drawing. It is made after the key was handled, once for all that came in between.
    /// - Parameter source: The LaTeX, given the color for the background of the group around the cursor.
    func show(in textView: MathSnippetTextView, configuration: EditorConfiguration, wholeRange: NSRange, isDisplayed: Bool, prefersAbove: Bool,
              source: @escaping (_ groupColor: String) -> MathSnippetPreviewSource) {
        request = Request(textView: textView, configuration: configuration, wholeRange: wholeRange, isDisplayed: isDisplayed,
                          prefersAbove: prefersAbove, source: source)
        guard drawing == nil else { return }
        drawing = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            self.drawing = nil
            self.draw()
        }
    }

    func hide() {
        drawing?.cancel()
        drawing = nil
        request = nil
        host?.cardView.removeFromSuperview()
        host = nil
        shownLocation = nil
    }

    private func draw() {
        guard let request, let textView = request.textView, let places = places(of: request, in: textView) else { return hide() }
        self.request = nil
        let source = request.source(textView.isDark ? "#2b4570" : "#d3e3fd")
        let style = request.isDisplayed ? "" : "\\textstyle "
        let available = CGSize(width: max(1, places.visible.width - 2 * MathSnippetPreviewPlacement.gap - Self.padding.leading - Self.padding.trailing),
                               height: places.visible.height * Self.largestShareOfScreen)
        let drawn = [source.marked, source.plain].lazy.compactMap { latex in
            Self.typeset(style + latex, fontSize: CGFloat(request.configuration.textSize) * MathProperties().fontScale, available: available)
        }.first
        if let drawn {
            let root = AnyView(MathSnippetPreviewCard(latex: drawn.latex, fontSize: drawn.fontSize, size: drawn.size, padding: Self.padding,
                                                      theme: request.configuration.theme))
            show(root, size: CGSize(width: drawn.size.width + Self.padding.leading + Self.padding.trailing,
                                    height: drawn.size.height + Self.padding.top + Self.padding.bottom), places: places, request: request, in: textView)
        } else if let host, shownLocation == request.wholeRange.location {
            // Half a command cannot be drawn: the last drawing stays, beside the formula as it is now.
            place(host, size: host.cardView.frame.size, places: places, request: request)
        } else {
            hide()
        }
    }

    private static func typeset(_ latex: String, fontSize: CGFloat, available: CGSize) -> (latex: String, fontSize: CGFloat, size: CGSize)? {
        func size(_ fontSize: CGFloat) -> CGSize? {
            guard let natural = DisplayMathRendering.metrics(for: latex, fontSize: fontSize) else { return nil }
            let metrics = natural.width > available.width
                ? DisplayMathRendering.metrics(for: latex, fontSize: fontSize, fittingWidth: available.width) ?? natural : natural
            return CGSize(width: min(metrics.width, available.width), height: metrics.ascent + metrics.descent)
        }
        guard let full = size(fontSize) else { return nil }
        guard full.height > available.height else { return (latex, fontSize, full) }
        let smaller = fontSize * max(smallestScale, available.height / full.height)
        return size(smaller).map { size in (latex, smaller, size) }
    }
}

// MARK: - The card in the text view

#if canImport(UIKit)
private typealias MathSnippetPreviewHost = UIHostingController<AnyView>

extension MathSnippetPreviewHost {
    fileprivate var cardView: UIView { view }
}
#else
/// Lets clicks through to the note under the card.
private final class MathSnippetPreviewHost: NSHostingView<AnyView> {
    var cardView: NSView { self }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
#endif

private struct MathSnippetPreviewPlaces {
    let formula: CGRect
    let cursorLine: CGRect
    let visible: CGRect
}

extension MathSnippetPreviewPresenter {
    private func show(_ root: AnyView, size: CGSize, places: MathSnippetPreviewPlaces, request: Request, in textView: MathSnippetTextView) {
        let host: MathSnippetPreviewHost
        if let shown = self.host {
            host = shown
            host.rootView = root
        } else {
            host = MathSnippetPreviewHost(rootView: root)
            host.sizingOptions = []
            host.safeAreaRegions = []
            #if canImport(UIKit)
            host.view.backgroundColor = .clear
            host.view.isUserInteractionEnabled = false
            #endif
            textView.addSubview(host.cardView)
            self.host = host
        }
        shownLocation = request.wholeRange.location
        place(host, size: size, places: places, request: request)
    }

    private func place(_ host: MathSnippetPreviewHost, size: CGSize, places: MathSnippetPreviewPlaces, request: Request) {
        host.cardView.frame = MathSnippetPreviewPlacement.frame(size: size, formula: places.formula, cursorLine: places.cursorLine,
                                                                 visible: places.visible, prefersAbove: request.prefersAbove)
    }

    private func places(of request: Request, in textView: MathSnippetTextView) -> MathSnippetPreviewPlaces? {
        let length = textView.styledTextStorage.length, cursor = NSMaxRange(textView.styledSelection)
        guard NSMaxRange(request.wholeRange) <= length, cursor <= length,
              let first = textView.lineFrame(at: request.wholeRange.location), let last = textView.lineFrame(at: NSMaxRange(request.wholeRange)),
              let cursorLine = textView.lineFrame(at: cursor) else { return nil }
        // Text may start left of the first line's formula once it wraps.
        let isOneLine = first.minY == last.minY
        let formula = CGRect(x: first.minX, y: first.minY, width: isOneLine ? max(0, last.maxX - first.minX) : 0, height: last.maxY - first.minY)
        return MathSnippetPreviewPlaces(formula: formula, cursorLine: cursorLine, visible: textView.visibleTextRect)
    }
}

extension MathSnippetTextView {
    /// Where the character at `location` starts, with its line's height, in the text view.
    fileprivate func lineFrame(at location: Int) -> CGRect? {
        guard let textLayoutManager, let textRange = mathSnippetTextRange(NSRange(location: location, length: 0)) else { return nil }
        textLayoutManager.ensureLayout(for: textRange)
        var frame: CGRect?
        textLayoutManager.enumerateTextSegments(in: textRange, type: .standard, options: []) { _, segment, _, _ in
            frame = segment
            return false
        }
        #if canImport(UIKit)
        return frame?.offsetBy(dx: textContainerInset.left, dy: textContainerInset.top)
        #else
        return frame?.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
        #endif
    }

    fileprivate var visibleTextRect: CGRect {
        #if canImport(UIKit)
        return bounds.inset(by: adjustedContentInset)
        #else
        // The window's bar lies over the editor's top (`NativeMarkdownEditor.Coordinator.coveredTop`).
        guard let scrollView = enclosingScrollView else { return visibleRect }
        let clipView = scrollView.contentView
        let coveredTop = NativeMarkdownEditor.Coordinator.coveredTop(of: scrollView)
        let uncoveredTop = convert(CGPoint(x: 0, y: clipView.bounds.minY + coveredTop), from: clipView).y
        let covered = min(max(0, uncoveredTop - visibleRect.minY), visibleRect.height)
        return CGRect(x: visibleRect.minX, y: visibleRect.minY + covered, width: visibleRect.width, height: visibleRect.height - covered)
        #endif
    }

    fileprivate var isDark: Bool {
        #if canImport(UIKit)
        traitCollection.userInterfaceStyle == .dark
        #else
        effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        #endif
    }
}

private struct MathSnippetPreviewCard: View {
    let latex: String
    let fontSize: CGFloat
    let size: CGSize
    let padding: EdgeInsets
    let theme: NoteThemeStyle?

    private static let cornerRadius = GraphiteChrome.menuCornerRadius

    var body: some View {
        DisplayMathView(latex: latex, fontSize: fontSize)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .padding(padding)
            .foregroundStyle(Color(theme?.textNormal ?? MarkdownTextStyler.primaryTextColor))
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous).strokeBorder(.separator))
            // The formula's source, which has the cursor, is what VoiceOver reads.
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}
