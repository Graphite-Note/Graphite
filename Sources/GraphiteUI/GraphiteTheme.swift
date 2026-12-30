import SwiftUI
import GraphiteCore

public enum GraphiteTheme {
    /// Ink blue, the color of the blue pen preset (RGB 45, 93, 161): calm on paper white, and
    /// the app's one accent. In dark appearance it is lightened to stay readable, as any
    /// accent too light for light appearance is darkened (`AccentLegibility`).
    static let defaultAccentHex = "#2d5da1"

    /// The accents offered in Appearance. Any other color can be picked as well.
    static let accentPresets: [(name: String, hex: String)] = [
        ("Ink Blue", "#2d5da1"), ("Graphite", "#6e6e73"), ("Teal", "#1f8f8a"), ("Green", "#2f8f5b"),
        ("Amber", "#b8860b"), ("Orange", "#d2691e"), ("Red", "#c4312b"), ("Pink", "#c2497f"),
        ("Bright Blue", "#3068e8"), ("Purple (Obsidian)", "#8a6cef"),
    ]
}

/// The quiet chrome every workspace shares, after Obsidian's Minimal theme: bars take the
/// page's own background and are set off from it by a hairline, icons stay muted until
/// they are in use, and the tab, tool or row in use is marked by a faint fill and full
/// strength text rather than by a colored block.
enum GraphiteChrome {
    /// The height of the tab bar and of the rows below the navigation bar: Apple's standard 44-point touch height on a
    /// touch screen, so a bar's buttons take touches across all of it, and on the Mac the height of a sidebar row at the
    /// system's medium size, as a pointer needs no more.
    #if os(macOS)
    static let barHeight: CGFloat = 32
    #else
    static let barHeight: CGFloat = 44
    #endif
    /// The least height (and width, for a button of one symbol) of a control or a row: Apple's 44-point touch target on a
    /// touch screen, and on the Mac the 28 points of a toolbar's controls, which a pointer hits.
    #if os(macOS)
    static let minimumTarget: CGFloat = 28
    #else
    static let minimumTarget: CGFloat = 44
    #endif
    /// The corner radius of a tab, a tool or a row in use.
    static let cornerRadius: CGFloat = 8
    /// The corner radius of a block in a note: a picture, a callout, a code block, an embedded player or file. A theme's
    /// own radius stays over it.
    static let blockCornerRadius: CGFloat = 10
    /// The corner radius of a floating panel of a menu's size: suggestions, a preview, a progress or place card, a notice.
    static let menuCornerRadius: CGFloat = 14
    /// The corner radius of a large floating panel: the quick switcher and command palette, the scan card.
    static let paletteCornerRadius: CGFloat = 20
    /// The fill behind the tab, tool or row in use, stronger when Increase Contrast is on.
    static let selectedFill = Color(PlatformColor.primaryText(opacity: 0.07, increasedContrastOpacity: 0.16))
    /// The fill under a control or row while the Mac's pointer is over it (`pointerHoverHighlight`): lighter than the
    /// selection's, so the row in use stays the marked one.
    static let hoverFill = Color(PlatformColor.primaryText(opacity: 0.05, increasedContrastOpacity: 0.12))
    /// The color of a hairline between a bar and the page.
    static let hairline = Color(PlatformColor.primaryText(opacity: 0.1, increasedContrastOpacity: 0.3))
    /// Text that explains rather than names: footers, a row's second line, empty states, the welcome tour's details,
    /// counts beside a name. A grey as calm as the system's secondary label, dark enough to read: measured from the
    /// iPhone simulator's pixels on 2026-12-04, the secondary label (#8A8A8E on white) was 3.4:1 on white and 3.1:1 on
    /// the grouped background in light appearance, and 4.2:1 on a grouped cell (#2C2C2E) in dark appearance, under
    /// WCAG's 4.5:1 for text. These reach 4.5:1 on every surface text sits on, and 7:1 with Increase Contrast.
    static let explanatoryText = Color(PlatformColor.explanatoryText)
    /// Words that warn, and the symbol beside them: the system's orange, darkened in light appearance, where it is only
    /// 2.3:1 on white, until it reads there, on Settings' grey and on a faint orange tint.
    static let warningText = Color(PlatformColor.legibleOnOwnTint(.systemOrange, tintOpacity: 0.15))
    /// The page's background, which the bars share so a document and its controls read
    /// as one surface.
    #if canImport(UIKit)
    static let barBackground = Color(uiColor: .systemBackground)
    #else
    static let barBackground = Color(nsColor: .textBackgroundColor)
    #endif
}

