/**
 * File: QuickFontSizeGestures.swift
 * ---------------------------------
 * Layer: UI
 * Description: Obsidian's Quick Font Size Adjustment on the iPad and the iPhone: a pinch over a note changes the
 *              vault's text size. The Mac changes it with ⌘+, ⌘– and ⌘0 only, so the pinch adds nothing there.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 12/12/2026
 */

import SwiftUI
#if canImport(UIKit)
import UIKit
import PencilKit
import PDFKit
#else
import AppKit
#endif

/// Obsidian's "Quick font size adjustment" for one note: what a pinch over the note on an iPad
/// or an iPhone reads and changes. Nil where the setting is off.
struct QuickFontSizeAdjustment {
    /// The vault's font size now.
    let currentSize: () -> Int
    /// Sets the vault's font size; notes restyle at once and the file is written once the
    /// size rests.
    let setSize: (Int) -> Void
}

/// Follows one pinch from the size it started at, so the size tracks the fingers instead
/// of compounding each step.
struct QuickFontSizePinchProgress {
    private var startingSize: Int?

    mutating func begin(at size: Int) { startingSize = size }

    /// The size for the pinch's current scale, or nil when the pinch did not begin here.
    func size(forScale scale: CGFloat) -> Int? {
        startingSize.map { startingSize in NoteFontSize.size(afterPinchingBy: scale, from: startingSize) }
    }

    mutating func end() { startingSize = nil }
}

#if canImport(UIKit)
/// Which touches a quick font size pinch takes. Apple Pencil never takes part, so writing or
/// drawing with Pencil while a finger rests on the screen cannot resize the text, and a
/// pinch that starts on a view zooming by itself (an embedded PDF, a drawing canvas, a
/// canvas board, a picture viewer) is left to that view.
enum QuickFontSizePinchPolicy {
    /// Fingers and the trackpad; not Apple Pencil.
    static let allowedTouchTypes: [NSNumber] = [UITouch.TouchType.direct, .indirectPointer].map { touchType in NSNumber(value: touchType.rawValue) }

    @MainActor static func acceptsTouch(ofType touchType: UITouch.TouchType, in touchedView: UIView?, under hostView: UIView?, recognizer: UIGestureRecognizer) -> Bool {
        guard touchType != .pencil else { return false }
        var view = touchedView
        while let currentView = view, currentView !== hostView {
            if currentView is PKCanvasView || currentView is PDFView { return false }
            if let scrollView = currentView as? UIScrollView, scrollView.maximumZoomScale > scrollView.minimumZoomScale { return false }
            let hasOwnPinch = currentView.gestureRecognizers?.contains { otherRecognizer in
                otherRecognizer !== recognizer && otherRecognizer.isEnabled && otherRecognizer is UIPinchGestureRecognizer
            } ?? false
            if hasOwnPinch { return false }
            view = currentView.superview
        }
        return true
    }
}

/// A pinch over a note that changes the vault's font size. It recognizes alongside
/// scrolling and never cancels the touches of the views under it.
final class QuickFontSizePinchRecognizer: UIPinchGestureRecognizer, UIGestureRecognizerDelegate {
    var adjustment: QuickFontSizeAdjustment? {
        didSet { isEnabled = adjustment != nil }
    }
    private var progress = QuickFontSizePinchProgress()

    init() {
        super.init(target: nil, action: nil)
        addTarget(self, action: #selector(handlePinch))
        allowedTouchTypes = QuickFontSizePinchPolicy.allowedTouchTypes
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delegate = self
        isEnabled = false
    }

    @objc private func handlePinch() {
        guard let adjustment else { return }
        switch state {
        case .began:
            progress.begin(at: adjustment.currentSize())
        case .changed:
            if let size = progress.size(forScale: scale), size != adjustment.currentSize() { adjustment.setSize(size) }
        default:
            progress.end()
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        QuickFontSizePinchPolicy.acceptsTouch(ofType: touch.type, in: touch.view, under: view, recognizer: self)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }
}

/// The quick font size pinch over SwiftUI content, such as the reading view.
struct QuickFontSizePinchGesture: UIGestureRecognizerRepresentable {
    let adjustment: QuickFontSizeAdjustment?

    func makeUIGestureRecognizer(context: Context) -> QuickFontSizePinchRecognizer {
        let recognizer = QuickFontSizePinchRecognizer()
        recognizer.adjustment = adjustment
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: QuickFontSizePinchRecognizer, context: Context) {
        recognizer.adjustment = adjustment
    }
}
#endif

/// The quick font size pinch over a note shown by SwiftUI, such as the reading view. The
/// gesture stays attached while quick adjustment is off and does nothing then, so turning
/// the setting on or off never rebuilds the note.
struct QuickFontSizePinchModifier: ViewModifier {
    let adjustment: QuickFontSizeAdjustment?

    func body(content: Content) -> some View {
        #if canImport(UIKit)
        content.gesture(QuickFontSizePinchGesture(adjustment: adjustment))
        #else
        // The Mac changes the size with ⌘+, ⌘– and ⌘0 only, as Notes and Obsidian do: a pinch on the trackpad or
        // Control-scrolling over a note changed it by accident while reading (2026-12-12).
        content
        #endif
    }
}
