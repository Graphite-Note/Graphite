/**
 * File: SheetSearchField.swift
 * ----------------------------
 * Layer: UI
 * Description: A search field drawn inside a sheet. On the Mac a sheet's `searchable` field took over the window's
 *              toolbar search: Search Notes showed the sheet's prompt and every letter typed in the sheet (seen
 *              2026-12-14 in Insert › Cover › From Vault). The Mac's sheets draw this field instead; iOS keeps
 *              `searchable`.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

import SwiftUI

/// A rounded field with a magnifying glass and a Clear button, as the icon picker drew its own.
struct SheetSearchField: View {
    let prompt: String
    @Binding var text: String
    /// Whether the keyboard comes up with the sheet, as `searchable` did.
    var takesKeyboardAtOnce = true
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .focused($isFocused)
            if !text.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.secondary)
                    .buttonStyle(.plain)
                    .help("Clear")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        .onAppear { if takesKeyboardAtOnce { isFocused = true } }
    }
}

extension View {
    /// A sheet's search: `searchable` on iOS, and on the Mac a `SheetSearchField` above the sheet's list, which leaves
    /// the window's own search alone.
    func sheetSearchable(text: Binding<String>, prompt: String) -> some View {
        #if os(macOS)
        safeAreaInset(edge: .top, spacing: 0) {
            SheetSearchField(prompt: prompt, text: text).padding(.horizontal, 12).padding(.vertical, 8)
        }
        #else
        searchable(text: text, prompt: prompt)
        #endif
    }
}
