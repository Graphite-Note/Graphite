/**
 * File: PencilSettingsSections.swift
 * ----------------------------------
 * Layer: UI
 * Description: Settings › Drawings' sections about Apple Pencil, on the devices it writes on.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

#if canImport(UIKit)
import SwiftUI

/// The Pencil's own settings: the iPad's, and iPhone Duo's without the double tap and the squeeze its Pencil lacks
/// (`PageWritingInput`).
struct PencilSettingsSections: View {
    @Bindable var preferences: GraphitePreferences
    /// Also changed from the highlighter's options on the fixed bar, so read where it is kept.
    @AppStorage(EvenHighlighterPreference.key) private var highlighterIgnoresTilt = false
    /// Read by every page as each touch lands (`PalmRejectionPreference`), so it applies at once.
    @AppStorage(PalmRejectionPreference.key) private var rejectsPalms = true

    var body: some View {
        tools
        shapes
        erasing
        highlighter
        if PageWritingInput.current.takesPencilGestures { gestures }
        palmRejection
    }

    private var tools: some View {
        Section {
            Picker("Tools", selection: $preferences.pencilToolbarStyle) {
                ForEach(PencilToolbarStyle.allCases) { style in Text(style.title).tag(style) }
            }
        } header: {
            Text("Pencil Tools")
        } footer: {
            SettingsExplanation("The floating palette can be moved or minimized. The fixed bar is one row above the page.",
                                detail: "The palette is the system's, with every tool of Apple Notes. The bar has your drawing tools, the eraser "
                                        + "and the lasso, three widths, and your colors from Settings › Colors. Tap the tool in use again to make it "
                                        + "any ink of Apple Notes, in any width and opacity, or to add another tool. In a window too narrow for the "
                                        + "bar, the palette is used. A split always uses the fixed bar, so each side keeps its tools. With the "
                                        + "sidebar open, the palette can cover the sidebar's lower part: drag it aside, minimize it, or choose the "
                                        + "fixed bar.")
        }
    }

    private var shapes: some View {
        Section {
            Toggle("Hold to Make a Shape", isOn: $preferences.makesShapesOnHold)
        } header: {
            Text("Shapes")
        } footer: {
            Text("Draw a line, a circle, an ellipse, a triangle or a rectangle and keep the Pencil still at the end: the clean shape appears, and takes the stroke's place when you lift. On a PDF page a pen's shape can then be tapped, moved and restyled. The Shapes button of the tools cleans up every stroke without holding, as ink.")
                .formFooterAlignment()
        }
    }

    private var erasing: some View {
        Section {
            Toggle("Scribble to Erase", isOn: $preferences.erasesByScribbling)
        } header: {
            Text("Erasing")
        } footer: {
            Text("Scribble back and forth over ink with a pen or pencil and lift: the strokes under it go. Undo brings them back.")
                .formFooterAlignment()
        }
    }

    private var highlighter: some View {
        Section {
            Toggle("Highlighter Ignores Tilt", isOn: $highlighterIgnoresTilt)
        } header: {
            Text("Highlighter")
        } footer: {
            Text("The highlighter draws the width you chose however Apple Pencil is tilted or turned, so highlights over lines of text match. Each stroke takes that width when you lift the Pencil.")
                .formFooterAlignment()
        }
    }

    private var gestures: some View {
        Section {
            Toggle("Double-Tap or Squeeze to Draw in Notes", isOn: $preferences.drawsOnPencilDoubleTap)
        } header: {
            Text("Apple Pencil")
        } footer: {
            Text("While you write a note, double-tap Apple Pencil, or squeeze Apple Pencil Pro, to start a drawing where the cursor is or where the Pencil hovers. When the gesture is set to something else in the system's Apple Pencil settings, Graphite leaves it alone.")
                .formFooterAlignment()
        }
    }

    private var palmRejection: some View {
        Section {
            Toggle("Palm Rejection", isOn: $rejectsPalms)
        } header: {
            // Under the section of the double tap and the squeeze where the Pencil has them.
            if !PageWritingInput.current.takesPencilGestures { Text("Apple Pencil") }
        } footer: {
            Text("While Apple Pencil writes on a page, a hand resting on it does not scroll, zoom, tap or select.")
                .formFooterAlignment()
        }
    }
}
#endif
