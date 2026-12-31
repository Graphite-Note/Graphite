/**
 * File: ProjectAddresses.swift
 * ----------------------------
 * Layer: UI
 * Description: The addresses of Graphite's source code, issues and privacy policy, and of the form that reports a plugin.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 31/12/2026
 */

import Foundation

/// Where Graphite's source code, issue tracker and privacy policy live, for the welcome tour, the Guide and
/// Settings › General › About, and the program that took the PostgreSQL Mirror's place, for Settings › Core Plugins.
enum ProjectAddresses {
    static let sourceCode = URL(string: "https://github.com/Graphite-Note/Graphite")
    static let issues = URL(string: "https://github.com/Graphite-Note/Graphite/issues")
    /// `PRIVACY.md`, the same page App Store Connect links to.
    static let privacyPolicy = URL(string: "https://github.com/Graphite-Note/Graphite/blob/main/PRIVACY.md")
    static let postgreSQLMirrorLatestRelease = URL(string: "https://github.com/Graphite-Note/PostgreSQLMirror/releases/latest")
}
