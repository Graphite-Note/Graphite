/**
 * File: NoteTitleAddProperty.swift
 * --------------------------------
 * Layer: UI
 * Description: The phone's one quiet Add Property under a new note's title in Live Preview and Source mode, shown while
 *              the note has no Properties panel of its own. The icon and the cover are kinds of the Add Property sheet.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 29/12/2026
 */

import SwiftUI
import GraphiteCore

/// One secondary-coloured button under the title (`NoteTitleAddPropertyOffer`). Once shown for a note it stays until the
/// note has a frontmatter, whose Properties panel then offers Add Property itself, so the text does not move up and down as
/// the cursor leaves the note's start.
struct NoteTitleAddProperty: View {
    /// Held weakly: the row's hosting view can outlive its editor for a moment, and must not keep the closed note's session.
    private weak var session: MarkdownSession?
    /// Starts the new property's name field (`NoteAdditionActions.addDetails`, or the Mac's `EditorActions.addProperty`).
    let addProperty: () -> Void
    /// The Mac offers it under every title that has no Properties panel; the phone only under a new note's title.
    let isOfferedUnderEveryTitle: Bool
    /// Whether the note's vault is set to "Right-to-left": the button then stands at the right, as the Properties panel does.
    let runsFromRightToLeft: Bool
    /// Tells the text view how much room the button takes under the title, zero while it is hidden.
    let reportHeight: (CGFloat) -> Void
    @State private var hasInvited = false

    init(session: MarkdownSession, addProperty: @escaping () -> Void, isOfferedUnderEveryTitle: Bool = false, runsFromRightToLeft: Bool,
         reportHeight: @escaping (CGFloat) -> Void) {
        self.session = session
        self.addProperty = addProperty
        self.isOfferedUnderEveryTitle = isOfferedUnderEveryTitle
        self.runsFromRightToLeft = runsFromRightToLeft
        self.reportHeight = reportHeight
    }

    /// The button's touch area, Apple's minimum, and the Mac's control size on the Mac.
    static let buttonHeight: CGFloat = GraphiteChrome.minimumTarget
    /// The room on each side of the button's label; the button starts this far before the text, so its icon lines up
    /// with the title.
    static let labelInset: CGFloat = 8

    var body: some View {
        let noteText = session?.text ?? ""
        let hasFrontmatter = NoteTitleAddPropertyOffer.hasFrontmatter(noteText)
        let invites = !hasFrontmatter && (hasInvited || isOfferedUnderEveryTitle
            || NoteTitleAddPropertyOffer.isOffered(noteText: noteText, selection: session?.selection ?? NSRange(location: 0, length: 0),
                                                   isTyping: session?.isTyping ?? false,
                                                   isBesidePictures: session?.isCursorBesidePictures ?? false))
        // A view of no height stays while the button is hidden, so its height is reported as zero.
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 0)
            if invites {
                Button(action: addProperty) {
                    Label("Add Property", systemImage: "plus")
                        .font(.subheadline)
                        .foregroundStyle(GraphiteChrome.explanatoryText)
                        .lineLimit(1)
                        .padding(.horizontal, Self.labelInset)
                        .frame(minHeight: Self.buttonHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Adds an icon, a banner or another property")
                .transition(.opacity)
            }
        }
        .laidOutFromTheRight(runsFromRightToLeft)
        .frame(maxWidth: .infinity, alignment: .leading)
        // As large as the Properties panel's own Add Property: both follow every text size, the accessibility ones too.
        .animation(GraphiteMotion.animation(for: .control), value: invites)
        .onChange(of: invites, initial: true) { _, isInviting in if isInviting { hasInvited = true } }
        .onChange(of: hasFrontmatter) { _, hasOne in if hasOne { hasInvited = false } }
        .onGeometryChange(for: CGFloat.self) { proxy in proxy.size.height } action: { height in reportHeight(height) }
    }
}

#if canImport(UIKit)
import UIKit

/// The button's host, a subview of the note's text view placed under the inline title (`MarkdownTextView.titleAccessory`).
final class NoteTitleAddPropertyHost: UIHostingController<NoteTitleAddProperty> {
    /// The button for `session`, hosted under the title of `textView`, which makes room for its height.
    static func make(session: MarkdownSession, actions: NoteAdditionActions, textView: MarkdownTextView) -> NoteTitleAddPropertyHost {
        let host = NoteTitleAddPropertyHost(rootView: rootView(session: session, actions: actions, textView: textView))
        host.view.backgroundColor = .clear
        host.sizingOptions = []
        host.safeAreaRegions = []
        return host
    }

    func update(session: MarkdownSession, actions: NoteAdditionActions, textView: MarkdownTextView) {
        rootView = Self.rootView(session: session, actions: actions, textView: textView)
    }

    private static func rootView(session: MarkdownSession, actions: NoteAdditionActions, textView: MarkdownTextView) -> NoteTitleAddProperty {
        NoteTitleAddProperty(session: session, addProperty: actions.addDetails, runsFromRightToLeft: textView.runsFromRightToLeft) { [weak textView] height in
            textView?.titleAccessoryHeight = height
        }
    }
}
#endif
