/**
 * File: TabCardFlight.swift
 * -------------------------
 * Layer: UI
 * Description: The picture of a page flying between its place on the side and its card in the tab overview, as
 *              Safari's page shrinks into its card and grows back out of it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import SwiftUI

/// One flight of a tab's picture. Both frames are in the window's coordinates.
struct TabCardFlight: Equatable {
    enum Direction { case intoCard, intoPage }

    var id = UUID()
    let tabID: UUID
    let direction: Direction
    /// The side's document area.
    let pageFrame: CGRect
    /// The card's picture; nil until the overview has laid its cards out.
    var cardFrame: CGRect?
    /// A note's picture keeps the side its lines begin at, as its card does.
    let keepsLeadingEdge: Bool
    /// Whether the picture has set off for its destination.
    var hasSetOff = false

    static let cardCornerRadius: CGFloat = 16

    /// Whether the picture is drawn as large as its card: at the end of a flight into a card, at the start of one out of it.
    var isAtCard: Bool { direction == .intoCard ? hasSetOff : !hasSetOff }

    var frame: CGRect { isAtCard ? cardFrame ?? pageFrame : pageFrame }

    var cornerRadius: CGFloat { isAtCard ? Self.cardCornerRadius : 0 }

    var alignment: Alignment { keepsLeadingEdge ? .topLeading : .top }
}

/// Draws the flying picture over the overview and the page, and ends the flight when it lands.
struct TabCardFlightView: View {
    let model: TabOverviewModel
    let flight: TabCardFlight

    /// How long a flight waits for its card to be laid out before it is dropped, so no card stays without its picture.
    private static let cardWaitMilliseconds = 500

    var body: some View {
        GeometryReader { proxy in
            let origin = proxy.frame(in: .global).origin
            let frame = flight.frame.offsetBy(dx: -origin.x, dy: -origin.y)
            if let thumbnail = model.thumbnails.thumbnail(of: flight.tabID) {
                Color.clear
                    .frame(width: frame.width, height: frame.height)
                    .overlay(alignment: flight.alignment) { Image(decorative: thumbnail, scale: 1).resizable().scaledToFill() }
                    .clipShape(RoundedRectangle(cornerRadius: flight.cornerRadius, style: .continuous))
                    .position(x: frame.midX, y: frame.midY)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .transition(.identity)
        .task(id: flight.cardFrame != nil) {
            guard !flight.hasSetOff else { return }
            guard flight.cardFrame != nil else {
                do { try await Task.sleep(for: .milliseconds(Self.cardWaitMilliseconds)) } catch { return }
                return model.finishFlight(flight.id)
            }
            // Drawn once where it starts, so the spring has somewhere to start from.
            await Task.yield()
            withAnimation(GraphiteMotion.animation(for: .surface)) { model.setOffFlight(flight.id) } completion: { model.finishFlight(flight.id) }
        }
    }
}
