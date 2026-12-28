/**
 * File: VaultSidebarListStyle.swift
 * ---------------------------------
 * Layer: UI
 * Description: The style of the lists in the vault's sidebar: a plain list on a narrow screen, the system's sidebar elsewhere.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */

import SwiftUI

struct VaultSidebarListStyle: ViewModifier {
    let isCompactWidth: Bool
    /// Whether the list's sections follow one another without room between them, as the file tree's blocks of rows do.
    let joinsSections: Bool

    func body(content: Content) -> some View {
        #if os(macOS)
        styled(content)
        #else
        styled(content).listSectionSpacing(joinsSections ? .custom(0) : .default)
        #endif
    }

    @ViewBuilder private func styled(_ content: Content) -> some View {
        if isCompactWidth {
            content.listStyle(.plain)
        } else {
            content.listStyle(.sidebar)
        }
    }
}
