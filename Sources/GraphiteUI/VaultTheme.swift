/**
 * File: VaultTheme.swift
 * ----------------------
 * Layer: UI
 * Description: The vault's Obsidian theme and snippets, resolved into the one style notes are drawn with.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation
import Observation
import GraphiteCore

/// Native note styling from the vault's Obsidian theme (Phase 1 of theme support): the theme and snippets are resolved in
/// WebKit off the main thread's work, cached on the device, and handed to notes as one `NoteThemeStyle`.
@MainActor @Observable
final class VaultTheme {
    /// How long theme changes rest before they are resolved: a burst of file events, a
    /// Style Settings slider, or a theme and its snippets chosen together resolve once.
    static let refreshDelay = Duration.milliseconds(300)

    /// What the theme depends on, asked for when it is needed.
    struct Source {
        let store: @MainActor () -> VaultStore?
        /// The settings that name the theme and the snippets.
        let settings: @MainActor () -> ObsidianAppearance
        let accentHex: @MainActor () -> String
        let plugins: @MainActor () -> CommunityPluginHost?
    }

    /// The theme as notes draw it, or nil for Graphite's look.
    private(set) var style: NoteThemeStyle?

    @ObservationIgnored private let preferences: GraphitePreferences
    @ObservationIgnored private let source: Source
    @ObservationIgnored private let styleDidChange: @MainActor () -> Void
    @ObservationIgnored private let resolver = ThemeTokenResolver()
    /// The refresh waiting or under way, and what the style shown was resolved from.
    @ObservationIgnored private(set) var refreshTask: Task<Void, Never>?
    @ObservationIgnored private(set) var lastInputs: ThemeResolverInputs?

    init(preferences: GraphitePreferences, source: Source, styleDidChange: @escaping @MainActor () -> Void) {
        self.preferences = preferences
        self.source = source
        self.styleDidChange = styleDidChange
    }

    /// Resolves the theme again after anything it depends on changed.
    func scheduleRefresh() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            do { try await Task.sleep(for: Self.refreshDelay) } catch { return }
            await self?.refresh()
        }
    }

    /// Reads the theme's inputs, and resolves them when they changed. Without a theme or
    /// snippets, or with the setting off, notes keep Graphite's look.
    func refresh() async {
        guard let store = source.store(), preferences.usesVaultTheme else { show(nil); return }
        let settings = source.settings()
        let styleSheets = await Self.styleSheets(namedIn: settings, of: store)
        guard source.store() === store else { return }
        guard let styleSheets else { show(nil); lastInputs = nil; return }
        let inputs = inputs(themeName: settings.cssTheme, styleSheets: styleSheets)
        guard inputs != lastInputs || style == nil else { return }
        lastInputs = inputs
        await resolve(inputs, of: store)
    }

    /// The theme's style sheet, empty without one, then the snippets'; nil when the vault has neither.
    private static func styleSheets(namedIn settings: ObsidianAppearance, of store: VaultStore) async -> [String]? {
        let themeStyleSheet = settings.cssTheme.isEmpty ? nil : await store.themeStyleSheet(named: settings.cssTheme)
        var snippetStyleSheets: [String] = []
        for snippetName in settings.enabledCssSnippets {
            if let snippet = await store.snippetStyleSheet(named: snippetName) { snippetStyleSheets.append(snippet) }
        }
        guard themeStyleSheet != nil || !snippetStyleSheets.isEmpty else { return nil }
        return [themeStyleSheet ?? ""] + snippetStyleSheets
    }

    /// With community plugins running, Style Settings' values and the classes and variables theme settings plugins set on
    /// their page apply too, as they do in Obsidian.
    private func inputs(themeName: String, styleSheets: [String]) -> ThemeResolverInputs {
        let runningPlugins = source.plugins().flatMap { host in host.isRuntimeRunning ? host : nil }
        return ThemeResolverInputs(themeName: themeName,
                                   styleSheets: (styleSheets + [runningPlugins?.pluginStyleSheets ?? ""]).joined(separator: "\n"),
                                   bodyClasses: runningPlugins?.pluginBodyClasses ?? "",
                                   bodyStyle: runningPlugins?.pluginBodyStyle ?? "", accentStyle: Self.accentStyle(ofHex: source.accentHex()))
    }

    /// Obsidian gives its accent to themes as a hue, saturation and lightness.
    private static func accentStyle(ofHex accentHex: String) -> String {
        guard let accent = CommunityPluginHost.hueSaturationLightness(ofHex: accentHex) else { return "" }
        return "--accent-h: \(accent.hue); --accent-s: \(accent.saturation)%; --accent-l: \(accent.lightness)%; "
    }

    private func resolve(_ inputs: ThemeResolverInputs, of store: VaultStore) async {
        do {
            let tokens = try await resolver.tokens(for: inputs)
            guard source.store() === store, lastInputs == inputs, preferences.usesVaultTheme else { return }
            show(NoteThemeStyle(tokens: tokens, graphiteAccent: PlatformColor.graphiteAccent(hex: source.accentHex()) ?? .systemBlue))
        } catch {
            // The theme was changed again while this one was measured: the newer choice decides the notes' look.
            guard lastInputs == inputs else { return }
            // A theme that cannot be measured leaves notes in Graphite's look; nothing is lost.
            lastInputs = nil
            show(nil)
        }
    }

    private func show(_ newStyle: NoteThemeStyle?) {
        guard newStyle != style else { return }
        style = newStyle
        styleDidChange()
    }
}
