/**
 * File: MessageAlert.swift
 * ------------------------
 * Layer: UI
 * Description: The alert for an error message, its title the message's first sentence, and the banner for a notice over
 *              the top of the document.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 18/12/2026
 */

import SwiftUI

/// An alert for a message such as `WorkspaceModel.errorMessage`. Its first sentence is the
/// title, which says what happened, and the rest is the alert's text, rather than the app's
/// name over the whole message: Apple asks for a title that describes the situation.
struct MessageAlert: ViewModifier {
    @Binding var message: String?
    var dismiss: () -> Void = {}

    func body(content: Content) -> some View {
        let parts = Self.parts(of: message ?? "")
        content.alert(parts.title, isPresented: Binding(get: { message != nil }, set: { isPresented in
            guard !isPresented else { return }
            message = nil
            dismiss()
        })) {
            Button("OK", role: .cancel) {}
        } message: {
            if !parts.detail.isEmpty { Text(parts.detail) }
        }
        // Something did not happen as asked: a message shown is felt once, as it appears (a message replaced by another
        // while the alert is up is felt again, one removed is not).
        .sensoryFeedback(HapticMoment.warning.sensoryFeedback, trigger: message) { previousMessage, newMessage in
            Self.playsWarning(from: previousMessage, to: newMessage)
        }
    }

    /// Whether the warning haptic plays as the message goes from `previousMessage` to `newMessage`: when one appears or
    /// another replaces it, not when it is dismissed or set again to the same words.
    static func playsWarning(from previousMessage: String?, to newMessage: String?) -> Bool {
        newMessage != nil && newMessage != previousMessage
    }

    /// The message's first sentence and the sentences after it. A sentence ends at a period,
    /// question mark or exclamation mark followed by a space, so a file name such as
    /// “Lecture.md” inside a sentence does not end it.
    static func parts(of message: String) -> (title: String, detail: String) {
        let trimmedMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let sentenceEnd = trimmedMessage.range(of: #"[.?!](?=\s)"#, options: .regularExpression) else {
            return (trimmedMessage, "")
        }
        let title = String(trimmedMessage[..<sentenceEnd.upperBound])
        let detail = trimmedMessage[sentenceEnd.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        return (title, detail)
    }
}

extension View {
    func messageAlert(_ message: Binding<String?>, dismiss: @escaping () -> Void = {}) -> some View {
        modifier(MessageAlert(message: message, dismiss: dismiss))
    }
}

/// Something that happened as asked but not quite as expected, such as a file moved to the
/// vault's trash folder because the storage has no system trash: a banner over the top of
/// the document that stays until it is dismissed or another document is opened, rather than
/// an alert that stops the work.
struct NoticeBanner: View {
    @Binding var notice: String?

    /// The room under the notice's last line. The text lines up with the Dismiss button's baseline, which leaves about this
    /// much above its first line; the same below its last line keeps a notice of three or four lines off the banner's edge
    /// (it sat on it, 2026-12-18), and a one-line notice stays inside the button's height, so its banner keeps its size.
    #if os(macOS)
    static let textBottomMargin: CGFloat = 6
    #else
    static let textBottomMargin: CGFloat = 10
    #endif

    var body: some View {
        // The banner slides in from the top and back out (a fade under Reduce Motion) with the control spring, as a menu
        // or a fold does, instead of cutting in over the document.
        ZStack { banner }
            .animation(GraphiteMotion.animation(for: .control), value: notice)
    }

    @ViewBuilder
    private var banner: some View {
        if let notice {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "info.circle").foregroundStyle(.secondary)
                Text(notice).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, Self.textBottomMargin)
                Button("Dismiss", systemImage: "xmark") { self.notice = nil }
                    .help("Dismiss")
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .tint(.secondary)
                    .frame(minWidth: GraphiteChrome.minimumTarget, minHeight: GraphiteChrome.minimumTarget)
            }
            .padding(.leading, 14).padding(.trailing, 4)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .frame(maxWidth: 560)
            .padding(12)
            .accessibilityElement(children: .contain)
            .transition(GraphiteMotion.slide(from: .top))
        }
    }
}
