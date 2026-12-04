/**
 * File: PictureViewerKind.swift
 * -----------------------------
 * Layer: UI
 * Description: Which picture viewer a device shows: the gallery (zoom out of the picture, swipe through the note's pictures,
 *              swipe down to close) on the phone and the iPad, the fitted zoom with a fade on the Mac.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

import Foundation

/// How a picture of a note is shown over the window.
enum PictureViewerKind: Equatable {
    /// The pictures of the note side by side, zoomed out of the picture tapped and back into it (`PictureGalleryView`).
    case gallery
    /// The picture alone, fitted to the window, faded in and out (`ImageZoomOverlay`).
    case fittedZoom

    /// The viewer of a device. A finger throws a picture down or aside on an iPad as on a phone, so both show the gallery; the
    /// Mac, with a pointer and a window of its own size, keeps the fitted zoom.
    static func shown(on device: SettingsDevice) -> PictureViewerKind {
        switch device {
        case .phone, .pad: .gallery
        case .mac: .fittedZoom
        }
    }
}
