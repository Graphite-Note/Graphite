/**
 * File: EditorPictureDuringSwitch.swift
 * -------------------------------------
 * Layer: UI
 * Description: Keeps a picture of the note as it was written over the reading view until the reading view has built and
 *              placed its text, so a switch from Live Preview to reading goes from one to the other with nothing between.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// The editor's last picture of one note, held only while the note switches to reading. The reading view builds its
/// blocks away from the main thread and then puts the text where the editor showed it, which takes about 0.2 s; the page
/// was blank for that time. On the Mac there is no picture and nothing changes.
@MainActor @Observable
final class EditorPictureDuringSwitch {
    #if canImport(UIKit)
    /// The picture and where in the window it was taken, which a bar that goes with the editor does not move.
    struct Picture {
        let view: UIView
        let frameInWindow: CGRect
    }

    private(set) var picture: Picture?
    /// The text view on screen, set while it shows the note.
    @ObservationIgnored weak var editor: UIView?

    var isShown: Bool { picture != nil }

    /// Takes the picture, with the editor still in its window. What is on screen is copied, so nothing is drawn again. The
    /// strip behind the status bar is left out: the system blurs the text there, and a copy of that blur is black.
    func take() {
        guard let editor, let window = editor.window else { return }
        var frameInWindow = editor.convert(editor.bounds, to: nil)
        let coveredTop = max(window.safeAreaInsets.top - frameInWindow.minY, 0)
        frameInWindow = frameInWindow.divided(atDistance: coveredTop, from: .minYEdge).remainder
        guard !frameInWindow.isEmpty,
              let view = editor.resizableSnapshotView(from: editor.convert(frameInWindow, from: nil), afterScreenUpdates: false,
                                                      withCapInsets: .zero) else { return }
        picture = Picture(view: view, frameInWindow: frameInWindow)
    }

    /// Lets the picture go: the reading view shows its text, or the note is written again.
    func drop() {
        if picture != nil { picture = nil }
    }
    #else
    var isShown: Bool { false }
    func take() {}
    func drop() {}
    #endif
}

/// The reading view, not drawn while the editor's picture stands in for it: the two would show through each other. Both
/// change in one update, without a fade, since the text is at the same place in both.
struct EditorPictureUntilTextIsShown: ViewModifier {
    let editorPicture: EditorPictureDuringSwitch

    func body(content: Content) -> some View {
        content
            .opacity(editorPicture.isShown ? 0 : 1)
            #if canImport(UIKit)
            .overlay {
                if let picture = editorPicture.picture {
                    EditorPictureView(picture: picture).allowsHitTesting(false).accessibilityHidden(true).transition(.identity)
                }
            }
            #endif
            // The view went before it had shown its text: another note, or the editor again.
            .onDisappear { editorPicture.drop() }
    }
}

#if canImport(UIKit)
/// Draws the picture where the editor stood in the window, under the bars as well.
private struct EditorPictureView: UIViewRepresentable {
    let picture: EditorPictureDuringSwitch.Picture

    func makeUIView(context: Context) -> PlacingView { PlacingView(picture: picture) }
    func updateUIView(_ view: PlacingView, context: Context) {}

    final class PlacingView: UIView {
        private let picture: EditorPictureDuringSwitch.Picture

        init(picture: EditorPictureDuringSwitch.Picture) {
            self.picture = picture
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            addSubview(picture.view)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            setNeedsLayout()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard window != nil else { return }
            picture.view.frame = convert(picture.frameInWindow, from: nil)
        }
    }
}
#endif
