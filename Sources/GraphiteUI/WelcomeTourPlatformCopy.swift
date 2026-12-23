/**
 * File: WelcomeTourPlatformCopy.swift
 * -----------------------------------
 * Layer: UI
 * Description: The words of the welcome tour that differ between the iPad, the iPhone and the Mac, or that several of its
 *              pages share.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import Foundation

/// The parts of the welcome tour's words that differ between iPad and iPhone and the Mac,
/// or that several pages share.
extension WelcomeTourCopy {
    static let yourFolderPoint = WelcomeTourPoint(
        systemImage: "folder", title: .words("Your folder, your files"),
        detail: "Notes are Markdown, notebooks are PDFs, drawings are images. Obsidian, Files and Preview open every one of them.")

    static let openSourcePoint = WelcomeTourPoint(
        systemImage: "chevron.left.forwardslash.chevron.right", title: .words("Open source"),
        detail: "Every line of Graphite is public on GitHub: read it, build it, improve it.", destination: sourceCodeAddress)

    /// On the Mac, what sets Graphite apart is that it is a Mac app through and through, open
    /// and light; on iPad and iPhone it is Apple Pencil next to ordinary files. The speed
    /// point names only what the code does and what was measured (Docs/Coverage.md,
    /// 2026-10-15: a vault of 36,392 files opens on the Mac).
    static var welcomeSummary: String {
        #if os(macOS)
        "A native Mac app for Markdown notes and PDFs: open source, light on memory and fast on large vaults. " +
        "Everything is an ordinary file in a folder you own."
        #else
        "Markdown notes, Apple Pencil handwriting, annotated PDFs and lecture recordings, in one app. " +
        "Everything is an ordinary file in a folder you own."
        #endif
    }

    static var welcomePoints: [WelcomeTourPoint] {
        #if os(macOS)
        [
            WelcomeTourPoint(systemImage: "macwindow", title: .words("Native, not a web page"),
                             detail: "Written in Swift with SwiftUI and AppKit: real Mac menus, shortcuts, windows and text. " +
                                     "No browser engine draws your notes; one starts only for community plugins you turn on."),
            openSourcePoint,
            WelcomeTourPoint(systemImage: "gauge.with.dots.needle.33percent", title: .words("Fast and light"),
                             detail: "A vault opens without waiting for a full scan, search reads an index kept on disk, " +
                                     "and the whole vault is never loaded into memory. Tried on a vault of 36,000 files."),
            yourFolderPoint
        ]
        #else
        [
            yourFolderPoint,
            WelcomeTourPoint(systemImage: "lock.shield", title: .words("No account, no server"),
                             detail: "Your notes stay on this device, or in iCloud Drive if you keep the vault there. " +
                                     "Graphite never uploads them."),
            openSourcePoint
        ]
        #endif
    }

    /// The Mac's search is in the window's toolbar, not in the sidebar.
    static var findingDetail: String {
        let palettes = "The Quick Switcher (⌘O) opens a note by name, and the Command Palette (⌘P, or ⇧⌘P on the Mac) runs any command."
        #if os(macOS)
        return "Search every file from the field at the top right of the window. " + palettes
        #else
        return "Search every file from the sidebar. " + palettes
        #endif
    }

    /// The Mac starts a recording from its menu bar: its toolbar shows no microphone.
    static var recordingDetail: String {
        #if os(macOS)
        "Tools › Record Audio or Record Video records into the vault while you keep writing."
        #else
        "The microphone button records audio or video into the vault while you keep writing."
        #endif
    }

    static var newBaseDetail: String {
        #if os(macOS)
        "New Base, in the New Note button's menu, makes one, and a note can embed it as it embeds another note."
        #else
        "New › Base makes one, and a note can embed it as it embeds another note."
        #endif
    }

    static var dailyNoteDetail: String {
        #if os(macOS)
        "Insert a template into a note, or open today's daily note from the New Note button's menu."
        #else
        "Insert a template into a note, or open today's daily note from New."
        #endif
    }

    /// The Mac has no choice of app icons.
    static var appearanceDetail: String {
        #if os(macOS)
        "Light or dark, the accent color, fonts, and your vault's Obsidian theme and snippets."
        #else
        "Light or dark, the accent color, fonts, the app icon, and your vault's Obsidian theme and snippets."
        #endif
    }

    /// The Mac's New Note button has a menu; a notebook, written in with Apple Pencil, is not made there.
    static var newItemDetail: String {
        #if os(macOS)
        "The New Note button makes a note; its menu makes a canvas, a base, today's daily note or a folder, and imports PDFs and images."
        #else
        "The New button makes a note, a notebook, a canvas, a base or today's daily note, and imports PDFs and images."
        #endif
    }

    static var guideLocationDetail: String {
        #if os(macOS)
        "The Guide goes from your first note to every feature, one step at a time. Open it from Help › Graphite Guide."
        #else
        "The Guide goes from your first note to every feature, one step at a time. Open it from Settings › General › Guide."
        #endif
    }

    static var betaFeedbackDetail: String {
        #if os(macOS)
        "Things will break. In the TestFlight app, choose Graphite Note, then Send Beta Feedback, to tell the developer, " +
        "or open an issue on GitHub."
        #else
        "Things will break. Take a screenshot and share it with TestFlight to send your feedback straight to the developer, " +
        "or open an issue on GitHub."
        #endif
    }

    static var settingsSummary: String {
        #if os(macOS)
        "Open Settings from the Graphite menu, or with ⌘,. As in Obsidian, every feature is a core plugin you can switch off."
        #else
        "Settings is the gear beside the vault's name in the sidebar (on iPhone, in the file list), or ⌘, with a keyboard. As in Obsidian, every feature is a core plugin you can switch off."
        #endif
    }

    /// The Mac's New button is a menu, which the iPad's New picture does not show.
    static var vaultScreenshots: [WelcomeTourScreenshot] {
        let library = WelcomeTourScreenshot(label: "Library", assetName: "WelcomeTourLibrary",
                                            accessibilityDescription: "The vault shown as a library: course folders, a note's thumbnail and a base.")
        #if os(macOS)
        return [library]
        #else
        return [library, WelcomeTourScreenshot(label: "New", assetName: "WelcomeTourNewItem",
                                               accessibilityDescription: "The New menu: Notebook, Note, Canvas, Base, Today's Daily Note, Import " +
                                                                         "and Folder.")]
        #endif
    }

    static var settingsScreenshots: [WelcomeTourScreenshot] {
        let corePlugins = WelcomeTourScreenshot(label: "Core Plugins", assetName: "WelcomeTourCorePlugins",
                                                accessibilityDescription: "Settings › Core Plugins, a switch for each feature.")
        #if os(macOS)
        return [corePlugins]
        #else
        return [corePlugins, WelcomeTourScreenshot(label: "Pencil", assetName: "WelcomeTourPencilSettings",
                                                   accessibilityDescription: "Settings › Pencil Drawings, with the Tools choice and the Apple " +
                                                                             "Pencil options.")]
        #endif
    }
}
