/**
 * File: PlainTextReader.swift
 * ---------------------------
 * Layer: UI
 * Description: A whole note shown as plain text to read and select, whatever its length.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import SwiftUI

/// A read-only text in the monospaced font, in the system's text view, which lays out and draws
/// what is on screen. SwiftUI draws one `Text` as one picture as tall as the text: a note of
/// 200 KB took over a gigabyte, and one of 600 KB was not drawn at all.
@MainActor
struct PlainTextReader {
    let text: String
    /// The room around the text.
    let padding: CGFloat

    /// Holds the text shown, so an update of the view does not set a long text again.
    final class Coordinator {
        var shownText: String?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
}

#if canImport(UIKit)
extension PlainTextReader: UIViewRepresentable {
    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.isEditable = false
        textView.backgroundColor = .clear
        textView.textColor = .label
        textView.font = Self.font
        textView.adjustsFontForContentSizeCategory = true
        textView.textContainer.lineFragmentPadding = 0
        textView.textContainerInset = UIEdgeInsets(top: padding, left: padding, bottom: padding, right: padding)
        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        guard context.coordinator.shownText != text else { return }
        context.coordinator.shownText = text
        textView.text = text
    }

    private static var font: UIFont {
        let descriptor = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .callout)
        return UIFont(descriptor: descriptor.withDesign(.monospaced) ?? descriptor, size: 0)
    }
}
#elseif canImport(AppKit)
extension PlainTextReader: NSViewRepresentable {
    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        guard let textView = scrollView.documentView as? NSTextView else { return scrollView }
        textView.isEditable = false
        textView.isRichText = false
        textView.drawsBackground = false
        textView.textColor = .labelColor
        textView.font = .monospacedSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .callout).pointSize, weight: .regular)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainerInset = NSSize(width: padding, height: padding)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard context.coordinator.shownText != text else { return }
        context.coordinator.shownText = text
        (scrollView.documentView as? NSTextView)?.string = text
    }
}
#endif
