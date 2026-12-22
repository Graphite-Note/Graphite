/**
 * File: JumpHighlight.swift
 * -------------------------
 * Layer: UI
 * Description: The mark on the text a jump went to (a search match, a linked block): it fades in as the text is in its
 *              place, stays on it while the blocks above still settle, and fades out.
 *
 * Authors: Bahey Shalash
 * Version: 0.01
 * Date: 21/12/2026
 */

#if canImport(UIKit)
import SwiftUI
import GraphiteCore

/// One mark over a range of a text view, as rounded fields over its lines.
@MainActor
final class JumpHighlight {
    /// How long the mark is at full strength: enough to be found by an eye that followed the jump.
    static let shownTime = Duration.milliseconds(1200)

    private let range: NSRange
    private let textLength: Int
    private let color: UIColor
    private weak var textView: UITextView?
    private(set) var marks: [UIView] = []
    private var fadingOut: Task<Void, Never>?

    init(range: NSRange, in textView: UITextView, color: UIColor, clock: any ApplicationClock = LiveApplicationClock()) {
        self.range = range
        self.textView = textView
        self.color = color
        textLength = textView.textStorage.length
        follow()
        for mark in marks { mark.alpha = 0 }
        UIView.animate(GraphiteMotion.spring(for: .control)) { [marks] in marks.forEach { mark in mark.alpha = 1 } }
        fadingOut = Task { [weak self] in
            do { try await clock.sleep(for: Self.shownTime) } catch { return } // Another jump, or an edit, took its place.
            self?.fadeOut()
        }
    }

    /// Puts the mark over its text again, in a layout pass that may have moved it. An edit ends it.
    func follow() {
        guard let textView else { return }
        guard textView.textStorage.length == textLength else { return remove() }
        guard !isEnded else { return }
        let frames = Self.frames(of: range, in: textView)
        while marks.count > frames.count { marks.removeLast().removeFromSuperview() }
        while marks.count < frames.count {
            let mark = UIView()
            mark.backgroundColor = color
            mark.layer.cornerRadius = 4
            mark.isUserInteractionEnabled = false
            textView.addSubview(mark)
            marks.append(mark)
        }
        for (mark, frame) in zip(marks, frames) where mark.frame != frame { mark.frame = frame }
    }

    private var isEnded = false

    func remove() {
        isEnded = true
        fadingOut?.cancel()
        marks.forEach { mark in mark.removeFromSuperview() }
        marks = []
    }

    private func fadeOut() {
        UIView.animate(GraphiteMotion.spring(for: .surface)) { [marks] in
            marks.forEach { mark in mark.alpha = 0 }
        } completion: { [weak self] in
            self?.remove()
        }
    }

    private static func frames(of range: NSRange, in textView: UITextView) -> [CGRect] {
        guard let start = textView.position(from: textView.beginningOfDocument, offset: range.location),
              let end = textView.position(from: start, offset: range.length),
              let textRange = textView.textRange(from: start, to: end) else { return [] }
        return textView.selectionRects(for: textRange).map(\.rect)
            .filter { rect in rect.width > 1 && rect.height > 1 }
            .map { rect in rect.insetBy(dx: -2, dy: -1) }
    }
}
#endif
