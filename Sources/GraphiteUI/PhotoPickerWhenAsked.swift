/**
 * File: PhotoPickerWhenAsked.swift
 * --------------------------------
 * Layer: UI
 * Description: A photo picker that is made the first time it is asked for, so a window, a note or a PDF opens without
 *              waiting for the system's Photos service.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import SwiftUI

extension View {
    /// Puts a photo picker behind this view once `isAsked` is true, and keeps it from then on.
    ///
    /// `photosPicker` connects to the system's Photos service as soon as it is part of a view, whether or not it is shown,
    /// and the main thread waits for the answer. The New button and every note, PDF page and cover have one, so each
    /// launch waited for it (sampled 2026-12-22). `picker` adds the `photosPicker` to the empty view it is given.
    /// That is a view of its own, where the picker never meets another picker or sheet of the same view, of which
    /// SwiftUI shows only one.
    func photoPickerWhenAsked<Picker: View>(_ isAsked: Bool, @ViewBuilder picker: @escaping (Color) -> Picker) -> some View {
        modifier(PhotoPickerWhenAsked(isAsked: isAsked, picker: picker))
    }
}

private struct PhotoPickerWhenAsked<Picker: View>: ViewModifier {
    let isAsked: Bool
    let picker: (Color) -> Picker
    /// The picker stays after it closes: it still has to hand over what was picked, and its closing is animated.
    @State private var hasBeenAsked = false

    func body(content: Content) -> some View {
        content
            .background {
                if isAsked || hasBeenAsked { picker(Color.clear) }
            }
            .onChange(of: isAsked) { _, isAsked in
                if isAsked { hasBeenAsked = true }
            }
    }
}
