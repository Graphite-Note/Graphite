/**
 * File: NoteTitleAddRow.swift
 * ---------------------------
 * Layer: UI
 * Description: The phone's row of Add Emoji, Add Cover and Add Details under a note's title in Live Preview and Source
 *              mode, one tap each, shown for a new note or while the cursor is at the note's start.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import SwiftUI
import GraphiteCore

/// The buttons of what the note does not have yet (`NoteAdditionOffer`). Add Cover is a menu of where the picture
/// comes from, one level deep. Once shown for a note the row stays until everything is added, so the text does not
/// move up and down as the cursor leaves the note's start.
struct NoteTitleAddRow: View {
    let session: MarkdownSession
    let actions: NoteAdditionActions
    /// Tells the text view how much room the row takes under the title, zero while it is hidden.
    let reportHeight: (CGFloat) -> Void
    @State private var hasInvited = false
    /// The note has its emoji, cover and details: the row has nothing left to offer and stops following the note.
    @State private var isSettled = false
    @State private var offerCache = NoteAdditionOfferCache()

    /// Each button's touch area, Apple's minimum.
    static let buttonHeight: CGFloat = 44
    /// The room on each side of a button's label; the row starts this far before the text, so the first icon lines up
    /// with the title.
    static let labelInset: CGFloat = 8

    var body: some View {
        // A view of no height stays while the row is hidden, so its height is reported as zero.
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 0)
            if !isSettled { offeredRow }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in proxy.size.height } action: { height in reportHeight(height) }
    }

    /// The buttons, once the note invites them. The cursor and the keyboard are read only until then; after it, only
    /// the frontmatter matters, and nothing once everything is added.
    @ViewBuilder private var offeredRow: some View {
        let offers = offerCache.offers(inNoteText: session.text)
        let invites = hasInvited
            || NoteAdditionOffer.invitesAdditions(noteText: session.text, selection: session.selection, isTyping: session.isTyping)
        VStack(alignment: .leading, spacing: 0) {
            if invites && !offers.isEmpty {
                WrappingRowLayout(horizontalSpacing: 2, verticalSpacing: 0) {
                    ForEach(offers, id: \.self) { addition in button(for: addition) }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(.opacity)
            }
        }
        .animation(GraphiteMotion.animation(for: .control), value: offers)
        .onChange(of: invites, initial: true) { _, isInviting in if isInviting { hasInvited = true } }
        .onChange(of: offerCache.hasEverything, initial: true) { _, hasEverything in if hasEverything { isSettled = true } }
    }

    @ViewBuilder private func button(for addition: NoteAddition) -> some View {
        switch addition {
        case .emoji:
            Button(action: actions.addEmoji) { label(for: addition) }.buttonStyle(.plain)
        case .details:
            Button(action: actions.addDetails) { label(for: addition) }.buttonStyle(.plain)
        case .cover:
            Menu {
                ForEach(NoteCoverSource.allCases) { source in
                    Button(source.title, systemImage: source.systemImage) { actions.addCover(source) }
                }
            } label: { label(for: addition) }
            .buttonStyle(.plain)
        }
    }

    private func label(for addition: NoteAddition) -> some View {
        HStack(spacing: 5) {
            Image(systemName: addition.systemImage)
            Text(addition.title)
        }
        .lineLimit(1)
        .padding(.horizontal, Self.labelInset)
        .frame(minHeight: Self.buttonHeight)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The offers of the note's last frontmatter, so typing in the note's text does not parse its YAML again.
final class NoteAdditionOfferCache {
    private var frontmatter: String?
    private var cachedOffers: [NoteAddition] = []
    /// The note has its emoji, cover and details, read from a frontmatter whose YAML parses.
    private(set) var hasEverything = false

    func offers(inNoteText noteText: String) -> [NoteAddition] {
        let source = noteText as NSString
        let currentFrontmatter = source.substring(to: FrontmatterLocator.length(in: source))
        if currentFrontmatter != frontmatter {
            frontmatter = currentFrontmatter
            cachedOffers = NoteAdditionOffer.offered(inNoteText: currentFrontmatter)
            hasEverything = cachedOffers.isEmpty && NoteAdditionOffer.hasReadableProperties(inFrontmatter: currentFrontmatter)
        }
        return cachedOffers
    }
}

#if canImport(UIKit)
import UIKit

/// The row's host, a subview of the note's text view placed under the inline title (`MarkdownTextView.titleAccessory`).
final class NoteTitleAddRowHost: UIHostingController<NoteTitleAddRow> {
    /// The row for `session`, hosted under the title of `textView`, which makes room for its height.
    static func make(session: MarkdownSession, actions: NoteAdditionActions, textView: MarkdownTextView) -> NoteTitleAddRowHost {
        let host = NoteTitleAddRowHost(rootView: NoteTitleAddRow(session: session, actions: actions) { [weak textView] height in
            textView?.titleAccessoryHeight = height
        })
        host.view.backgroundColor = .clear
        host.sizingOptions = []
        host.safeAreaRegions = []
        return host
    }

    func update(session: MarkdownSession, actions: NoteAdditionActions, textView: MarkdownTextView) {
        rootView = NoteTitleAddRow(session: session, actions: actions) { [weak textView] height in textView?.titleAccessoryHeight = height }
    }
}
#endif
