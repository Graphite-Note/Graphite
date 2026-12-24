/**
 * File: VaultSwitcherPhone.swift
 * ------------------------------
 * Layer: UI
 * Description: What the iPhone says about vaults: the vault's name at the top of the file list as a button that switches
 *              vaults, the one line under a new vault's location saying where it will live and whether it syncs, and the
 *              welcome screen's words on where vaults live. Also what makes the vault's bar on iPhone Duo's open display give
 *              its room to the files while the keyboard is up.
 *
 * Authors: Bahey Shalash
 * Version: 0.9
 * Date: 24/12/2026
 */

import Foundation
import SwiftUI

/// The vault's name at the top of the phone's file list, a glass capsule with a chevron right after Settings, so it reads
/// as a button: its menu lists every known vault for a one-tap switch and leads to the vault manager, as the vault bar
/// beside a document does. A name too long for the room between Settings and the bar's trailing buttons is shortened in
/// its middle, keeping how it starts and how it ends; centred as the bar's title, a long name was laid out at its full
/// width and ran under Settings and the graph's and •••'s capsule, cut at both ends (iPhone review, 2026-12-03).
struct PhoneVaultTitleButton<MenuItems: View>: View {
    /// The open vault's name; nil while no vault is open.
    let vaultName: String?
    /// The widest the name may be drawn (`maximumNameWidth`).
    let maximumNameWidth: CGFloat
    @ViewBuilder let menuItems: () -> MenuItems

