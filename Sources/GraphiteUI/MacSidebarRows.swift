/**
 * File: MacSidebarRows.swift
 * --------------------------
 * Layer: UI
 * Description: The rows of the Mac's Tags and Properties panels in a lazy stack that looks like the system's sidebar list. A
 *              SwiftUI list does work for every row, shown or not, each time it is made.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

#if os(macOS)
import SwiftUI

extension EnvironmentValues {
    /// The least height of a row of `MacSidebarRows`; nil in a list, which gives its rows their height itself.
    @Entry var macSidebarRowHeight: CGFloat?
}

/// Rows as in the system's sidebar list at System Settings › Appearance › Sidebar icon size, only those on screen made.
/// For rows that are buttons: there is no selection, as in the lists it stands in for.
struct MacSidebarRows<Rows: View>: View {
    @ViewBuilder let rows: Rows
    @Environment(\.appearsActive) private var isWindowActive

    var body: some View {
        let rowHeight = FileTreeMetrics.systemSidebarRowHeight
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) { rows }
                .padding(.horizontal, MacSidebarRowMetrics.contentInset)
                .padding(.vertical, MacSidebarRowMetrics.verticalInset)
        }
        .labelStyle(MacSidebarLabelStyle(rowHeight: rowHeight, isWindowActive: isWindowActive))
        .environment(\.macSidebarRowHeight, rowHeight)
        .foregroundStyle(isWindowActive ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
    }
}

/// The measures of the system's sidebar list, read from one on macOS 27 (2026-12-30).
enum MacSidebarRowMetrics {
    static let contentInset: CGFloat = 16
    static let verticalInset: CGFloat = 10
    /// From a row's edge to the fill under the pointer.
    static let highlightInset: CGFloat = 10
}

/// A row's symbol and name at the sizes the system's sidebar gives them for its three row heights.
private struct MacSidebarLabelStyle: LabelStyle {
    let rowHeight: CGFloat
    let isWindowActive: Bool

    private static let spacing: CGFloat = 4

    private var sizes: (font: CGFloat, symbolWidth: CGFloat) {
        switch rowHeight {
        case ..<28: (font: 11, symbolWidth: 22)
        case 36...: (font: 15, symbolWidth: 28)
        default: (font: 13, symbolWidth: 26)
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Self.spacing) {
            configuration.icon
                .imageScale(.large)
                .fontWeight(.medium)
                // The Mac's accent colour, as in the list, not the app's own.
                .foregroundStyle(isWindowActive ? AnyShapeStyle(Color(nsColor: .controlAccentColor)) : AnyShapeStyle(.tertiary))
                .frame(width: sizes.symbolWidth)
            configuration.title
        }
        .font(.system(size: sizes.font))
    }
}

extension View {
    /// Gives a row its height in `MacSidebarRows`. In a list, which does so itself, the row stays as it is.
    func macSidebarRow() -> some View { modifier(MacSidebarRow()) }

    /// A panel's explanation under its rows in `MacSidebarRows`, small and grey as a list's footer.
    func macSidebarRowsFooter() -> some View { modifier(MacSidebarRowsFooter()) }
}

private struct MacSidebarRow: ViewModifier {
    @Environment(\.macSidebarRowHeight) private var rowHeight

    func body(content: Content) -> some View { content.frame(minHeight: rowHeight) }
}

private struct MacSidebarRowsFooter: ViewModifier {
    @Environment(\.macSidebarRowHeight) private var rowHeight

    func body(content: Content) -> some View {
        if rowHeight == nil { content } else { content.font(.subheadline).foregroundStyle(.secondary) }
    }
}
#endif
