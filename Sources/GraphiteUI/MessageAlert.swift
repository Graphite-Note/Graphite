/**
 * File: MessageAlert.swift
 * ------------------------
 * Layer: UI
 * Description: The alert for an error message, its title the message's first sentence, and the banner for a notice over
 *              the top of the document.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 23/12/2026
 */

import GraphiteCore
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
        .sensoryFeedback(HapticMoment.warning.sensoryFeedback, trigger: message) { _, newMessage in newMessage != nil }
    }

    /// The message's first sentence and the sentences after it. A sentence ends at a period, question mark or exclamation
    /// mark followed by a space, so “Lecture.md” inside a sentence does not end it, and at a line's end, where a list
    /// begins. What a pair of quotation marks holds is a name, whatever is written in it: “1. Introduction.md” ends nothing.
    static func parts(of message: String) -> (title: String, detail: String) {
        let trimmedMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let sentenceEnd = firstSentenceEnd(in: trimmedMessage) else { return (trimmedMessage, "") }
        let title = String(trimmedMessage[..<sentenceEnd])
        let detail = trimmedMessage[sentenceEnd...].trimmingCharacters(in: .whitespacesAndNewlines)
        return (title, detail)
    }

    /// Where the first sentence of `message` ends; nil when the message is one sentence.
    private static func firstSentenceEnd(in message: String, skipsQuotedNames: Bool = true) -> String.Index? {
        var openQuotationCount = 0
        var position = message.startIndex
        while position < message.endIndex {
            let character = message[position]
            let next = message.index(after: position)
            if skipsQuotedNames, "“«".contains(character) { openQuotationCount += 1 }
            if skipsQuotedNames, "”»".contains(character) { openQuotationCount = max(openQuotationCount - 1, 0) }
            if openQuotationCount == 0 {
                if character.isNewline { return position }
                if ".?!".contains(character), next < message.endIndex, message[next].isWhitespace { return next }
            }
            position = next
        }
        // A name with a quotation mark of its own can leave a pair open to the end: then the marks count for nothing.
        return openQuotationCount > 0 ? firstSentenceEnd(in: message, skipsQuotedNames: false) : nil
    }
}

extension View {
    func messageAlert(_ message: Binding<String?>, dismiss: @escaping () -> Void = {}) -> some View {
        modifier(MessageAlert(message: message, dismiss: dismiss))
    }
}

/// Something that happened as asked but not quite as expected, such as a file moved to the
/// vault's trash folder because the storage has no system trash: a banner over the top of
/// the document, rather than an alert that stops the work. It leaves by itself once there was time to read it, or
/// earlier when it is dismissed or another document is opened. It stays while VoiceOver is on or a pointer rests on it.
struct NoticeBanner: View {
    @Binding var notice: String?
    var clock: any ApplicationClock = LiveApplicationClock()
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    @State private var isPointerOver = false

    /// How long a notice stays: time to see it, and to read it slowly, at 150 words a minute.
    static func shownTime(for notice: String) -> Duration {
        let wordCount = notice.split(whereSeparator: \.isWhitespace).count
        return .seconds(4) + .milliseconds(400) * wordCount
    }

    /// What the wait starts again for.
    private struct LeavingWait: Equatable {
        let notice: String?
        let isHeld: Bool
    }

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
            .task(id: LeavingWait(notice: notice, isHeld: isVoiceOverOn || isPointerOver)) {
                guard let shownNotice = notice, !isVoiceOverOn, !isPointerOver else { return }
                do { try await clock.sleep(for: Self.shownTime(for: shownNotice)) } catch { return } // Dismissed, replaced or held.
                if notice == shownNotice { notice = nil }
            }
            .onChange(of: notice == nil) { _, isGone in if isGone { isPointerOver = false } }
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
            .onHover { isInside in isPointerOver = isInside }
            .accessibilityElement(children: .contain)
            .transition(GraphiteMotion.slide(from: .top))
        }
    }
}
