/**
 * File: PDFShareButton.swift
 * --------------------------
 * Layer: UI
 * Description: Share in a PDF's bar on the iPhone and the iPad: saves the strokes not written yet, then shows the
 *              system's share sheet with the PDF.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

#if canImport(UIKit)
import SwiftUI

/// In the bar on every width, as in Files and Preview, where sharing is what a PDF is often opened for; it was in no
/// menu of the PDF before (reported 2026-12-14).
struct PDFShareButton: View {
    let session: PDFSession
    @State private var sharedFile: SharedFile?

    var body: some View {
        Button("Share", systemImage: "square.and.arrow.up") { Task { await share() } }
            .help("Share")
            .sheet(item: $sharedFile) { file in FileShareSheet(items: [file.location]) }
    }

    /// A failed save shows its message in the pane and shares nothing.
    private func share() async {
        do { try await session.save() } catch { return }
        sharedFile = SharedFile(location: session.location)
    }
}
#endif
