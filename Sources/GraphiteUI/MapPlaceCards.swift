/**
 * File: MapPlaceCards.swift
 * -------------------------
 * Layer: UI
 * Description: The card of a pin that stands for several notes at one place: it pages through them with a swipe, says
 *              which one it shows ("1 of 3"), and has arrows for a pointer and an adjustable action for VoiceOver.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// Pages through the notes at one place: a swipe goes to the next or the previous one, the arrows do the same for a
/// pointer, and "2 of 3" says where the card is. A place with one note shows its page alone.
struct MapPlaceCardPager<Page: View>: View {
    let count: Int
    /// The page shown, from 0.
    @Binding var pageNumber: Int
    /// Closes the card, from a button at the end of the arrows' row; nil when the pages have their own.
    var close: (() -> Void)? = nil
    let page: (Int) -> Page

    /// How far the page follows a sideways drag, in points.
    @State private var dragOffset: CGFloat = 0
    /// The pages' width, which the next and the previous one stand beside the shown one at.
    @State private var pageWidth: CGFloat = 0
    /// The way the last turn went, +1 to the next note.
    @State private var turnDirection = 1
    /// A drag this far, or flung this far, turns the page.
    private static var turningDistance: CGFloat { 50 }
    private static var flingDistance: CGFloat { 140 }
    private static var pageSpacing: CGFloat { 16 }
    /// The most a page is pulled where there is no page to come.
    private static var rubberBandCeiling: CGFloat { 48 }
    /// From one page's place to the next one's.
    private var pageStride: CGFloat { pageWidth + Self.pageSpacing }

    /// The page shown, always one the place has: the card is drawn for another place with fewer notes before its owner
    /// goes back to the first page, and the pages ask their notes by number.
    private var shownPageNumber: Int { min(max(pageNumber, 0), max(count - 1, 0)) }

    var body: some View {
        if count <= 1 {
            page(0)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                pageControls
                // Not a paging scroll view: a horizontal scroll view takes all the height offered over the map, and the
                // material's secondary text inside it drew invisibly. The pages beside the shown one are laid out next to
                // it instead, so the next note is under the finger.
                ZStack(alignment: .topLeading) {
                    ForEach(pagesBesideTheShownOne, id: \.self) { number in
                        page(number)
                            .offset(x: CGFloat(number - shownPageNumber) * pageStride + dragOffset)
                            .allowsHitTesting(number == shownPageNumber)
                            .accessibilityHidden(number != shownPageNumber)
                            // A page that joins or leaves travels with the others, outside the card.
                            .transition(.offset(x: CGFloat(turnDirection) * (number > shownPageNumber ? pageStride : -pageStride)))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.width } action: { width in pageWidth = width }
                .clipped()
                .contentShape(Rectangle())
                .gesture(swipe)
            }
            .accessibilityElement(children: .contain)
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: turn(by: 1)
                case .decrement: turn(by: -1)
                @unknown default: break
                }
            }
        }
    }

    /// The shown page, with the ones before and after it once the card knows how wide they are.
    private var pagesBesideTheShownOne: [Int] {
        guard pageWidth > 0 else { return [shownPageNumber] }
        return Array(max(shownPageNumber - 1, 0)...min(shownPageNumber + 1, count - 1))
    }

    /// A sideways drag moves the pages with the finger, against a rubber band where there is no page to come; let go
    /// far enough, or flung, it turns to the next or the previous note at the finger's speed. An up or down drag is left
    /// alone.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { drag in
                guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                let hasPageThatWay = drag.translation.width < 0 ? shownPageNumber < count - 1 : shownPageNumber > 0
                dragOffset = hasPageThatWay ? drag.translation.width
                    : GestureMotion.rubberBand(overshoot: drag.translation.width, ceiling: Self.rubberBandCeiling)
            }
            .onEnded { drag in
                let distance = drag.translation.width
                let flung = drag.predictedEndTranslation.width
                let step = (distance < -Self.turningDistance || flung < -Self.flingDistance) ? 1
                    : (distance > Self.turningDistance || flung > Self.flingDistance) ? -1 : 0
                let newNumber = min(max(shownPageNumber + step, 0), count - 1)
                let travel = CGFloat(shownPageNumber - newNumber) * pageStride
                let speed = GestureMotion.relativeVelocity(velocity: CGVector(dx: drag.velocity.width, dy: 0),
                                                           from: CGPoint(x: dragOffset, y: 0), to: CGPoint(x: travel, y: 0))
                if newNumber != shownPageNumber { turnDirection = newNumber > shownPageNumber ? 1 : -1 }
                withAnimation(GraphiteMotion.thrown(relativeVelocity: speed)) {
                    dragOffset = 0
                    if newNumber != shownPageNumber { pageNumber = newNumber }
                }
            }
    }

    private var pageControls: some View {
        HStack(spacing: 10) {
            Image(systemName: "mappin.and.ellipse").foregroundStyle(.secondary).accessibilityHidden(true)
            Text(Self.positionText(pageNumber: shownPageNumber, count: count))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Spacer(minLength: 0)
            Button("Previous Note", systemImage: "chevron.left") { turn(by: -1) }
                .help("Previous Note")
                .disabled(shownPageNumber == 0)
            Button("Next Note", systemImage: "chevron.right") { turn(by: 1) }
                .help("Next Note")
                .disabled(shownPageNumber >= count - 1)
            if let close {
                Button("Close", systemImage: "xmark.circle.fill", action: close)
                    .help("Close")
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .font(.callout)
    }

    private func turn(by step: Int) {
        let newNumber = min(max(shownPageNumber + step, 0), count - 1)
        guard newNumber != shownPageNumber else { return }
        turnDirection = newNumber > shownPageNumber ? 1 : -1
        withAnimation(GraphiteMotion.commandAnimation(for: .control)) { pageNumber = newNumber }
    }

    /// "2 of 3": the page shown, counted from 1, and how many notes are at the place.
    static func positionText(pageNumber: Int, count: Int) -> String {
        "\((pageNumber + 1).formatted()) of \(count.formatted())"
    }
}

/// The card of the Map panel's and the vault map's pins: a note's name, its folder and Open. Several notes at one place
/// page through it; a place with one note opens the note at a tap, as before, and shows no card.
struct NotesMapPlaceCard: View {
    let paths: [VaultPath]
    let title: (VaultPath) -> String
    let open: (VaultPath) -> Void
    let close: () -> Void
    @Environment(\.accent) private var accent
    @State private var pageNumber = 0

    var body: some View {
        MapPlaceCardPager(count: paths.count, pageNumber: $pageNumber, close: close) { number in
            notePage(paths[number])
        }
        .padding(14)
        .frame(maxWidth: 360, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: GraphiteChrome.menuCornerRadius))
        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
        .onChange(of: paths) { _, _ in pageNumber = 0 }
    }

    private func notePage(_ path: VaultPath) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                open(path)
            } label: {
                Text(title(path)).font(.headline).foregroundStyle(.tint).lineLimit(2).multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)
            if let folder = path.parentFolderDisplayText {
                Label(folder, systemImage: "folder").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Button("Open Note", systemImage: "arrow.up.forward.square") { open(path) }
                .buttonStyle(.borderedProminent)
                .tint(accent)
                .controlSize(.small)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The card of the place chosen on the vault's or the sidebar's map, over the map's bottom while `paths` is set. It
/// closes when `closingWhenChanged` changes, such as another note opened or another filter: a card is for the notes it
/// was opened on.
struct NotesMapPlaceCardOverlay: ViewModifier {
    @Binding var paths: [VaultPath]?
    /// Whether the new-note card has the map's bottom; the place's card is then at the top rather than over it.
    var isBottomTaken = false
    let padding: CGFloat
    let closingWhenChanged: [AnyHashable]
    let open: (VaultPath) -> Void

    func body(content: Content) -> some View {
        content
            .overlay(alignment: isBottomTaken ? .top : .bottom) {
                if let shownPaths = paths {
                    NotesMapPlaceCard(paths: shownPaths, title: { path in path.stem }, open: open, close: { paths = nil })
                        .padding(padding)
                }
            }
            .onChange(of: closingWhenChanged) { _, _ in paths = nil }
    }
}

private extension VaultPath {
    /// The folder a note is in, for its card; nil at the vault's top.
    var parentFolderDisplayText: String? {
        let components = rawValue.split(separator: "/")
        guard components.count > 1 else { return nil }
        return components.dropLast().joined(separator: "/")
    }
}
