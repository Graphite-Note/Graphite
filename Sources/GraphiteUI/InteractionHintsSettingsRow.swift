/**
 * File: InteractionHintsSettingsRow.swift
 * ---------------------------------------
 * Layer: UI
 * Description: Settings' "Show Hints Again" row of the iPad: every hint may show once more.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

#if canImport(UIKit)
import SwiftUI

/// The button that lets the iPad's hints show again, each once and the first at once.
struct ShowHintsAgainButton: View {
    @State private var didReset = false

    var body: some View {
        Button(didReset ? "Hints Will Show Again" : "Show Hints Again", systemImage: didReset ? "checkmark" : "lightbulb") {
            InteractionHints.shared.coordinator.showAgain()
            didReset = true
        }
        .accessibilityIdentifier("showHintsAgain")
    }
}
#endif
