/**
 * File: PicturePull.swift
 * -----------------------
 * Layer: UI
 * Description: A picture of the viewer following the finger that pulls it down, over a note that shows through only once it
 *              stands where the picture lands.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 28/12/2026
 */

#if canImport(UIKit)
import UIKit
import GraphiteCore

/// One pull of a picture: moves and shrinks it with the finger (`PictureDismissDrag`) and fades the backdrop behind it,
/// which stays black while the note scrolls to the picture's place, in steps when that is far.
@MainActor
final class PicturePull {
    private let picture: UIView
    private let backdrop: UIView
    private let noteReturn: PictureNoteReturn
    /// Where the picture belongs: in the middle of its page.
    private(set) var startFrame: CGRect = .zero
    /// How far beside that place the picture was when the finger took it, as while a swipe to it was still settling.
    private var settlingOffset: CGFloat = 0
    private var backdropOpacity: CGFloat = 1
    /// Whether the note stands where the picture lands, and may show through the backdrop.
    private var isNoteReady = false
    private var noteReadiness: Task<Void, Never>?

    init(picture: UIView, backdrop: UIView, noteReturn: PictureNoteReturn) {
        self.picture = picture
        self.backdrop = backdrop
        self.noteReturn = noteReturn
    }

    /// Takes the place of the picture on its page, and where the screen showed it as it was taken.
    func take(from frameOnScreen: CGRect, placedAt frame: CGRect) {
        startFrame = frame
        settlingOffset = frameOnScreen.midX - frame.midX
        picture.frame = frameOnScreen
    }

    /// Brings the note to the place of the picture at `index` and then lets it show through as far as the pull has gone,
    /// `fade` running the change. The note leaves its own copy of the picture out meanwhile.
    func showNoteThroughOnceReady(at index: Int, fade: @escaping (@escaping () -> Void) -> Void) {
        end()
        isNoteReady = false
        backdropOpacity = 1
        noteReadiness = Task { [weak self, noteReturn] in
            await noteReturn.finishReturn(to: index)
            guard !Task.isCancelled, let self else { return }
            isNoteReady = true
            if !picture.isHidden { noteReturn.hidePictureInNote(at: index) }
            fade { self.backdrop.alpha = self.backdropOpacity }
        }
    }

    /// Moves and shrinks the picture with the finger, and fades the backdrop. Returns how much is left of the backdrop.
    func follow(_ translation: CGPoint, drag: PictureDismissDrag) -> CGFloat {
        let offset = drag.pictureOffset(translation: translation)
        let scale = drag.pictureScale(translation: translation)
        let size = CGSize(width: startFrame.width * scale, height: startFrame.height * scale)
        let middle = CGPoint(x: startFrame.midX + offset.x + settlingOffset * drag.settlingShare(translation: translation),
                             y: startFrame.midY + offset.y)
        picture.frame = CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height)
        backdropOpacity = drag.backdropOpacity(translation: translation)
        if isNoteReady { backdrop.alpha = backdropOpacity }
        return backdropOpacity
    }

    /// The finger let go: the note shows through no further.
    func end() { noteReadiness?.cancel() }
}
#endif
