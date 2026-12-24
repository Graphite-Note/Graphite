/**
 * File: SettingsDevice.swift
 * --------------------------
 * Layer: UI
 * Description: The kind of device Settings is written for: the Mac, an iPad, or a phone, which has neither Apple Pencil
 *              nor a keyboard to speak of.
 *
 * Authors: Bahey Shalash
 * Version: 0.9
 * Date: 24/12/2026
 */

import GraphiteCore
#if canImport(UIKit)
import UIKit
#endif

/// What Settings offers and says differs by device, not by window width: an iPad in a narrow window still has its
/// Pencil and its keyboard, and a phone has neither (HUNT-248, HUNT-255). One value, so the choice can be tested.
enum SettingsDevice {
    case mac, pad, phone

    /// On the main actor, as `UIDevice` is; Settings asks from its views.
    @MainActor static var current: SettingsDevice {
        #if os(macOS)
        .mac
        #else
        UIDevice.current.userInterfaceIdiom == .phone ? .phone : .pad
        #endif
    }

    /// The device callouts written for one device name (`> [!iphone]-`): those for this one start open.
    var calloutDevice: CalloutDevice {
        switch self {
        case .mac: .mac
        case .pad: .ipad
        case .phone: .iphone
        }
    }

    /// Settings' words for this device: a phone's text names no Pencil, pointer, sidebar or file of the vault's settings
    /// folder (the iPhone review of 2026-12-01); the iPad and the Mac keep theirs.
    func text(onPhone phoneText: String, elsewhere otherText: String) -> String {
        self == .phone ? phoneText : otherText
    }

    /// What Settings calls the switches for Graphite's features: Obsidian's term on the iPad and the Mac, and on a phone the plain
    /// word for what they are, a person who never used Obsidian not knowing what a plugin is (the iPhone review of 2026-12-03).
    var corePluginsName: String { self == .phone ? "Features" : "Core Plugins" }

    /// "Settings › Features" or "Settings › Core Plugins": how a message sends a person to the switches.
    @MainActor static var corePluginsPath: String { "Settings › " + current.corePluginsName }

    /// Whether a note's ••• menu has Add Property: not beside an iPad's wide window. A phone has it in every width, iPhone
    /// Duo being one closed and open.
    func noteMenuOffersAddProperty(isCompactWidth: Bool) -> Bool { self != .pad || isCompactWidth }

    /// The one line a phone's Settings says where a setting is kept in the vault, for Obsidian to read too.
    static let sharedWithObsidian = "Shared with Obsidian."

    /// What Settings › Appearance says about changing the note's size quickly: a phone is not told about keys.
    var quickFontSizeAdjustmentSummary: String {
        switch self {
        case .mac: "Press ⌘+, ⌘– and ⌘0 to change the size of the notes' text."
        case .pad: "Pinch a note with two fingers, or press ⌘+, ⌘– and ⌘0 on a keyboard."
        case .phone: "Pinch a note with two fingers."
        }
    }
}
