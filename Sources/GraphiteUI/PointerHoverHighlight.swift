/**
 * File: PointerHoverHighlight.swift
 * ---------------------------------
 * Layer: UI
 * Description: The pointer's highlight on Graphite's own bar buttons, tabs and panel rows, which the system gives its own
 *              controls but not ones Graphite draws (the iPad pointer's hover effect, and a quiet fill under the Mac's
 *              pointer), and the look of a button that is a whole row of a list.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 30/12/2026
 */

import SwiftUI

extension View {
    /// The pointer's highlight under a trackpad or mouse: on an iPad the pointer takes the shape of the control and lights
    /// it, as it does the system's toolbar buttons; on the Mac a quiet fill lies under the control while the pointer is over
    /// it, as under AppKit's toolbar buttons. Buttons Graphite draws itself (a plain or custom button style) have none
    /// otherwise. Nothing changes by touch.
    func pointerHoverHighlight() -> some View {
        pointerHoverHighlight(in: RoundedRectangle(cornerRadius: GraphiteChrome.cornerRadius, style: .continuous))
    }

    /// The highlight in `shape`, for a control whose drawn shape differs from its frame (a rounded tab).
    func pointerHoverHighlight(in shape: some Shape) -> some View {
        #if os(iOS)
        contentShape(.hoverEffect, shape).hoverEffect(.highlight)
        #else
        modifier(MacHoverHighlight(shape: shape))
        #endif
    }

    /// A row of a panel's list (Tags, search, bookmarks, the inspector) lit while the Mac's pointer is over it, in the
    /// place and shape of the list's selection. The row takes the list's width, so the whole row answers the pointer.
    /// Nothing changes on iOS, where the system lights a list's rows under the iPad pointer.
    func rowHoverHighlight() -> some View {
        #if os(iOS)
        self
        #else
        modifier(MacRowHoverHighlight())
        #endif
    }

    /// A button that is a whole row of a list, drawn as the row. The Mac otherwise draws it as a grey push button as wide
    /// as its words, which puts the words in its middle. Nothing changes on iOS, whose lists draw such a button as a row.
    func listRowButton() -> some View {
        #if os(iOS)
        self
        #else
        buttonStyle(.plain)
        #endif
    }
}

#if os(macOS)
/// The fill under a control while the pointer is over it; none while the control is disabled.
private struct MacHoverHighlight<HighlightShape: Shape>: ViewModifier {
    let shape: HighlightShape
    @State private var isPointerOver = false
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .background {
                if isPointerOver && isEnabled { shape.fill(GraphiteChrome.hoverFill) }
            }
            .onHover { isOver in isPointerOver = isOver }
    }
}

/// The row's background while the pointer is over the row, drawn where the list draws its selection: the list's own row
/// background, or in `MacSidebarRows` one as wide as the list's.
private struct MacRowHoverHighlight: ViewModifier {
    @State private var isPointerOver = false
    @Environment(\.macSidebarRowHeight) private var stackRowHeight
    /// The inset of a sidebar list's selection from the row's edges.
    static let horizontalInset = MacSidebarRowMetrics.highlightInset
    static let cornerRadius: CGFloat = 6

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .macSidebarRow()
            .contentShape(Rectangle())
            .background { if isPointerOver && stackRowHeight != nil { hoverBackground.padding(.horizontal, -MacSidebarRowMetrics.contentInset) } }
            .onHover { isOver in isPointerOver = isOver }
            .listRowBackground(isPointerOver ? hoverBackground : nil)
    }

    private var hoverBackground: some View {
        RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
            .fill(GraphiteChrome.hoverFill)
            .padding(.horizontal, Self.horizontalInset)
    }
}
#endif