/// A line one pixel thick and lighter than `Divider`, between a bar and the page.
struct Hairline: View {
    var axis: Axis = .horizontal
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let thickness = 1 / max(displayScale, 1)
        Rectangle()
            .fill(GraphiteChrome.hairline)
            .frame(width: axis == .vertical ? thickness : nil, height: axis == .horizontal ? thickness : nil)
            .accessibilityHidden(true)
    }
}

/// The four appearances a custom color is given for: light or dark, each with and without
/// Increase Contrast.
struct AppearanceVariants<Value> {
    var light: Value
    var lightIncreasedContrast: Value
    var dark: Value
    var darkIncreasedContrast: Value
}

extension PlatformColor {
    /// An accent from its `#rrggbb` value, readable as text in every appearance: the chosen
    /// color where it already reads, darkened just enough in light appearance and lightened
    /// just enough in dark appearance where it does not (on a grouped cell, the lightest dark
    /// surface its controls sit on), and moved further when Increase Contrast is on
    /// (`AccentLegibility`).
    static func graphiteAccent(hex: String) -> PlatformColor? {
        guard let chosenColor = PlatformColor(graphiteHex: hex), let chosen = chosenColor.sRGBComponents else { return nil }
        func color(_ components: (red: Double, green: Double, blue: Double)) -> PlatformColor {
            PlatformColor.sRGB(red: components.red, green: components.green, blue: components.blue, alpha: chosen.alpha)
        }
        return appearanceDependent(AppearanceVariants(
            light: color(AccentLegibility.darkenedForLightBackground(red: chosen.red, green: chosen.green, blue: chosen.blue)),
            lightIncreasedContrast: color(AccentLegibility.darkenedForLightBackground(
                red: chosen.red, green: chosen.green, blue: chosen.blue, targetContrast: AccentLegibility.increasedTextContrast)),
            dark: color(AccentLegibility.lightenedForDarkBackground(red: chosen.red, green: chosen.green, blue: chosen.blue,
                                                                    backgroundLuminance: AccentLegibility.darkGroupedCellLuminance)),
            darkIncreasedContrast: color(AccentLegibility.lightenedForDarkBackground(
                red: chosen.red, green: chosen.green, blue: chosen.blue, backgroundLuminance: AccentLegibility.darkGroupedCellLuminance,
                targetContrast: AccentLegibility.increasedTextContrast))))
    }

    /// Text or a symbol drawn in a system color on a light tint of the same color, as a
    /// callout's title: the system color in dark appearance, where it reads on the dark
    /// tint, and darkened just enough to read on the tint in light appearance.
    static func legibleOnOwnTint(_ systemColor: PlatformColor, tintOpacity: Double) -> PlatformColor {
        func darkened(_ resolvedColor: PlatformColor, targetContrast: Double) -> PlatformColor {
            guard let resolved = resolvedColor.sRGBComponents else { return resolvedColor }
            let darkenedComponents = AccentLegibility.darkenedForOwnTint(red: resolved.red, green: resolved.green, blue: resolved.blue,
                                                                        tintOpacity: tintOpacity, targetContrast: targetContrast)
            return PlatformColor.sRGB(red: darkenedComponents.red, green: darkenedComponents.green, blue: darkenedComponents.blue, alpha: resolved.alpha)
        }
        #if canImport(UIKit)
        return UIColor { traitCollection in
            let resolvedColor = systemColor.resolvedColor(with: traitCollection)
            guard traitCollection.userInterfaceStyle != .dark else { return resolvedColor }
            let targetContrast = traitCollection.accessibilityContrast == .high ? AccentLegibility.increasedTextContrast : AccentLegibility.minimumTextContrast
            return darkened(resolvedColor, targetContrast: targetContrast)
        }
        #else
        return NSColor(name: nil) { appearance in
            var resolvedColor = systemColor
            appearance.performAsCurrentDrawingAppearance { resolvedColor = systemColor.usingColorSpace(.sRGB) ?? systemColor }
            let match = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
            switch match {
            case .darkAqua?, .accessibilityHighContrastDarkAqua?: return resolvedColor
            case .accessibilityHighContrastAqua?: return darkened(resolvedColor, targetContrast: AccentLegibility.increasedTextContrast)
            default: return darkened(resolvedColor, targetContrast: AccentLegibility.minimumTextContrast)
            }
        }
        #endif
    }

