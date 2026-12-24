/**
 * File: LineLimitForTextSize.swift
 * --------------------------------
 * Layer: UI
 * Description: A limit of lines that leaves more room at the accessibility text sizes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import SwiftUI

/// At the accessibility text sizes a line holds two or three words, so names that begin alike all read "Ideas for…".
private struct LineLimitForTextSize: ViewModifier {
    let lineCount: Int
    @Environment(\.dynamicTypeSize) private var textSize

    func body(content: Content) -> some View { content.lineLimit(textSize.isAccessibilitySize ? lineCount * 3 : lineCount) }
}

extension View {
    /// At most `lineCount` lines, three times as many at the accessibility text sizes.
    func lineLimitForTextSize(_ lineCount: Int) -> some View { modifier(LineLimitForTextSize(lineCount: lineCount)) }
}