    var body: some View {
        Menu {
            menuItems()
        } label: {
            HStack(spacing: 5) {
                WidthCappedLayout(maximumWidth: maximumNameWidth) {
                    Text(vaultName ?? "Choose a Vault")
                        .font(.headline)
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(GraphiteChrome.explanatoryText)
                    // Decoration: the menu's label below names the button; the chevron was read "Go Down".
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 6)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        // The title keeps its size, as the system's titles and the other bars' buttons do, past the largest standard text
        // size: grown to the first accessibility size it ran under Settings, which covered the start of the vault's name
        // (iPhone review, 2026-12-02).
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityLabel(vaultName.map { name in "Vault, \(name)" } ?? "Choose a vault")
        .accessibilityHint("Switches to another vault")
        .accessibilityIdentifier("phoneVaultTitleButton")
        // The title keeps its size, so a long press shows it large, as the bottom bar's buttons do.
        .accessibilityShowsLargeContentViewer { Label(vaultName ?? "Choose a Vault", systemImage: "folder") }
    }

    /// The widest the name may be drawn in a bar `barWidth` points wide with `trailingButtonCount` buttons in the capsule
    /// at its trailing edge: what is left after the bar's margins, Settings' circle, the gaps between the capsules, the
    /// trailing buttons, and the name's capsule's own padding and chevron, less a margin. iOS takes Graph View out of the
    /// bar rather than squeeze it: the name 6 points short of the trailing capsule did so (iPhone 17 Pro simulator,
    /// 2026-12-03). Never less than a few letters.
    static func maximumNameWidth(barWidth: CGFloat, trailingButtonCount: Int) -> CGFloat {
        let barMargins: CGFloat = 2 * 16
        let settingsCircle: CGFloat = 44
        let gapsBetweenCapsules: CGFloat = 2 * 12
        let trailingButtons = CGFloat(max(trailingButtonCount, 0)) * 44 + (trailingButtonCount > 0 ? 18 : 0)
        let nameCapsuleAroundTheName: CGFloat = 2 * 6 + 2 * 12 + 5 + 14
        let margin: CGFloat = 12
        let room = barWidth - barMargins - settingsCircle - gapsBetweenCapsules - trailingButtons - nameCapsuleAroundTheName - margin
        return max(room, minimumNameWidth)
    }

    /// The narrowest the name is drawn: a few letters with the ellipsis.
    static var minimumNameWidth: CGFloat { 60 }
}

/// Where the vault switcher is. A phone's file list fills the screen and names the vault in its bar's title, a button that
/// switches vaults (`PhoneVaultTitleButton`). Everywhere else, an iPad's sidebar at any width included, it is the vault bar
/// at the bottom of the sidebar (`VaultSwitcherBar`): moved into the bar of an iPad's narrow sidebar, the name was dropped
/// from that bar on a tester's iPad in portrait, which left no way to switch vaults (reported 2026-12-14, HUNT-421).
enum VaultSwitcherPlace: Equatable {
    case titleOfTheBar
    case bottomOfTheSidebar

    /// - Parameter isCompactWidth: Whether the window is as narrow as a phone; a sidebar's own column always is, on iPhone
    ///   Duo's open display too.
    static func of(isCompactWidth: Bool, isPhone: Bool) -> VaultSwitcherPlace {
        isCompactWidth && isPhone ? .titleOfTheBar : .bottomOfTheSidebar
    }

    /// Whether Settings is the gear at the end of the vault's bar on the iPhone and the iPad: where that bar is at the bottom
    /// of the sidebar. A phone's list has Settings before the vault's name in its bar; the Mac's is in the app menu.
    var holdsSettings: Bool { self == .bottomOfTheSidebar }
}

/// Gives up a bar's room while the keyboard is up, where it is enabled. On iPhone Duo's open display the vault's name rose with
/// the keyboard to the middle of the file list: two or three files were left above it, and more showed through below it
/// (seen in the simulator, iOS 27.2, 2026-12-24). The bar stays in place at no height, so what it presents stays too.
struct StandingAsideForKeyboard: ViewModifier {
    let isEnabled: Bool
    @State private var isKeyboardUp = false

    private var standsAside: Bool { isEnabled && isKeyboardUp }

    func body(content: Content) -> some View {
        content
            .frame(height: standsAside ? 0 : nil, alignment: .top)
            .clipped()
            .allowsHitTesting(!standsAside)
            .accessibilityHidden(standsAside)
            // What lies below the bar says whether the keyboard is up, also when the sidebar is opened after it.
            .onGeometryChange(for: Bool.self) { geometry in geometry.safeAreaInsets.bottom >= PhoneDocumentUnderBars.leastKeyboardHeight } action: { isUp in
                isKeyboardUp = isUp
            }
    }
}

#if canImport(UIKit)
/// The phone's bar's items for the vault's name: the name after Settings in a capsule of its own, as wide as the room the
/// bar's buttons leave, and an empty title, so the bar does not centre the name a second time. `trailingButtonCount` is the
/// buttons in the capsule at the bar's trailing end: Graph View when the graph is on, and •••.
struct PhoneVaultTitleToolbarItems<MenuItems: View>: ToolbarContent {
    let isEnabled: Bool
    let vaultName: String?
    let barWidth: CGFloat
    let trailingButtonCount: Int
    @ViewBuilder let menuItems: () -> MenuItems

    private var maximumNameWidth: CGFloat {
        PhoneVaultTitleButton<MenuItems>.maximumNameWidth(barWidth: barWidth, trailingButtonCount: trailingButtonCount)
    }

    var body: some ToolbarContent {
        if isEnabled {
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
            ToolbarSpacer(.fixed, placement: .topBarLeading)
            ToolbarItem(placement: .topBarLeading) {
                PhoneVaultTitleButton(vaultName: vaultName, maximumNameWidth: maximumNameWidth, menuItems: menuItems)
            }
        }
    }
}
#endif

/// Offers its one view no more than `maximumWidth` points, so a one-line text is shortened rather than laid out at its full
/// width where the offer is unbounded, as in a bar's item.
struct WidthCappedLayout: Layout {
    let maximumWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = min(proposal.width ?? .infinity, maximumWidth)
        return subviews.first?.sizeThatFits(ProposedViewSize(width: width, height: proposal.height)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}

/// Where a vault lives, in words a newcomer reads: one line under the location of a new vault, and the welcome screen's
/// description of vaults.
enum VaultLocationWords {
    /// The one line under a new vault's location: where it will live, and whether it reaches the person's other devices.
    static func newVaultLine(place: NewVaultPlace, deviceName: String) -> String {
        switch place {
        case .applicationICloudDocuments:
            return "In iCloud Drive, which keeps it on your other devices too."
        case .applicationDocuments:
            return "Kept on this \(deviceName) only. To have it on your other devices, choose a folder in iCloud Drive."
        case .pickedFolder(let parentFolder):
            if isInICloudDrive(parentFolder) { return "In iCloud Drive, which keeps it on your other devices too." }
            return "In “\(parentFolder.lastPathComponent)”."
        }
    }

    /// The welcome screen's words on what a vault is and where it lives, which a person who skipped the tour has not read:
    /// not the tour's words again (its first page says the notes are plain files and that Obsidian vaults open as they are).
    static func welcomeSummary(deviceName: String) -> String {
        "A vault is a folder of your notes: on this \(deviceName), or in iCloud Drive to have them on your other devices too."
    }

    /// Whether a folder is in iCloud Drive, whose folders live under "Mobile Documents" on iOS, iPadOS and macOS.
    static func isInICloudDrive(_ folder: URL) -> Bool {
        folder.standardizedFileURL.pathComponents.contains("Mobile Documents")
    }
}
