/**
 * File: FileShareSheet.swift
 * --------------------------
 * Layer: UI
 * Description: The system's share sheet for a file once it is saved: a drawing's exported copy, or a PDF with its
 *              last strokes written.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

#if canImport(UIKit)
import SwiftUI
import UIKit

/// A file to hand to the share sheet, presented with `.sheet(item:)`.
struct SharedFile: Identifiable {
    let location: URL
    var id: URL { location }
}

/// The system's share sheet. `ShareLink` shares what is on disk at the tap; this one is shown after
/// the caller has saved, so the file shared has the edits made just before.
struct FileShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
#endif
