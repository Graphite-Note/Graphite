/**
 * File: SettingsExplanation.swift
 * -------------------------------
 * Layer: UI
 * Description: A settings section's footer in one or two lines, with the rest of what it explains behind a help button.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import SwiftUI

/// What helps to choose stands under the section; how it works, and where the setting is kept, open from the help button,
/// so a page of settings reads as settings.
struct SettingsExplanation: View {
    let summary: String
    let detail: String
    @State private var showsDetail = false

    private static let detailWidth: CGFloat = 320

    init(_ summary: String, detail: String) {
        self.summary = summary
        self.detail = detail
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(summary).formFooterAlignment()
            helpButton
                .popover(isPresented: $showsDetail, arrowEdge: .bottom) {
                    Text(detail)
                        .font(.callout)
                        .foregroundStyle(Color.primary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: Self.detailWidth, alignment: .leading)
                        .padding(16)
                        // A phone shows it beside its button too, not as a sheet over the page.
                        .presentationCompactAdaptation(.popover)
                }
        }
    }

    @ViewBuilder private var helpButton: some View {
        #if os(macOS)
        // The Mac's own round help button.
        HelpLink { showsDetail = true }
            .controlSize(.small)
            .accessibilityHint(summary)
        #else
        Button("More About This Setting", systemImage: "questionmark.circle") { showsDetail = true }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .frame(minWidth: 28, minHeight: 28)
            .accessibilityHint(summary)
        #endif
    }
}
