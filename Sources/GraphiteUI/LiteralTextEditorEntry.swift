/**
 * File: LiteralTextEditorEntry.swift
 * ----------------------------------
 * Layer: UI
 * Description: Keeps what is typed in a small text editor (a canvas card, a base as text) as typed: on the Mac, whose
 *              text editors otherwise curl straight quotes and join hyphens into dashes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import SwiftUI

extension View {
    /// `literalTextEntry` for a `TextEditor`. On the Mac `autocorrectionDisabled` stops only the spelling there: `"done"`
    /// still became `“done”`, `--` a dash and a shortcut its text (measured on macOS 27.2.1; a `TextField` keeps quotes
    /// and hyphens).
    func literalTextEditorEntry() -> some View {
        #if os(macOS)
        literalTextEntry().background(LiteralTextEditorEntry())
        #else
        literalTextEntry()
        #endif
    }
}

#if os(macOS)
/// Stands behind a `TextEditor` and turns the replacements off in the text view SwiftUI made for it.
private struct LiteralTextEditorEntry: NSViewRepresentable {
    func makeNSView(context: Context) -> LiteralTextEditorEntryView { LiteralTextEditorEntryView() }

    func updateNSView(_ view: LiteralTextEditorEntryView, context: Context) { view.needsLayout = true }
}

final class LiteralTextEditorEntryView: NSView {
    private weak var literalTextView: NSTextView?

    /// The clicks are the editor's.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Laid out with the editor, whose text view is in the window by then.
    override func layout() {
        super.layout()
        guard let window, literalTextView?.window !== window, let textView = textViewInFront() else { return }
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        literalTextView = textView
    }

    /// The text view with this view's own place. SwiftUI keeps the views of a whole window side by side, so the
    /// nearest one in the view tree may be another editor's.
    private func textViewInFront() -> NSTextView? {
        guard let contentView = window?.contentView else { return nil }
        let place = convert(bounds, to: nil)
        var closest: NSTextView?
        // Another editor that only touches this place is left alone: this one's own covers most of it (0.88 under a sheet's bar).
        var closestMatch: CGFloat = 0.5
        for textView in Self.textViews(in: contentView) {
            let shownView: NSView = textView.enclosingScrollView ?? textView
            let shownPlace = shownView.convert(shownView.bounds, to: nil)
            let sharedPlace = shownPlace.intersection(place), coveredPlace = shownPlace.union(place)
            guard !sharedPlace.isNull, coveredPlace.width > 0, coveredPlace.height > 0 else { continue }
            let match = (sharedPlace.width * sharedPlace.height) / (coveredPlace.width * coveredPlace.height)
            if match > closestMatch { (closest, closestMatch) = (textView, match) }
        }
        return closest
    }

    private static func textViews(in view: NSView) -> [NSTextView] {
        if let textView = view as? NSTextView { return textView.isFieldEditor ? [] : [textView] }
        return view.subviews.flatMap(textViews)
    }
}
#endif
