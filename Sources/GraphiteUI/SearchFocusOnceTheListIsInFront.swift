/**
 * File: SearchFocusOnceTheListIsInFront.swift
 * -------------------------------------------
 * Layer: UI
 * Description: Focuses the sidebar's search field when a search is asked for, on a phone once the file list is in front.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import SwiftUI

/// Focuses the sidebar's search field when a search is asked for. On a phone showing the document, the field is focused
/// once the list is in front: focused while the list was out of the window, the field's presentation failed ("not in
/// the window hierarchy" on the physical iPad, 2026-11-05) and the stack went back to the note (HUNT-183).
struct SearchFocusOnceTheListIsInFront: ViewModifier {
    let searchFocusRequest: Int
    let isWindowCompact: Bool
    let isDocumentColumnInFront: Bool
    var isSearchFocused: FocusState<Bool>.Binding
    /// A search asked for while the document was in front, waiting for the list.
    @State private var focusesSearchWhenInFront = false

    func body(content: Content) -> some View {
        content
            #if os(macOS)
            // The toolbar's field, given the keyboard by AppKit as a window opens, gives it up (`ToolbarSearchLaunchFocus`).
            .background(ToolbarSearchLaunchFocus())
            #endif
            // At first too: a search asked for while the list still waited for the window's first file (`FileListAfterFirstFile`).
            .onChange(of: searchFocusRequest, initial: true) {
                guard searchFocusRequest > 0 else { return }
                if isWindowCompact && isDocumentColumnInFront { focusesSearchWhenInFront = true } else { isSearchFocused.wrappedValue = true }
            }
            .onChange(of: isDocumentColumnInFront) { _, isDocumentInFront in
                guard !isDocumentInFront, focusesSearchWhenInFront else { return }
                focusesSearchWhenInFront = false
                isSearchFocused.wrappedValue = true
            }
    }
}
