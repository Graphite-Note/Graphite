/**
 * File: NoteOutlineSection.swift
 * ------------------------------
 * Layer: UI
 * Description: The Outline panel's headings, each heading with headings nested under it shown with a chevron that folds
 *              them, and Collapse All and Expand All in the section's header, as Obsidian's outline has.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore

extension NoteLinksInspector {
    /// A heading as the outline's folding knows it: by what it reads and which of those it is, which an edit above it
    /// does not change, unlike its place in the list.
    struct OutlineHeadingKey: Hashable, Sendable {
        let anchor: String
        let occurrence: Int
    }

    /// A heading the outline shows, and whether the headings after it are nested in it.
    struct VisibleOutlineHeading: Identifiable, Sendable {
        let heading: OutlineHeading
        let hasNestedHeadings: Bool
        var id: Int { heading.id }
    }

    /// The headings shown while those in `collapsed` are folded, as flat rows (a disclosure group per heading laid out
    /// in square time on the Mac, as the Tags view did): a folded heading hides every heading after it up to the next
    /// one at its level or above. A heading is nested in the one before it when its level is deeper.
    nonisolated static func visibleOutlineHeadings(of outline: [OutlineHeading], collapsed: Set<OutlineHeadingKey>) -> [VisibleOutlineHeading] {
        var rows: [VisibleOutlineHeading] = []
        var hidingBelowLevel: Int?
        for (headingIndex, heading) in outline.enumerated() {
            if let foldedLevel = hidingBelowLevel {
                if heading.level > foldedLevel { continue }
                hidingBelowLevel = nil
            }
            let hasNestedHeadings = headingIndex + 1 < outline.count && outline[headingIndex + 1].level > heading.level
            rows.append(VisibleOutlineHeading(heading: heading, hasNestedHeadings: hasNestedHeadings))
            if hasNestedHeadings, collapsed.contains(heading.key) { hidingBelowLevel = heading.level }
        }
        return rows
    }

    /// Every heading that has headings nested in it: what Collapse All folds.
    nonisolated static func foldableOutlineHeadings(of outline: [OutlineHeading]) -> Set<OutlineHeadingKey> {
        Set(outline.indices.dropLast().filter { headingIndex in outline[headingIndex + 1].level > outline[headingIndex].level }
            .map { headingIndex in outline[headingIndex].key })
    }
}

extension NoteLinksInspector.OutlineHeading {
    var key: NoteLinksInspector.OutlineHeadingKey { NoteLinksInspector.OutlineHeadingKey(anchor: anchor, occurrence: occurrence) }
}

/// The Outline section: a row per heading shown, indented by its level, a chevron on those with nested headings, and a
/// button in the header that collapses or expands them all.
struct NoteOutlineSection<HeadingMenu: View>: View {
    let outline: [NoteLinksInspector.OutlineHeading]
    let notePartsAreRead: Bool
    /// The headings folded, kept by the inspector while the note is shown.
    @Binding var collapsed: Set<NoteLinksInspector.OutlineHeadingKey>
    let jumpToHeading: (NoteLinksInspector.OutlineHeading) -> Void
    @ViewBuilder let headingMenu: (NoteLinksInspector.OutlineHeading) -> HeadingMenu

    private static var indentWidth: CGFloat { 14 }
    private static var chevronWidth: CGFloat { 16 }

    var body: some View {
        let foldable = NoteLinksInspector.foldableOutlineHeadings(of: outline)
        Section {
            if outline.isEmpty && notePartsAreRead { Text("No headings").foregroundStyle(.secondary) }
            ForEach(NoteLinksInspector.visibleOutlineHeadings(of: outline, collapsed: collapsed)) { row in
                headingRow(row)
            }
        } header: {
            HStack {
                Text("Outline")
                Spacer(minLength: 4)
                if !foldable.isEmpty { collapseAllButton(foldable: foldable) }
            }
        }
    }

    /// Collapse All while any foldable heading is open, Expand All once all are folded, as Obsidian's outline toggles.
    private func collapseAllButton(foldable: Set<NoteLinksInspector.OutlineHeadingKey>) -> some View {
        let allFolded = foldable.isSubset(of: collapsed)
        let title = allFolded ? "Expand All" : "Collapse All"
        return Button {
            withAnimation(GraphiteMotion.animation(for: .control)) { collapsed = allFolded ? [] : foldable }
        } label: {
            Image(systemName: allFolded ? "rectangle.expand.vertical" : "rectangle.compress.vertical")
        }
        .buttonStyle(.borderless)
        .help(title)
        .accessibilityLabel(title)
    }

    private func headingRow(_ row: NoteLinksInspector.VisibleOutlineHeading) -> some View {
        let heading = row.heading
        let isFolded = collapsed.contains(heading.key)
        return HStack(spacing: 2) {
            if row.hasNestedHeadings {
                Button { toggleFolding(of: heading) } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(GraphiteChrome.explanatoryText)
                        .rotationEffect(.degrees(isFolded ? 0 : 90))
                        .frame(width: Self.chevronWidth, height: Self.chevronWidth)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(heading.shownText)
                .accessibilityValue(isFolded ? "Collapsed" : "Expanded")
                .accessibilityHint("Shows or hides the headings under this heading")
            } else {
                // An empty slot where a heading with nested headings has its chevron, so headings of a level line up.
                Color.clear.frame(width: Self.chevronWidth, height: 1)
            }
            InspectorPlainRow(action: { jumpToHeading(heading) }) {
                // Headings read as text, as in Obsidian's outline, not as tinted links, without their Markdown and with
                // their formulas drawn.
                OutlineHeadingText(parts: heading.shownParts).lineLimit(2)
                    .interfaceFont(.callout, weight: heading.level == 1 ? .semibold : nil)
                    // Not `Color.primary`: on the panel's glass a formula in it, which is a shape, came out far darker than text.
                    .foregroundStyle(heading.level <= 2 ? Color(MarkdownTextStyler.primaryTextColor) : GraphiteChrome.explanatoryText)
            }
            // A drawn formula has no words: VoiceOver reads its source, as before it was drawn.
            .accessibilityLabel(heading.shownText)
            .contextMenu { headingMenu(heading) }
        }
        .padding(.leading, CGFloat(heading.level - 1) * Self.indentWidth)
    }

    private func toggleFolding(of heading: NoteLinksInspector.OutlineHeading) {
        withAnimation(GraphiteMotion.animation(for: .control)) {
            if collapsed.contains(heading.key) { collapsed.remove(heading.key) } else { collapsed.insert(heading.key) }
        }
    }
}
