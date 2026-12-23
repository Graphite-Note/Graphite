/**
 * File: PaletteFrameObserver.swift
 * --------------------------------
 * Layer: UI
 * Description: Tells when the system's floating Pencil palette shows, hides or moves.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if canImport(UIKit)
import UIKit
import PencilKit

/// Hears the floating palette show, hide or move, for the pages of a PDF to keep clear of it.
final class PaletteFrameObserver: NSObject, PKToolPickerObserver {
    private let changed: @MainActor () -> Void
    init(changed: @escaping @MainActor () -> Void) { self.changed = changed }
    func toolPickerVisibilityDidChange(_ toolPicker: PKToolPicker) { MainActor.assumeIsolated { changed() } }
    func toolPickerFramesObscuredDidChange(_ toolPicker: PKToolPicker) { MainActor.assumeIsolated { changed() } }
}
#endif
