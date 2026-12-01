/**
 * File: WelcomeTourPhoneCopy.swift
 * --------------------------------
 * Layer: UI
 * Description: The iPhone's own welcome tour, page by page: five short pages in plain words, each with a picture the app
 *              draws of the iPhone's screens, and nothing about Apple Pencil, recordings or a sidebar.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation

/// The iPhone's tour is written for someone who has never heard of Markdown or a vault, and each page fits one screen of
/// a current iPhone at the standard text size. Every place named is named as the phone labels it (Find, New Note, Add,
/// the three view buttons, Back), so a reader can find it. An expert's way in stays one line further (`>` in Find,
/// Source).
extension WelcomeTourCopy {
    static let phoneWelcome = WelcomeTourPageContent(
        systemImage: "note.text",
        title: "Welcome to Graphite",
        summary: "Notes on your iPhone, kept as ordinary files that belong to you.",
        points: [
            WelcomeTourPoint(systemImage: "square.and.pencil", title: .words("Just start writing"),
                             detail: "The round button at the bottom of the screen starts a new note."),
            WelcomeTourPoint(systemImage: "lock.shield", title: .words("No account"),
                             detail: "Your notes stay on this iPhone, or in iCloud Drive if you choose. Graphite never uploads them."),
            WelcomeTourPoint(systemImage: "arrow.triangle.2.circlepath", title: .words("Works with Obsidian"),
                             detail: "Already use Obsidian? Open its vault, and both apps share the same notes.")
        ],
        pointLayout: .list,
        screenshots: [],
        phonePage: WelcomeTourPhonePage(picture: .note))

    static let phoneVault = WelcomeTourPageContent(
        systemImage: "folder",
        title: "Your notes live in a folder",
        summary: "Graphite keeps your notes in a folder called a vault. Each note is a file you can also see in the Files app.",
        points: [
            WelcomeTourPoint(systemImage: "icloud", title: .words("On this iPhone or in iCloud Drive"),
                             detail: "A vault in iCloud Drive shows up on your iPad and Mac too. One on this iPhone stays here."),
            WelcomeTourPoint(systemImage: "chevron.down.circle", title: .words("Switch vaults"),
                             detail: "Tap the vault's name at the top of your files.")
        ],
        pointLayout: .list,
        screenshots: [],
        phonePage: WelcomeTourPhonePage(picture: .vault))

    static let phoneWriting = WelcomeTourPageContent(
        systemImage: "eye",
        title: "Read and write",
        summary: "Tap the text to write. The three buttons at the top change how a note looks.",
        points: [
            WelcomeTourPoint(systemImage: "book", title: .words("Reading"), detail: "The finished note, with nothing to change by accident."),
            WelcomeTourPoint(systemImage: "eye", title: .words("Live Preview"), detail: "Write, and see bold, lists and links as you type."),
            WelcomeTourPoint(systemImage: "chevron.left.forwardslash.chevron.right", title: .words("Source"),
                             detail: "The plain text of the file, for those who know Markdown."),
            WelcomeTourPoint(systemImage: "plus.circle.fill", title: .words("Add"),
                             detail: "Above the keyboard: photos, a scan, a file, a table or a link to another note.")
        ],
        pointLayout: .list,
        screenshots: [],
        phonePage: WelcomeTourPhonePage(picture: .writing))

    static let phoneFinding = WelcomeTourPageContent(
        systemImage: "magnifyingglass",
        title: "Find any note",
        summary: "Find, at the bottom of the screen, opens a note when you type a few letters of its name.",
        points: [
            WelcomeTourPoint(systemImage: "clock", title: .words("Recent notes first"),
                             detail: "Before you type, Find lists today's note and the notes you opened last."),
            WelcomeTourPoint(systemImage: "chevron.backward", title: .words("Back"),
                             detail: "Back at the top returns to your files. Touch and hold it to see the notes you came from."),
            WelcomeTourPoint(systemImage: "bolt", title: .words("Commands"),
                             detail: "Type > first in Find to run a command instead, such as New Folder.")
        ],
        pointLayout: .list,
        screenshots: [],
        phonePage: WelcomeTourPhonePage(picture: .finding))

    static let phoneGettingStarted = WelcomeTourPageContent(
        systemImage: "checkmark.seal",
        title: "Ready when you are",
        summary: "Open a vault you have, start a new one, or try Graphite first with the Guide vault.",
        points: [
            WelcomeTourPoint(systemImage: "folder", title: .words("Open Folder as Vault"),
                             detail: "Such as an Obsidian vault in iCloud Drive."),
            WelcomeTourPoint(systemImage: "plus.rectangle.on.folder", title: .words("Create New Vault"),
                             detail: "On this iPhone, or in iCloud Drive to have it on your other devices."),
            WelcomeTourPoint(systemImage: "exclamationmark.bubble", title: .words("This is a beta"),
                             detail: "Things will break. Share a screenshot with TestFlight to tell the developer.",
                             destination: ProjectAddresses.issues)
        ],
        pointLayout: .list,
        screenshots: [],
        phonePage: WelcomeTourPhonePage(picture: nil))
}

/// What makes a page one of the iPhone's: it is laid out for a phone's screen, with a picture the app draws of the
/// phone's own screens, or none, in place of screenshots.
struct WelcomeTourPhonePage {
    let picture: WelcomeTourPhonePicture?
}
