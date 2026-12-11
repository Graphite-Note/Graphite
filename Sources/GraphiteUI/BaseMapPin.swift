/**
 * File: BaseMapPin.swift
 * ----------------------
 * Layer: UI
 * Description: A pin of the Maps plugin's map view of a base: the first note's colour and icon in a circle, with the
 *              number of notes at the place when there are several, and the name VoiceOver reads for the place.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */

import SwiftUI
import GraphiteCore

/// A place's pin: its first note's colour and icon, and the number of notes there when there are several. Drawn on
/// Apple's map and as the tiled map's annotation image.
struct BaseMapPin: View {
    let place: BaseMapView.Place
    let isSelected: Bool
    let accent: Color

    var body: some View {
        markerPin(for: place.first)
            .overlay(alignment: .topTrailing) {
                if place.markers.count > 1 {
                    Text(place.markers.count.formatted())
                        .font(.system(size: 11, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .frame(minWidth: 18, minHeight: 18)
                        .background(Color.black.opacity(0.75), in: Capsule())
                        .overlay { Capsule().strokeBorder(.white, lineWidth: 1.5) }
                        .offset(x: 8, y: -8)
                        .accessibilityHidden(true)
                }
            }
            // The badge stands out of the circle: the pin's drawn size keeps room for it.
            .padding(place.markers.count > 1 ? 9 : 0)
            .accessibilityLabel(Self.accessibilityName(of: place))
    }

    private func markerPin(for marker: BaseMapView.Marker) -> some View {
        let row = marker.row
        let color = row.presentation.markerColor.flatMap { text in BaseMarkerStyle.color(for: text, accent: accent) } ?? accent
        return ZStack {
            Circle()
                .fill(color)
                .overlay { Circle().strokeBorder(.white, lineWidth: 2) }
                .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            switch marker.glyph {
            case .symbol(let systemName)?:
                Image(systemName: systemName).font(.system(size: isSelected ? 15 : 12, weight: .semibold)).foregroundStyle(.white)
            case .emoji(let emoji)?:
                Text(emoji).font(.system(size: isSelected ? 18 : 14))
            case nil:
                Circle().fill(.white).frame(width: isSelected ? 8 : 6, height: isSelected ? 8 : 6)
            }
        }
        .frame(width: isSelected ? 36 : 28, height: isSelected ? 36 : 28)
        .animation(GraphiteMotion.animation(for: .control), value: isSelected)
        .accessibilityLabel(BaseValue.file(row.path).displayText)
    }

    /// "Bakery", or "Bakery and 2 other notes here".
    static func accessibilityName(of place: BaseMapView.Place) -> String {
        let name = BaseValue.file(place.first.row.path).displayText
        let others = place.markers.count - 1
        return others == 0 ? name : "\(name) and \(others.formatted()) other \(others == 1 ? "note" : "notes") here"
    }
}
