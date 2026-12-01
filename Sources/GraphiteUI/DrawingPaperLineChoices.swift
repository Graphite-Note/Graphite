/**
 * File: DrawingPaperLineChoices.swift
 * -----------------------------------
 * Layer: UI
 * Description: The drawing editor's choices for the paper's lines (spacing, color, strength): a Lines submenu of the
 *              Paper menu on the iPad, and sections of the Paper menu itself on a phone, which keeps menus one level deep.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import SwiftUI
import GraphiteCore

/// The paper's line choices in the drawing editor's Paper menu. On a phone, Drawing Options › Paper › Lines › Spacing
/// was a menu three levels deep; there the three choices are rows of the Paper menu (the iPhone review of 2026-12-01).
struct DrawingPaperLineChoices: View {
    @Binding var paper: DrawingPaper

    var body: some View {
        if PencilToolbarStyle.isPhone {
            Section("Line Spacing") { spacingPicker.pickerStyle(.palette) }
            Section("Line Color") { colorPicker.pickerStyle(.palette) }
            Section("Line Strength") { strengthPicker.pickerStyle(.palette) }
        } else {
            Menu("Lines", systemImage: "line.3.horizontal.decrease") {
                spacingPicker
                colorPicker
                strengthPicker
            }
        }
    }

    private var spacingPicker: some View {
        Picker("Spacing", selection: $paper.spacing) {
            ForEach(DrawingPaperSpacing.allCases) { spacing in Text(spacing.title).tag(spacing) }
        }
    }

    private var colorPicker: some View {
        Picker("Color", selection: $paper.lineColor) {
            ForEach(DrawingPaperLineColor.allCases) { lineColor in Text(lineColor.title).tag(lineColor) }
        }
    }

    private var strengthPicker: some View {
        Picker("Strength", selection: $paper.lineStrength) {
            ForEach(DrawingPaperLineStrength.allCases) { strength in Text(strength.title).tag(strength) }
        }
    }
}