    /// See `GraphiteChrome.explanatoryText`: #636366 in light appearance (5.4:1 on the grouped background, 4.8:1 on a
    /// grey fill) and #A1A1A6 in dark appearance (5.4:1 on a grouped cell), #48484A and #C7C7CC with Increase Contrast.
    static var explanatoryText: PlatformColor {
        appearanceDependent(AppearanceVariants(
            light: sRGB(red: 0x63 / 255.0, green: 0x63 / 255.0, blue: 0x66 / 255.0, alpha: 1),
            lightIncreasedContrast: sRGB(red: 0x48 / 255.0, green: 0x48 / 255.0, blue: 0x4A / 255.0, alpha: 1),
            dark: sRGB(red: 0xA1 / 255.0, green: 0xA1 / 255.0, blue: 0xA6 / 255.0, alpha: 1),
            darkIncreasedContrast: sRGB(red: 0xC7 / 255.0, green: 0xC7 / 255.0, blue: 0xCC / 255.0, alpha: 1)))
    }

    /// The primary text color at a low opacity, for fills and lines that set chrome apart,
    /// at a higher opacity when Increase Contrast is on.
    static func primaryText(opacity: Double, increasedContrastOpacity: Double) -> PlatformColor {
        #if canImport(UIKit)
        return UIColor { traitCollection in
            UIColor.label.resolvedColor(with: traitCollection)
                .withAlphaComponent(traitCollection.accessibilityContrast == .high ? increasedContrastOpacity : opacity)
        }
        #else
        return NSColor(name: nil) { appearance in
            let isIncreasedContrast = [.accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua].contains(
                appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]))
            return NSColor.labelColor.withAlphaComponent(isIncreasedContrast ? increasedContrastOpacity : opacity)
        }
        #endif
    }

    /// One color per appearance, chosen as the system draws.
    static func appearanceDependent(_ variants: AppearanceVariants<PlatformColor>) -> PlatformColor {
        #if canImport(UIKit)
        return UIColor { traitCollection in
            let isIncreasedContrast = traitCollection.accessibilityContrast == .high
            if traitCollection.userInterfaceStyle == .dark { return isIncreasedContrast ? variants.darkIncreasedContrast : variants.dark }
            return isIncreasedContrast ? variants.lightIncreasedContrast : variants.light
        }
        #else
        return NSColor(name: nil) { appearance in
            switch appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]) {
            case .darkAqua?: variants.dark
            case .accessibilityHighContrastDarkAqua?: variants.darkIncreasedContrast
            case .accessibilityHighContrastAqua?: variants.lightIncreasedContrast
            default: variants.light
            }
        }
        #endif
    }

    /// The color's sRGB components, or nil when it has none (a pattern color).
    var sRGBComponents: (red: Double, green: Double, blue: Double, alpha: Double)? {
        #if canImport(UIKit)
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
        return (red, green, blue, alpha)
        #else
        guard let components = usingColorSpace(.sRGB) else { return nil }
        return (components.redComponent, components.greenComponent, components.blueComponent, components.alphaComponent)
        #endif
    }

    static func sRGB(red: Double, green: Double, blue: Double, alpha: Double) -> PlatformColor {
        #if canImport(UIKit)
        return UIColor(red: red, green: green, blue: blue, alpha: alpha)
        #else
        return NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
        #endif
    }
}

extension Color {
    /// See `PlatformColor.graphiteAccent(hex:)`.
    static func graphiteAccent(hex: String) -> Color? {
        PlatformColor.graphiteAccent(hex: hex).map { accent in Color(accent) }
    }
}

extension EnvironmentValues {
    /// The accent chosen in Appearance. Controls get it through `.tint`; this carries it
    /// where a concrete color is needed, such as link text and map markers.
    @Entry var accent: Color = Color(graphiteHex: GraphiteTheme.defaultAccentHex) ?? .blue

    #if canImport(UIKit)
    /// The accent of the window's vault for what UIKit draws in it (`WindowAccentTrait`); nil in a view outside a vault's window.
    var windowAccentHex: String? {
        get { self[WindowAccentKey.self] }
        set { self[WindowAccentKey.self] = newValue }
    }
    #endif
}

