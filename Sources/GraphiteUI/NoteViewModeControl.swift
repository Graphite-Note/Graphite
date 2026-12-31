/**
 * File: NoteViewModeControl.swift
 * -------------------------------
 * Layer: UI
 * Description: The three-way view control for a note on the iPhone, the iPad and the Mac: a book for Reading, a page
 *              with a pen for Live Preview and `</>` for Source, always visible in the window's bar with the current view marked,
 *              in place of one pencil that flipped between two of the three. The pill moves to the segment under the
 *              finger at touch-down; the note's view follows when the finger lifts. The Mac draws it at its own size.
 *              The page with a pen is drawn smaller and moved so its page is level with the book and `</>`. On the
 *              Mac the control keeps room at its ends, so the pill sits inside the toolbar's glass with an even gap.
 *
 * Authors: Bahey Shalash
 * Version: 0.9
 * Date: 31/12/2026
 */

import SwiftUI
#if os(macOS)
import AppKit
#endif

/// One of the control's three choices.
struct NoteViewModeSegment: Identifiable, Equatable {
    let mode: NoteViewMode
    /// What VoiceOver reads, and what the reading of the note is called elsewhere.
    let title: String
    let symbolName: String
    /// The symbol's size against the others': a page is taller than a book or `</>` at the same point size.
    var symbolScale: CGFloat = 1
    /// How far the symbol is moved, in parts of its point size, so its ink sits where the others' does.
    var symbolOffset: CGSize = .zero

    var id: NoteViewMode { mode }

    /// In the order Obsidian shows them: Reading, Live Preview, Source.
    static let all: [NoteViewModeSegment] = [
        NoteViewModeSegment(mode: .reading, title: "Reading", symbolName: "book"),
        // Not an eye, which other apps use for viewing only (reported on #220), and not a pencil alone, which the Apple
        // Pencil's tools use. At the others' size its page stood 1.6 pt above the book in a 44 pt segment and was taller,
        // with the pencil's tip below it (reported 2026-12-10). Drawn at 14 of 16 pt, the page is the book's height;
        // moved down a tenth of the point size, it is level with the book, only the pencil's tip below; moved a little
        // left, the pencil does not pull it off centre.
        NoteViewModeSegment(mode: .livePreview, title: "Live Preview", symbolName: "long.text.page.and.pencil",
                            symbolScale: 0.875, symbolOffset: CGSize(width: -0.04, height: 0.10)),
        NoteViewModeSegment(mode: .source, title: "Source", symbolName: "chevron.left.forwardslash.chevron.right")
    ]

    /// The segment for a view mode.
    static func segment(for mode: NoteViewMode) -> NoteViewModeSegment {
        all.first { $0.mode == mode } ?? all[1]
    }
}

/// What the control shows while a finger is on it. A segmented choice answers at touch-down, as the system's own does:
/// the pill moves to the segment under the finger at once, before the note's view, which takes 100 to 280 ms to build,
/// changes when the finger lifts. A finger that slides off a segment takes the pill back.
struct NoteViewModeControlTouch: Equatable {
    /// The segment a finger is on, from touch-down until it lifts or slides off.
    private(set) var pressedMode: NoteViewMode?
    /// The segment chosen when the finger lifted, shown until the note's view is that one.
    private(set) var chosenMode: NoteViewMode?

    /// The segment the pill marks while the note shows `currentMode`.
    func displayedMode(currentMode: NoteViewMode) -> NoteViewMode {
        chosenMode ?? pressedMode ?? currentMode
    }

    /// A finger came onto `mode`'s segment, or left it.
    mutating func pressChanged(on mode: NoteViewMode, isPressed: Bool) {
        if isPressed {
            pressedMode = mode
        } else if pressedMode == mode {
            pressedMode = nil
        }
    }

    /// The finger lifted on `mode`'s segment, or VoiceOver or the keyboard chose it: the pill stays there while the note
    /// switches.
    mutating func choose(_ mode: NoteViewMode) {
        chosenMode = mode
    }

    /// The note's view changed, by this control or another way: the pill follows the note again.
    mutating func noteViewModeChanged() {
        chosenMode = nil
    }
}

/// Three buttons side by side, each a touch area of 44 points, the current one on a pill of the accent that slides to
/// the one chosen. A choice already current does nothing.
struct NoteViewModeControl: View {
    let mode: NoteViewMode
    let choose: (NoteViewMode) -> Void
    @Environment(\.accent) private var accent
    @State private var touch = NoteViewModeControlTouch()
    /// How many times a segment was chosen by a touch or a key: the haptic follows this, not `mode`, which a switch made
    /// by a command, a deep link or a restored note also changes.
    @State private var chosenSegmentCount = 0

    /// The width and height of each button: Apple's smallest comfortable touch target, and on the Mac the height of a
    /// toolbar's buttons, as the same control at the pointer's density.
    #if os(macOS)
    static let segmentSize: CGFloat = 30
    static let symbolSize: CGFloat = 13
    /// The room at each end of the control. The Mac toolbar's glass is 35 points high around the control's 30 and hugs
    /// its width, so the pill, 26 points high, had 4.5 points above and below it and none at the ends: it touched the
    /// glass's rounded end (reported 2026-12-10). The same 4.5 points at each end keep the pill concentric with it.
    static let endInset: CGFloat = 4.5
    #else
    static let segmentSize: CGFloat = 44
    static let symbolSize: CGFloat = 16
    /// The bar's glass group keeps its own room around its items on the iPhone and the iPad.
    static let endInset: CGFloat = 0
    #endif

