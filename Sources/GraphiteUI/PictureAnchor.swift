/**
 * File: PictureAnchor.swift
 * -------------------------
 * Layer: UI
 * Description: Marks where a picture of the vault is drawn in a note, so the phone's picture viewer can zoom out of
 *              that place and back into it, and scroll the note to it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 28/12/2026
 */

import SwiftUI
import GraphiteCore
#if canImport(UIKit)
import UIKit
#endif

extension View {
    /// Marks this view as the place a picture of the vault is drawn, with the pixels it shows,
    /// for the phone's picture viewer (`PictureAnchorView`). Nothing on the Mac, and no place
    /// without a path, as before a picture is found; the view stays the same one when it is.
    @ViewBuilder func pictureAnchor(path: VaultPath?, shownImage: CGImage?) -> some View {
        #if canImport(UIKit)
        modifier(PictureAnchorModifier(path: path, shownImage: shownImage))
        #else
        self
        #endif
    }
}

#if canImport(UIKit)
/// Puts the anchor behind a picture, and leaves the picture out while the viewer's copy of it travels.
private struct PictureAnchorModifier: ViewModifier {
    let path: VaultPath?
    let shownImage: CGImage?
    @State private var isPictureShown = true

    func body(content: Content) -> some View {
        content
            .opacity(isPictureShown ? 1 : 0)
            .background {
                if let path { PictureAnchor(path: path, shownImage: shownImage, isPictureShown: $isPictureShown) }
            }
    }
}

/// An empty view behind a picture drawn in a note, as large as the picture. It costs nothing
/// while the note scrolls: the viewer looks for these views in the window only when it opens,
/// turns a page or closes, and reads their frames then. A row of a lazy stack or a block of the
/// editor that is out of view has no view, so only pictures near the screen have one.
final class PictureAnchorView: UIView {
    fileprivate(set) var path: VaultPath?
    /// The pixels the note shows, which the viewer starts from while it decodes the file.
    fileprivate(set) var shownImage: CGImage?
    /// Whether the note draws the picture in front of this view.
    fileprivate var isPictureShown: Binding<Bool>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { nil }

    /// Draws the picture in the note, or leaves its place empty while the viewer's copy travels.
    func showsPicture(_ isShown: Bool) { isPictureShown?.wrappedValue = isShown }

    /// Whether the picture is on screen in the window: in a window, and neither it nor a view
    /// above it hidden, as a tab kept in the window but not shown is.
    var isShownInWindow: Bool {
        guard window != nil, bounds.width > 1, bounds.height > 1 else { return false }
        var view: UIView? = self
        while let current = view {
            if current.isHidden || current.alpha < 0.01 { return false }
            view = current.superview
        }
        return true
    }

    /// The anchors shown in the view tree under `root`, leaving out the tree under `excluded` (the viewer itself).
    static func shownAnchors(under root: UIView, excluding excluded: UIView?) -> [PictureAnchorView] {
        var anchors: [PictureAnchorView] = []
        var pending: [UIView] = [root]
        while let view = pending.popLast() {
            if view === excluded || view.isHidden { continue }
            if let anchor = view as? PictureAnchorView {
                if anchor.isShownInWindow { anchors.append(anchor) }
                continue
            }
            pending.append(contentsOf: view.subviews)
        }
        return anchors
    }
}

/// Puts a `PictureAnchorView` behind a picture.
private struct PictureAnchor: UIViewRepresentable {
    let path: VaultPath
    let shownImage: CGImage?
    @Binding var isPictureShown: Bool

    func makeUIView(context: Context) -> PictureAnchorView {
        let anchor = PictureAnchorView()
        updateUIView(anchor, context: context)
        return anchor
    }

    func updateUIView(_ anchor: PictureAnchorView, context: Context) {
        anchor.path = path
        anchor.shownImage = shownImage
        anchor.isPictureShown = $isPictureShown
    }
}
#endif
