/**
 * File: WorkspaceTabItem.swift
 * ----------------------------
 * Layer: UI
 * Description: One tab of a side's tab bar: a button that chooses the tab, with its close button, the name VoiceOver
 *              reads for it with its place among the side's tabs, the pointer's highlight on an iPad, and a pressed
 *              look at touch-down while the choice waits for the lift.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore

/// What VoiceOver reads for a tab: its name, that it is a tab, and its place among its side's tabs, as Safari's tabs
/// read ("Week 1, tab, 2 of 3").
enum TabAccessibilityLabel {
    /// - Parameters:
    ///   - position: The tab's place in its side, counted from zero.
    ///   - count: How many tabs the side has.
    static func text(title: String, position: Int, count: Int) -> String {
        "\(title), tab, \(position + 1) of \(max(count, position + 1))"
    }
}

/// A tab as Minimal draws one: the name alone, muted until it is the tab in use, which
/// takes full strength text and a faint fill. Notes, which most tabs show, go without an
/// icon; other files keep a small one. The close button shows on the tab in use and under
/// the pointer, and keeps its room on the others so a tab does not change width when it
/// is chosen; by touch every tab shows it. Every tab can be closed from its menu and by VoiceOver.
///
/// On the iPad and the iPhone the tab is a button: it is chosen when the finger lifts, so a finger that starts
/// scrolling the row of tabs chooses none, and it looks pressed from touch-down. The pointer highlights it, and Full
/// Keyboard Access and VoiceOver reach it as a button. On the Mac the tab is chosen as the button goes down, as Safari's
/// tabs are, a drag starts from it all the same, and the middle button closes it.
struct TabItem: View {
    let tab: WorkspaceTab
    let title: String
    let isActive: Bool
    /// Marks the active tab of the focused side when both sides are shown.
    let marksFocus: Bool
    /// The tab's place in its side, counted from zero, and how many tabs the side has, which VoiceOver reads.
    let position: Int
    let count: Int
    let activate: () -> Void
    let close: () -> Void
    /// The widest the tab grows; beside the Pencil tools, what their tab area shows, so a
    /// long name ends with an ellipsis and keeps its close button instead of being cut off.
    var maximumWidth: CGFloat = TabRowGeometry.maximumTabWidth
    /// The width of a tab just closed at this place, held while the pointer stays over the row (`ClosedTabRoom`).
    var heldWidth: CGFloat?
    @Environment(\.accent) private var accent
    @State private var isPointerOver = false

    /// The tab's outline, which its fill, its touch area and the pointer's highlight take.
    static let shape = RoundedRectangle(cornerRadius: GraphiteChrome.cornerRadius, style: .continuous)
    /// The close button's drawn size; the tab keeps this room for it whether it shows or not.
    static let closeButtonSize: CGFloat = 28

    /// By touch there is no pointer to hover, so every tab shows its close button, quieter on the ones not in use;
    /// a long press for the menu collides with the drag that lifts the tab (HUNT-288). On the Mac, the tab in use
    /// and the one under the pointer show it.
    private var showsCloseButton: Bool {
        #if os(iOS)
        true
        #else
        isActive || isPointerOver
        #endif
    }
    private var closeButtonOpacity: Double { isActive || isPointerOver ? 1 : 0.55 }

    var body: some View {
        let face = TabFace(tab: tab, title: title, isActive: isActive, maximumWidth: maximumWidth, heldWidth: heldWidth)
        TabActivationArea(isActive: isActive, activate: activate) { face }
            .overlay(alignment: .trailing) {
                if !tab.isPinned { closeButton.padding(.trailing, 2) }
            }
            .overlay(alignment: .bottom) {
                if isActive && marksFocus {
                    Capsule().fill(accent).frame(height: 2).padding(.horizontal, 12)
                }
            }
            #if os(macOS)
            .overlay { if !tab.isPinned { TabMiddleClickArea(action: close) } }
            #endif
            .onHover { isOver in isPointerOver = isOver }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(TabAccessibilityLabel.text(title: title, position: position, count: count))
            .accessibilityValue(tab.isPinned ? "Pinned" : "")
            .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
            // A tab gives the element one action of its own: without this, VoiceOver's press on the Mac (AXPress)
            // left the tab unchosen (HUNT-393).
            .accessibilityAction { activate() }
            .accessibilityAction(named: "Close", close)
            .accessibilityIdentifier("workspaceTab")
    }

    private var closeButton: some View {
        Button(action: close) {
            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .semibold))
                .frame(width: Self.closeButtonSize, height: Self.closeButtonSize)
                // 44 points to touch, as the bar's other buttons.
                .contentShape(Rectangle().inset(by: -8))
        }
        .buttonStyle(.borderless)
        .tint(.secondary)
        .help("Close Tab", command: .closeTab)
        .opacity(showsCloseButton ? closeButtonOpacity : 0)
        .allowsHitTesting(showsCloseButton)
    }
}

/// What a tab shows: its icon, its name and its pin, with room for the close button laid over its end.
struct TabFace: View {
    let tab: WorkspaceTab
    let title: String
    let isActive: Bool
    let maximumWidth: CGFloat
    var heldWidth: CGFloat?
    @Environment(\.noteIcons) private var noteIcons

    private var kindSymbol: String? {
        guard let path = tab.path else { return nil }
        let kind = DocumentKind(path: path)
        return kind == .markdown ? nil : kind.systemImage
    }

    var body: some View {
        HStack(spacing: 6) {
            if let noteIcon = tab.path.flatMap({ path in noteIcons?.icon(of: path) }) {
                NoteIconImage(icon: noteIcon, pointSize: 12)
            } else if let kindSymbol {
                Image(systemName: kindSymbol)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            // The room of the medium name, whichever weight is drawn: choosing a tab moves none of its neighbours.
            Text(title).interfaceFont(.subheadline).fontWeight(.medium).lineLimit(1)
                .hidden()
                .overlay(alignment: .leading) {
                    Text(title)
                        .interfaceFont(.subheadline)
                        .fontWeight(isActive ? .medium : .regular)
                        .foregroundStyle(isActive ? .primary : .secondary)
                        .lineLimit(1)
                }
            if tab.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
            } else {
                Color.clear.frame(width: TabItem.closeButtonSize, height: TabItem.closeButtonSize)
            }
        }
        .padding(.leading, 12).padding(.trailing, tab.isPinned ? 12 : 2)
        .frame(minWidth: heldWidth ?? min(TabRowGeometry.minimumTabWidth, maximumWidth), maxWidth: heldWidth ?? maximumWidth, minHeight: 32,
               alignment: heldWidth == nil ? .center : .leading)
    }
}

/// Where a touch or a click chooses the tab, with the tab's fill.
private struct TabActivationArea<Face: View>: View {
    let isActive: Bool
    let activate: () -> Void
    @ViewBuilder let face: Face

    var body: some View {
        #if os(iOS)
        Button(action: activate) { face }
            .buttonStyle(TabButtonStyle(isActive: isActive))
            .pointerHoverHighlight(in: TabItem.shape)
        #else
        face
            .background(isActive ? GraphiteChrome.selectedFill : Color.clear, in: TabItem.shape)
            .pointerHoverHighlight(in: TabItem.shape)
            .contentShape(TabItem.shape)
            // A press of no length ends as the button goes down; beside the drag, which starts once the pointer moves.
            .simultaneousGesture(LongPressGesture(minimumDuration: 0).onEnded { _ in
                // Control-click opens the tab's menu.
                if !NSEvent.modifierFlags.contains(.control) { activate() }
            })
        #endif
    }
}

/// The tab's fill: full for the tab in use, and half while a finger is on another, from touch-down; the tab is chosen
/// only when the finger lifts.
struct TabButtonStyle: ButtonStyle {
    let isActive: Bool

    /// How strong the fill of a pressed tab is, against the tab in use.
    static let pressedFillOpacity = 0.6

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(GraphiteChrome.selectedFill.opacity(Self.fillOpacity(isActive: isActive, isPressed: configuration.isPressed)),
                        in: TabItem.shape)
            .contentShape(TabItem.shape)
    }

    /// The fill's strength: 1 for the tab in use, `pressedFillOpacity` for another under a finger, else none.
    static func fillOpacity(isActive: Bool, isPressed: Bool) -> Double {
        if isActive { return 1 }
        return isPressed ? pressedFillOpacity : 0
    }
}

extension View {
    /// A tab's menu; on the iPad and the iPhone a long press shows the tab's file above it, as Files and Notes do. The
    /// Mac's menu has no preview.
    func tabContextMenu<MenuItems: View, Preview: View>(@ViewBuilder menuItems: () -> MenuItems,
                                                       @ViewBuilder preview: () -> Preview) -> some View {
        #if os(iOS)
        contextMenu(menuItems: menuItems, preview: preview)
        #else
        contextMenu(menuItems: menuItems)
        #endif
    }
}
