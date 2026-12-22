/**
 * File: MarkdownMacTextViewPointer.swift
 * --------------------------------------
 * Layer: UI
 * Description: What the Mac's note shows for the text under the pointer: a link's card, a block's handle and a header's
 *              fold chevron, looked for less often than the mouse reports its moves.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore

extension MarkdownMacTextView {
    /// The pointer moved: what lies under it is looked for now, or once the last look is long enough ago. A link it left
    /// asks for no card from that move on.
    func followPointer(_ event: NSEvent) {
        linkPreviews?.leaveHoveredLink(unlessAt: event.locationInWindow)
        var throttle = pointerMoveThrottle ?? PointerMoveThrottle()
        let outcome = throttle.pointerMoved(to: event.locationInWindow, timestamp: event.timestamp)
        pointerMoveThrottle = throttle
        switch outcome {
        case .handleNow: showWhatLiesUnderPointer(at: event.locationInWindow)
        case .handleAfter(let delay): lookAtWaitingPlace(after: delay)
        case .alreadyWaiting: break
        }
    }

    private func lookAtWaitingPlace(after delay: TimeInterval) {
        Task { @MainActor [weak self] in
            // Never cancelled: the wait is a thirtieth of a second.
            do { try await LiveApplicationClock().sleep(for: .seconds(delay)) } catch { return }
            guard let self, let place = pointerMoveThrottle?.takeWaitingPlace(), window != nil else { return }
            showWhatLiesUnderPointer(at: place)
        }
    }

    private func showWhatLiesUnderPointer(at locationInWindow: CGPoint) {
        linkPreviews?.pointerMoved(to: locationInWindow, over: self)
        blockHandles?.pointerMoved(to: locationInWindow)
        foldButtons?.pointerMoved(to: locationInWindow, in: self)
    }
}
#endif
