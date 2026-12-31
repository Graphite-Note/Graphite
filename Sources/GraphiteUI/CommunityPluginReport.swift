/**
 * File: CommunityPluginReport.swift
 * ---------------------------------
 * Layer: UI
 * Description: Reporting a community plugin: the form on GitHub, filled in with which plugin it is about.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import Foundation
import GraphiteCore

/// A report about a community plugin that is harmful, objectionable or unsuitable for a child. It opens the repository's
/// form (`.github/ISSUE_TEMPLATE/plugin_report.yml`) in the browser, where the person writes and sends it: the address
/// names the plugin and nothing of the vault.
struct CommunityPluginReport: Equatable {
    let pluginName: String
    let pluginIdentifier: String
    /// The version installed; nil for a plugin of the directory, whose version is known only once it is installed.
    let version: String?

    init(entry: CommunityPluginDirectoryEntry) {
        pluginName = entry.name
        pluginIdentifier = entry.id
        version = nil
    }

    init(manifest: CommunityPluginManifest) {
        pluginName = manifest.name
        pluginIdentifier = manifest.identifier
        version = manifest.version.isEmpty ? nil : manifest.version
    }

    /// A manifest's name can be as long as its writer likes, and GitHub refuses a very long address.
    static let maximumNameLength = 100

    var formAddress: URL? {
        guard let issues = ProjectAddresses.issues,
              var components = URLComponents(url: issues.appendingPathComponent("new"), resolvingAgainstBaseURL: false) else { return nil }
        let name = String(pluginName.prefix(Self.maximumNameLength))
        let plugin = "\(name) (\(pluginIdentifier))" + (version.map { version in ", version \(version.prefix(Self.maximumNameLength))" } ?? "")
        components.queryItems = [URLQueryItem(name: "template", value: "plugin_report.yml"),
                                 URLQueryItem(name: "title", value: "Plugin report: \(name)"),
                                 URLQueryItem(name: "plugin", value: plugin)]
        // `URLComponents` leaves a plus sign as it is, which a form reads as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }
}

extension CommunityPluginDirectoryEntry {
    /// The plugin's page on GitHub: its description, source code and developer.
    var repositoryPage: URL? { CommunityPluginInstaller.isUsableRepository(repo) ? URL(string: "https://github.com/\(repo)") : nil }
}
