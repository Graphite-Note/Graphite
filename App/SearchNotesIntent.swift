/**
 * File: SearchNotesIntent.swift
 * -----------------------------
 * Layer: App
 * Description: Graphite's own search, for Siri and Shortcuts: "search Graphite for lasagne" opens the search with those words.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import AppIntents
import GraphiteCore
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Opens the search of the vault that is open with the words the person named. Siri looks for this schema when a request
/// names the app, and says that the app does not support searching when it has none. Nothing of a note reaches Siri: the
/// results are Graphite's own, in its window. The description names neither Siri nor Apple, which App Store Connect refuses
/// there (`InfoPropertyListDeclarationsTests`).
@available(macOS 27, iOS 27, *)
@AppIntent(schema: .system.searchInApp)
struct SearchNotesIntent: ShowInAppSearchResultsIntent {
    static let title: LocalizedStringResource = "Search Notes"
    static let description = IntentDescription("Opens Graphite's search with the words you give it.", categoryName: "Notes")
    static let searchScopes: [StringSearchScope] = [.general]
    static var supportedModes: IntentModes { .foreground }

    var criteria: StringSearchCriteria

    @MainActor
    func perform() async throws -> some IntentResult {
        // Through the link other apps use: it waits for the window and the vault when this action starts Graphite.
        guard let link = VaultURI.searchLink(for: criteria.term) else { return .result() }
        #if os(macOS)
        // To this app by its place: with two copies of Graphite on the Mac, the system would pick one for the scheme.
        _ = try await NSWorkspace.shared.open([link], withApplicationAt: Bundle.main.bundleURL, configuration: NSWorkspace.OpenConfiguration())
        #else
        await UIApplication.shared.open(link)
        #endif
        return .result()
    }
}
