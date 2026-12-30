/**
 * File: StretchingWording.swift
 * -----------------------------
 * Layer: UI
 * Description: A number or symbol with words after it that fold away where there is no room for them, and grow out of it
 *              again where there is, while the number or symbol stays where it is.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import SwiftUI

struct StretchingWording<Lead: View>: View {
    let words: String
    /// The room between the lead and the words.
    var gap: CGFloat = 0
    @ViewBuilder let lead: () -> Lead
    /// The width this view is given, the width of the lead with its words, and of the lead alone.
    @State private var offeredWidth: CGFloat?
    @State private var longWidth: CGFloat?
    @State private var leadWidth: CGFloat?

    /// Whether something `needed` points wide fits in the offered width; true before either is measured.
    static func fits(needed: CGFloat?, offered: CGFloat?) -> Bool {
        guard let needed, let offered else { return true }
        return offered >= needed - 0.5
    }

    var body: some View {
        let showsWords = Self.fits(needed: longWidth, offered: offeredWidth)
        // Takes the room the long form would, and no more than is offered.
        longForm
            .lineLimit(1)
            .hidden()
            .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.width } action: { width in offeredWidth = width }
            .background(alignment: .leading) {
                longForm.fixedSize().hidden()
                    .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.width } action: { width in longWidth = width }
            }
            .background(alignment: .leading) {
                lead().fixedSize().hidden()
                    .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.width } action: { width in leadWidth = width }
            }
            .overlay(alignment: .leading) {
                HStack(spacing: 0) {
                    lead()
                    Text(words).fixedSize().padding(.leading, gap).frame(width: showsWords ? nil : 0, alignment: .leading).clipped()
                }
                .fixedSize()
                .opacity(Self.fits(needed: leadWidth, offered: offeredWidth) ? 1 : 0)
            }
            .animation(GraphiteMotion.animation(for: .control), value: showsWords)
    }

    private var longForm: some View {
        HStack(spacing: gap) {
            lead()
            Text(words)
        }
    }
}