    var body: some View {
        let displayedMode = touch.displayedMode(currentMode: mode)
        HStack(spacing: 0) {
            ForEach(NoteViewModeSegment.all) { segment in
                let isSelected = segment.mode == mode
                let isMarked = segment.mode == displayedMode
                Button { select(segment.mode) } label: {
                    NoteViewModeSymbol(segment: segment, pointSize: Self.symbolSize, weight: isMarked ? .semibold : .regular)
                        // The others in the explanatory grey: the secondary grey was 2.9:1 on the bar's glass (2026-12-04).
                        .foregroundStyle(isMarked ? accent : GraphiteChrome.explanatoryText)
                        .frame(width: Self.segmentSize, height: Self.segmentSize)
                        .contentShape(Rectangle())
                }
                .buttonStyle(NoteViewModeSegmentStyle(mode: segment.mode) { pressedMode, isPressed in
                    withAnimation(GraphiteMotion.animation(for: .control)) { touch.pressChanged(on: pressedMode, isPressed: isPressed) }
                })
                .pointerHoverHighlight(in: Capsule())
                .accessibilityLabel(segment.title)
                // Its sentence as the tooltip and the VoiceOver hint, and a bubble while a finger holds it.
                .explained(ControlExplanation.viewMode(segment.mode))
                .gettingStartedTip(GettingStartedStep.viewMode(segment.mode), arrowEdge: .top)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("noteViewMode.\(segment.title)")
                // The navigation bar keeps its size at the accessibility text sizes; a long press shows the choice large.
                .accessibilityShowsLargeContentViewer { Label(segment.title, systemImage: segment.symbolName) }
            }
        }
        // One pill behind the three, moved to the marked segment. A matched geometry effect in the window's bar made
        // SwiftUI draw again inside its own update when a note gave up the keyboard as its pane changed, which stopped
        // the app (a tab switched or the window split while typing, EditingContinuityTests).
        .background(alignment: .leading) {
            Capsule().fill(accent.opacity(0.16))
                .padding(.vertical, Self.segmentSize > 36 ? 6 : 2)
                .frame(width: Self.segmentSize, height: Self.segmentSize)
                .offset(x: Self.segmentSize * CGFloat(NoteViewModeSegment.all.firstIndex { segment in segment.mode == displayedMode } ?? 0))
        }
        .padding(.horizontal, Self.endInset)
        .sensoryFeedback(HapticMoment.selection.sensoryFeedback, trigger: chosenSegmentCount)
        .onChange(of: mode) { touch.noteViewModeChanged() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("View")
        .accessibilityIdentifier("noteViewModeControl")
        // The tour starts here, the first time a note shows, and ends here saying that a held button explains itself.
        .gettingStartedTip(.holdForHelp, arrowEdge: .top)
        .startsGettingStartedTour()
    }

    private func select(_ newMode: NoteViewMode) {
        guard newMode != mode else { return }
        chosenSegmentCount += 1
        // Only the pill slides. The note's switch is not animated: inside the pill's animation SwiftUI cross-faded the
        // reading view and the editor, two layouts of the same text that do not line up, so both showed half
        // transparent and offset for the animation's length (seen on the Mac, 2026-12-12).
        withAnimation(GraphiteMotion.animation(for: .control)) { touch.choose(newMode) }
        choose(newMode)
    }
}

/// A segment's symbol at `pointSize`, scaled and moved by the segment so the three symbols' ink lines up.
struct NoteViewModeSymbol: View {
    let segment: NoteViewModeSegment
    let pointSize: CGFloat
    var weight: Font.Weight = .regular

    var body: some View {
        symbol.offset(x: pointSize * segment.symbolOffset.width, y: pointSize * segment.symbolOffset.height)
    }

    /// By name, or on the Mac as an image, which spares its toolbar the search for the name (`ToolbarSymbolLabel`).
    @ViewBuilder private var symbol: some View {
        #if os(macOS)
        let configuration = NSImage.SymbolConfiguration(pointSize: pointSize * segment.symbolScale, weight: Self.weights[weight] ?? .regular)
        if let image = NSImage(systemSymbolName: segment.symbolName, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) {
            Image(nsImage: image)
        } else {
            namedSymbol
        }
        #else
        namedSymbol
        #endif
    }

    private var namedSymbol: some View {
        Image(systemName: segment.symbolName).font(.system(size: pointSize * segment.symbolScale, weight: weight))
    }

    #if os(macOS)
    /// The weights the control and the tour's picture of it draw with.
    private static let weights: [Font.Weight: NSFont.Weight] = [.regular: .regular, .medium: .medium, .semibold: .semibold]
    #endif
}

/// A segment's button: drawn by its label alone, and telling the control when a finger lands on it or leaves it, which
/// the control shows before the button's action runs at the lift.
private struct NoteViewModeSegmentStyle: ButtonStyle {
    let mode: NoteViewMode
    let reportPress: (NoteViewMode, Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, isPressed in reportPress(mode, isPressed) }
    }
}
