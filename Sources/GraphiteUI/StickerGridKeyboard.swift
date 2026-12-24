/**
 * File: StickerGridKeyboard.swift
 * -------------------------------
 * Layer: UI
 * Description: The Mac's keyboard in the stickers grid: it has the keyboard as it opens, the arrow keys move the
 *              highlight and Return places the highlighted sticker.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import SwiftUI
import GraphiteCore

/// Which sticker the keyboard is on.
enum StickerHighlight {
    /// The sticker Return places: the one the arrows reached while it is among those shown, otherwise the first.
    static func current(_ highlighted: VaultPath?, among shownStickers: [VaultPath]) -> VaultPath? {
        highlighted.flatMap { sticker in shownStickers.contains(sticker) ? sticker : nil } ?? shownStickers.first
    }

    /// The sticker an arrow key reaches, as in the library's grid.
    static func reached(from highlighted: VaultPath?, direction: LibraryGridMove.Direction, among shownStickers: [VaultPath], columnCount: Int) -> VaultPath? {
        let place = current(highlighted, among: shownStickers).flatMap { sticker in shownStickers.firstIndex(of: sticker) }
        return LibraryGridMove.target(from: place, direction: direction, count: shownStickers.count, columnCount: columnCount)
            .map { index in shownStickers[index] }
    }
}

#if os(macOS)
/// Put on the grid of tiles alone, so that the search field above it keeps its keys.
struct StickerGridKeyboard: ViewModifier {
    let shownStickers: [VaultPath]
    @Binding var highlighted: VaultPath?
    let isFocused: FocusState<Bool>.Binding
    let columnWidth: CGFloat
    let columnSpacing: CGFloat
    let choose: (VaultPath) -> Void
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.width } action: { newWidth in width = newWidth }
            .focusable()
            .focusEffectDisabled()
            .focused(isFocused)
            // Asked for once the grid is in the popover's window.
            .task {
                await Task.yield()
                isFocused.wrappedValue = true
            }
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow, .return]) { press in handle(press.key) }
    }

    private func handle(_ key: KeyEquivalent) -> KeyPress.Result {
        switch key {
        case .leftArrow: move(.left)
        case .rightArrow: move(.right)
        case .upArrow: move(.up)
        case .downArrow: move(.down)
        default:
            guard let sticker = StickerHighlight.current(highlighted, among: shownStickers) else { return .ignored }
            choose(sticker)
        }
        return .handled
    }

    private func move(_ direction: LibraryGridMove.Direction) {
        let columnCount = LibraryGridMove.columnCount(width: width, padding: 0, minimumColumnWidth: columnWidth, spacing: columnSpacing)
        highlighted = StickerHighlight.reached(from: highlighted, direction: direction, among: shownStickers, columnCount: columnCount)
    }
}
#endif
