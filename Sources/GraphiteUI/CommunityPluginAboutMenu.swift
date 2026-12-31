/**
 * File: CommunityPluginAboutMenu.swift
 * ------------------------------------
 * Layer: UI
 * Description: The links beside a community plugin in Settings: its page on GitHub and the form that reports it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import SwiftUI
import GraphiteCore

/// The menu beside a plugin's Install button in the browser: the plugin's own page, and the form to report it.
struct CommunityPluginAboutMenu: View {
    let entry: CommunityPluginDirectoryEntry
    /// Install is right beside it, so a finger that misses the small symbol must not land there.
    private static let touchSide: CGFloat = 32

    var body: some View {
        Menu {
            if let repositoryPage = entry.repositoryPage {
                Link(destination: repositoryPage) { Label("View on GitHub", systemImage: "safari") }
            }
            if let reportForm = CommunityPluginReport(entry: entry).formAddress {
                Link(destination: reportForm) { Label("Report Plugin", systemImage: "exclamationmark.bubble") }
            }
        } label: {
            Label("More About \(entry.name)", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
                .frame(minWidth: Self.touchSide, minHeight: Self.touchSide).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

/// The Report button of an installed plugin.
struct CommunityPluginReportLink: View {
    let manifest: CommunityPluginManifest

    var body: some View {
        if let reportForm = CommunityPluginReport(manifest: manifest).formAddress {
            Link("Report", destination: reportForm)
                .accessibilityLabel("Report \(manifest.name)")
        }
    }
}
