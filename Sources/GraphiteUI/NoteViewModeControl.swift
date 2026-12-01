/**
 * File: NoteViewModeControl.swift
 * -------------------------------
 * Layer: UI
 * Description: The phone's three-way view control for a note: a book for Reading, an eye for Live Preview and
 *              `</>` for Source, always visible in the navigation bar with the current view marked, in place of one
 *              pencil that flipped between two of the three.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import SwiftUI

/// One of the control's three choices.
struct NoteViewModeSegment: Identifiable, Equatable {
    let mode: NoteViewMode
    /// What VoiceOver reads, and what the reading of the note is called elsewhere.
    let title: String
    let symbolName: String

    var id: NoteViewMode { mode }

    /// In the order Obsidian shows them: Reading, Live Preview, Source.
    static let all: [NoteViewModeSegment] = [
        NoteViewModeSegment(mode: .reading, title: "Reading", symbolName: "book"),
        NoteViewModeSegment(mode: .livePreview, title: "Live Preview", symbolName: "eye"),
        NoteViewModeSegment(mode: .source, title: "Source", symbolName: "chevron.left.forwardslash.chevron.right")
    ]

    /// The segment for a view mode.
    static func segment(for mode: NoteViewMode) -> NoteViewModeSegment {
        all.first { $0.mode == mode } ?? all[1]
    }
}

/// Where the note's view is chosen. On a phone it is this control in the navigation bar; the iPad and the Mac keep the
/// Write toggle, and the view picker in the More menu.
enum NoteViewModeControlPlacement {
    /// Whether a note shows the three-way control: a phone, in a compact width.
    static func showsThreeWayControl(isPhone: Bool, horizontalSizeClass: UserInterfaceSizeClass?) -> Bool {
        isPhone && horizontalSizeClass == .compact
    }
}

/// Three buttons side by side, each a touch area of 44 points, the current one on a pill of the accent that slides to
/// the one chosen. A choice already current does nothing.
struct NoteViewModeControl: View {
    let mode: NoteViewMode
    let choose: (NoteViewMode) -> Void
    @Environment(\.accent) private var accent
    @Namespace private var selectionNamespace

    /// The width and height of each button: Apple's smallest comfortable touch target.
    static let segmentSize: CGFloat = 44

    var body: some View {
        HStack(spacing: 0) {
            ForEach(NoteViewModeSegment.all) { segment in
                let isSelected = segment.mode == mode
                Button { select(segment.mode) } label: {
                    Image(systemName: segment.symbolName)
                        .font(.system(size: 16, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? accent : Color.secondary)
                        .frame(width: Self.segmentSize, height: Self.segmentSize)
                        .background {
                            if isSelected {
                                Capsule().fill(accent.opacity(0.16))
                                    .padding(.vertical, 6)
                                    .matchedGeometryEffect(id: "selection", in: selectionNamespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(segment.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("noteViewMode.\(segment.title)")
                // The navigation bar keeps its size at the accessibility text sizes; a long press shows the choice large.
                .accessibilityShowsLargeContentViewer { Label(segment.title, systemImage: segment.symbolName) }
            }
        }
        .sensoryFeedback(HapticMoment.selection.sensoryFeedback, trigger: mode)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("View")
        .accessibilityIdentifier("noteViewModeControl")
    }

    private func select(_ newMode: NoteViewMode) {
        guard newMode != mode else { return }
        withAnimation(GraphiteMotion.animation(for: .control)) { choose(newMode) }
    }
}