#if canImport(UIKit)
/// The accent of the window's vault, `#rrggbb`, in the trait collections of its UIKit views. Two windows can be on vaults with
/// two accents, so it is not read from the device's preferences.
struct WindowAccentTrait: UITraitDefinition {
    static let defaultValue: String? = nil
}

private struct WindowAccentKey: UITraitBridgedEnvironmentKey {
    static let defaultValue: String? = nil
    static func read(from traitCollection: UITraitCollection) -> String? { traitCollection[WindowAccentTrait.self] }
    static func write(to mutableTraits: inout any UIMutableTraits, value: String?) { mutableTraits[WindowAccentTrait.self] = value }
}
#endif

extension Color {
    /// `#rrggbb` in sRGB, for storing a color picked in settings: the accent and the
    /// Colors palette.
    var sRGBHex: String? {
        #if canImport(UIKit)
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard UIColor(self).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
        #else
        guard let components = NSColor(self).usingColorSpace(.sRGB) else { return nil }
        let red = components.redComponent, green = components.greenComponent, blue = components.blueComponent
        #endif
        func byte(_ component: CGFloat) -> Int { Int((min(max(component, 0), 1) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", byte(red), byte(green), byte(blue))
    }
}

extension View {
    /// A bar at the top or bottom of the sidebar, over the rows that scroll under it. The
    /// iPad draws it on the bars' material, which hides the rows. The Mac leaves it on the
    /// sidebar's own material, with the system's scroll edge effect fading the rows under
    /// it, as Finder's and Mail's sidebars do: the bars' material is opaque there, and drew
    /// a white box behind the sidebar's picker, up under the toolbar, and a white band
    /// under the vault switcher.
    ///
    /// - Parameter fadesRowsUnderTheBar: On the iPhone's file list the bar's controls are glass capsules on the page, and
    ///   the system's soft scroll edge effect fades the rows under them, as in Notes and Mail; the bars' material drew a grey
    ///   band behind the capsules (iPhone review, 2026-12-03).
    @ViewBuilder
    func sidebarBar<Bar: View>(edge: VerticalEdge, spacing: CGFloat? = 0, fadesRowsUnderTheBar: Bool = false,
                               @ViewBuilder content: () -> Bar) -> some View {
        #if os(macOS)
        safeAreaBar(edge: edge, spacing: spacing, content: content)
        #else
        if fadesRowsUnderTheBar {
            safeAreaBar(edge: edge, spacing: spacing, content: content)
                .scrollEdgeEffectStyle(.soft, for: edge == .top ? .top : .bottom)
        } else {
            safeAreaInset(edge: edge, spacing: spacing) { content().background(.bar) }
        }
        #endif
    }

    /// A form section's explanation under its section's leading edge, as System Settings
    /// sets them. The Mac's grouped forms set footers flush right, the place of a button
    /// such as "Details…", which made paragraphs ragged on the left. On the iPhone and the
    /// iPad it is drawn in `GraphiteChrome.explanatoryText`.
    func formFooterAlignment() -> some View {
        #if os(macOS)
        frame(maxWidth: .infinity, alignment: .leading)
            .multilineTextAlignment(.leading)
            // In line with the section's header, which is inset from the section's edge.
            .padding(.leading, 10)
        #else
        // The explanatory grey: the system's footer grey was 3.3:1 on the grouped background (measured 2026-12-04).
        foregroundStyle(GraphiteChrome.explanatoryText)
        #endif
    }

    /// An explanation in a list, on as many lines as it needs. AppKit's sidebar list gives its rows one line of text, which
    /// cut the sidebar's explanations off with an ellipsis on the Mac (seen 2026-12-21).
    func wrappingInList() -> some View {
        lineLimit(nil)
    }

    /// A section footer in `GraphiteChrome.explanatoryText` on the iPhone and the iPad, where the system drew footers in a
    /// grey of 3.3:1 on the grouped background (measured 2026-12-04), placed as the system places it. The Mac keeps its own,
    /// but for the Tags and Properties panels, whose rows are in no list (`MacSidebarRows`).
    @ViewBuilder func explanatoryFooterText() -> some View {
        #if canImport(UIKit)
        foregroundStyle(GraphiteChrome.explanatoryText)
        #else
        macSidebarRowsFooter()
        #endif
    }
}
