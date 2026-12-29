/**
 * File: TabOverviewCard.swift
 * ---------------------------
 * Layer: UI
 * Description: One tab of the tab overview as a card: its thumbnail, name and close button; on the iPhone a swipe to
 *              the side closes it, as in Safari.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.2
 * Date: 28/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple
#if canImport(UIKit)
import UIKit
#endif

/// Whether a card swiped sideways closes: from where the finger would have taken it, not from where it stopped, so a
/// quick flick closes as surely as a long drag, and a slow drag back keeps the tab.
enum TabCardSwipe {
    /// The share of the card's width the swipe has to reach, projected.
    static let closingShare: Double = 0.5
    /// Below this the finger has hardly moved, whatever its speed.
    static let minimumTranslation: Double = 24

    static func closes(translation: Double, velocity: Double, cardWidth: Double) -> Bool {
        guard abs(translation) >= minimumTranslation, cardWidth > 0 else { return false }
        let projectedEnd = translation + GestureMotion.projectedDistance(velocity: velocity)
        // A flick back toward the middle keeps the card, however far it went.
        guard (projectedEnd < 0) == (translation < 0) else { return false }
        return abs(projectedEnd) >= cardWidth * closingShare
    }

    /// Where the card follows the finger: freely, with a rubber band past three quarters of the width.
    static func followedOffset(translation: Double, cardWidth: Double) -> Double {
        let limit = cardWidth * 0.75
        return GestureMotion.rubberBanded(translation, lower: -limit, upper: limit, ceiling: cardWidth * 0.25)
    }
}

struct TabOverviewCard: View {
    let tab: WorkspaceTab
    let title: String
    let folder: String?
    let thumbnail: CGImage?
    /// What the card shows until the tab has a thumbnail: the preview its file has in the library.
    let filePreview: LibraryTilePreview?
    let aspectRatio: CGFloat
    let isActive: Bool
    /// Whether a swipe sideways closes the card (the iPhone).
    var swipesToClose = false
    let show: () -> Void
    let close: () -> Void
    /// The close a swipe makes, which returns once the tab is closed or its file could not be saved.
    var closeBySwipe: (() async -> Void)?
    @Environment(\.accent) private var accent
    @Environment(\.displayScale) private var displayScale
    @Environment(\.noteIcons) private var noteIcons
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var swipeOffset: CGFloat = 0
    @State private var cardWidth: CGFloat = 0
    @State private var closeCount = 0

    private static let cornerRadiusPoints: CGFloat = 16

    private var symbol: String {
        tab.path.map { path in DocumentKind(path: path).systemImage } ?? (title == "New Tab" ? "plus.square" : "rectangle.on.rectangle")
    }

    var body: some View {
        // The close button is over the card, not in it: a button inside another's label
        // would not take its own clicks.
        ZStack(alignment: .topTrailing) {
            Button(action: show) {
                VStack(spacing: 8) {
                    preview
                    HStack(spacing: 5) {
                        if let noteIcon = tab.path.flatMap({ path in noteIcons?.icon(of: path) }) {
                            NoteIconImage(icon: noteIcon, pointSize: 12)
                        } else {
                            Image(systemName: symbol)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text(title)
                            .interfaceFont(.subheadline)
                            .fontWeight(isActive ? .semibold : .regular)
                            // A phone's card at the accessibility text sizes wraps the name: one line showed "Gar…".
                            .lineLimit(swipesToClose && dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                    }
                    .frame(maxWidth: .infinity)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(TabOverviewCardButtonStyle())
            .accessibilityIdentifier("tabOverviewCard")
            .accessibilityLabel(title)
            .accessibilityValue(folder.map { folder in folder.isEmpty ? "" : "In \(folder)" } ?? "")
            .accessibilityAddTraits(isActive ? .isSelected : [])
            .accessibilityAction(named: "Close", close)
            closeButton.padding(8)
        }
        .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.width } action: { width in cardWidth = width }
        .offset(x: swipeOffset)
        .opacity(cardWidth > 0 ? 1 - min(abs(swipeOffset) / cardWidth, 1) * 0.6 : 1)
        .modifier(SwipeToClose(isEnabled: swipesToClose, changed: swipeChanged, ended: swipeEnded))
        .sensoryFeedback(HapticMoment.commit.sensoryFeedback, trigger: closeCount)
    }

    private func swipeChanged(_ translation: CGFloat) {
        swipeOffset = TabCardSwipe.followedOffset(translation: translation, cardWidth: cardWidth)
    }

    private func swipeEnded(_ translation: CGFloat, _ velocity: CGFloat) {
        guard TabCardSwipe.closes(translation: translation, velocity: velocity, cardWidth: cardWidth) else {
            withAnimation(GraphiteMotion.animation(for: .thrown)) { swipeOffset = 0 }
            return
        }
        let end = (translation < 0 ? -1 : 1) * cardWidth * 1.3
        let relativeVelocity = GestureMotion.relativeVelocity(velocity: CGVector(dx: velocity, dy: 0), from: CGPoint(x: swipeOffset, y: 0),
                                                              to: CGPoint(x: end, y: 0))
        closeCount += 1
        withAnimation(GraphiteMotion.thrown(relativeVelocity: relativeVelocity)) { swipeOffset = end } completion: { closeAfterSwipe() }
    }

    /// A tab whose file could not be saved stays open, so its card comes back; a closed tab's card is gone by then.
    private func closeAfterSwipe() {
        guard let closeBySwipe else { return close() }
        Task {
            await closeBySwipe()
            withAnimation(GraphiteMotion.animation(for: .thrown)) { swipeOffset = 0 }
        }
    }

    private var preview: some View {
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadiusPoints, style: .continuous)
        return Color.clear
            .aspectRatio(aspectRatio, contentMode: .fit)
            .overlay(alignment: previewAlignment) { previewContent }
            .background(GraphiteChrome.barBackground)
            .clipShape(shape)
            .overlay { shape.strokeBorder(isActive ? accent : GraphiteChrome.hairline, lineWidth: isActive ? 3 : 1) }
            .shadow(color: .black.opacity(0.14), radius: 12, y: 5)
    }

    /// A picture wider than the card, such as one of a note while the keyboard is up, keeps the side a note's lines begin at.
    private var previewAlignment: Alignment {
        tab.path.map { path in DocumentKind(path: path) } == .markdown ? .topLeading : .top
    }

    @ViewBuilder private var previewContent: some View {
        if let thumbnail {
            Image(decorative: thumbnail, scale: 1)
                .resizable()
                .scaledToFill()
        } else {
            switch filePreview {
            case .picture(let image)?:
                Image(decorative: image, scale: displayScale)
                    .resizable()
                    .scaledToFill()
            case .note(let summary, let notePicture)?:
                LibraryNotePage(summary: summary, picture: notePicture, displayScale: displayScale, pageAspectRatio: aspectRatio)
            case .notDownloaded?:
                kindSymbol("icloud.and.arrow.down")
            case .kindIcon?, nil:
                kindSymbol(symbol)
            }
        }
    }

    private func kindSymbol(_ systemImage: String) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 34, weight: .light))
            .foregroundStyle(.tertiary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// A pinned tab shows its pin where the close button is; it closes from its menu or by a swipe.
    @ViewBuilder private var closeButton: some View {
        // The visible circle is 28 points; the button takes a finger in 44 (the phone's minimum).
        if tab.isPinned {
            Image(systemName: "pin.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .tabOverviewGlass(in: Circle())
                .accessibilityHidden(true)
        } else {
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .tabOverviewGlass(in: Circle(), isInteractive: true)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(-8)
            .accessibilityHidden(true)
        }
    }
}

/// A card sinks a little while pressed, as Safari's do.
private struct TabOverviewCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !GraphiteMotion.isReduced ? 0.97 : 1)
            .animation(GraphiteMotion.animation(for: .control), value: configuration.isPressed)
    }
}

/// A sideways swipe on a card, which leaves vertical scrolling to the overview: it starts only when the finger moves
/// more across than up or down.
private struct SwipeToClose: ViewModifier {
    let isEnabled: Bool
    let changed: (CGFloat) -> Void
    let ended: (_ translation: CGFloat, _ velocity: CGFloat) -> Void

    func body(content: Content) -> some View {
        #if canImport(UIKit)
        if isEnabled {
            content.gesture(SidewaysPanGesture(changed: changed, ended: ended))
        } else {
            content
        }
        #else
        content
        #endif
    }
}

#if canImport(UIKit)
private struct SidewaysPanGesture: UIGestureRecognizerRepresentable {
    let changed: (CGFloat) -> Void
    let ended: (_ translation: CGFloat, _ velocity: CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let translation = recognizer.translation(in: recognizer.view).x
        switch recognizer.state {
        case .began, .changed: changed(translation)
        case .ended: ended(translation, recognizer.velocity(in: recognizer.view).x)
        case .cancelled, .failed: ended(0, 0)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y) * 1.2
        }
    }
}
#endif
