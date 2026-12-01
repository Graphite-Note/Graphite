/**
 * File: GraphSettingsPhoneSheet.swift
 * -----------------------------------
 * Layer: UI
 * Description: The graph's settings as the iPhone shows them: a sheet that opens at half height with a title and Done,
 *              and is pulled up to full height to reach the forces. The iPad and the Mac keep the popover.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import SwiftUI

/// Wraps the graph's settings form for the phone: a navigation bar with the title and Done, and the detents the other
/// phone sheets have. Elsewhere the form is shown as it is.
struct GraphSettingsPhoneSheet: ViewModifier {
    let isEnabled: Bool
    @Environment(\.dismiss) private var dismiss

    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(iOS)
        if isEnabled {
            NavigationStack {
                content
                    .navigationTitle("Graph Settings")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.semibold) }
                    }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationCompactAdaptation(.sheet)
        } else {
            content
        }
        #else
        content
        #endif
    }
}
