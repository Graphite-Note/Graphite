/**
 * File: PictureViewerBacking.swift
 * --------------------------------
 * Layer: UI
 * Description: What lies between the picture viewer's white words and symbols and the picture under them, which may be white.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import SwiftUI

/// The shade behind the viewer's name and buttons. It cannot be seen on the viewer's dark backdrop, and over a white picture
/// it leaves 4.5 to 1 for the words and 3 to 1 for the symbols.
struct PictureViewerBacking<BackingShape: Shape>: View {
    let shape: BackingShape
    /// How much white is over the shade, which is what is seen of a button on the dark backdrop.
    var whiteOpacity: Double = 0

    var body: some View {
        shape.fill(.black.opacity(0.65)).overlay { shape.fill(.white.opacity(whiteOpacity)) }
    }
}

/// A round button of the viewer.
struct PictureViewerButtonStyle: ButtonStyle {
    let side: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            // The symbol stays inside its circle at the largest text sizes; the circle is the target.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .foregroundStyle(.white)
            .frame(width: side, height: side)
            .background { PictureViewerBacking(shape: Circle(), whiteOpacity: configuration.isPressed ? 0.3 : 0.16) }
            .contentShape(Circle())
    }
}
