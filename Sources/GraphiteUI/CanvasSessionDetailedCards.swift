/**
 * File: CanvasSessionDetailedCards.swift
 * --------------------------------------
 * Layer: UI
 * Description: Which cards of a canvas show their content: those in view, legible and not too many, and on a board that
 *              follows (iPhone and iPad) a few new ones a frame, so a pinch or a pan never waits for all of them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation
import CoreGraphics
import GraphiteCore

extension CanvasSession {
    /// How many cards show their content for the first time in one frame. A card with a list and a formula takes 5 to 12 ms.
    static let cardsShownPerFrame = 2

    /// Shows the next cards that wait, nearest the middle of the view first. Returns whether more wait.
    func showWaitingCards() -> Bool { updateDetailedNodes(showingWaiting: Self.cardsShownPerFrame) }

    /// Chooses the cards that show their content. Many new ones at once, as when a pinch passes `minimumDetailScale`, held
    /// the screen for up to half a second, so they wait for `cardsWait`; the backdrop draws them as empty cards until then.
    @discardableResult
    func updateDetailedNodes(showingWaiting shownCount: Int = 0) -> Bool {
        var hasWaitingCards = false
        var newDetailedNodes: [CanvasNode] = []
        if viewport.scale >= Self.minimumDetailScale, viewSize.width > 0 {
            let visibleFrame = visibleBoardFrame
            var candidates = shownNodes.filter { node in !node.isGroup && node.frame.intersects(visibleFrame) }
            // The card being edited always shows its content, wherever it is.
            if let editedIdentifier = textEdit?.nodeIdentifier, !candidates.contains(where: { node in node.id == editedIdentifier }),
               let editedNode = shownNodes.first(where: { node in node.id == editedIdentifier }) {
                candidates.append(editedNode)
            }
            if candidates.count > Self.maximumDetailedCardCount {
                let center = CGPoint(x: visibleFrame.midX, y: visibleFrame.midY)
                let nearestIdentifiers = Set(candidates.sorted { firstNode, secondNode in
                    firstNode.distance(fromCenterTo: center) < secondNode.distance(fromCenterTo: center)
                }.prefix(Self.maximumDetailedCardCount).map(\.id))
                candidates = candidates.filter { node in nearestIdentifiers.contains(node.id) || node.id == textEdit?.nodeIdentifier }
            }
            newDetailedNodes = candidates
            if let cardsWait, !isShowingOpeningView {
                let shownIdentifiers = Set(detailedNodes.map(\.id))
                var waiting = candidates.filter { node in !shownIdentifiers.contains(node.id) && node.id != textEdit?.nodeIdentifier }
                if waiting.count > max(shownCount, areCardsWaiting ? 0 : Self.cardsShownPerFrame), cardsWait() {
                    let center = CGPoint(x: visibleFrame.midX, y: visibleFrame.midY)
                    waiting.sort { firstNode, secondNode in firstNode.distance(fromCenterTo: center) < secondNode.distance(fromCenterTo: center) }
                    let waitingIdentifiers = Set(waiting.dropFirst(shownCount).map(\.id))
                    newDetailedNodes = candidates.filter { node in !waitingIdentifiers.contains(node.id) }
                    hasWaitingCards = true
                }
            }
        }
        areCardsWaiting = hasWaitingCards
        // Assigned only when it changes: the card views read it.
        if newDetailedNodes != detailedNodes { detailedNodes = newDetailedNodes }
        return hasWaitingCards
    }
}

private extension CanvasNode {
    func distance(fromCenterTo point: CGPoint) -> CGFloat { hypot(frame.midX - point.x, frame.midY - point.y) }
}
