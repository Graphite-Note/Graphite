/**
 * File: WelcomeTourPhoneCopy.swift
 * --------------------------------
 * Layer: UI
 * Description: The iPhone's own welcome tour, page by page: four short pages of plain words for what a beginner needs
 *              (what Graphite keeps, writing and the bar above the keyboard, finding notes) and the last page, the one place
 *              to choose how to start. Each page has a picture the app draws of the iPhone's screens, and nothing is said of
 *              Apple Pencil, recordings or a sidebar.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 09/12/2026
 */

import Foundation

/// The iPhone's tour, written for someone who has never heard of Markdown or a vault. It had seven pages and a second
/// welcome screen after them (the iPhone review of 2026-12-03: a grandmother and a nurse met "vault", "Markdown", Bases and
/// Plugins before their first note, and the choices came twice); the pages for Organize, Bases and Sync and more are the
/// Guide's now. Each page fits one screen of a current iPhone at the standard text size, with at most three points. Every
/// place named is named as the phone labels it (Find Note, Search, Attach, Aa, the book, the page with a pen and `</>`), so a reader can
/// find it.
extension WelcomeTourCopy {
    static let phoneWelcome = WelcomeTourPageContent(
        systemImage: "note.text",
        title: "Welcome to Graphite",
        summary: "Notes on your iPhone, kept as plain files in a folder that belongs to you.",
        points: [
            WelcomeTourPoint(systemImage: "doc.text", title: .words("Plain files"),
                             detail: "Each note is an ordinary file in a folder, called a vault. Files, Obsidian and Preview open them too."),
            WelcomeTourPoint(systemImage: "lock.shield", title: .words("No account"),
                             detail: "Notes stay on this iPhone, or in iCloud Drive if you choose. Graphite never uploads them."),
            // Graphite's own strengths, as the iPad's first page puts them: Obsidian is named once, among the apps that open
            // the files, and not as a headline (2026-12-04: "Works with Obsidian" led with a competitor's name).
            openSourcePoint
        ],
        pointLayout: .list,
        screenshots: [],
        phonePage: WelcomeTourPhonePage(picture: .note))

    static let phoneWriting = WelcomeTourPageContent(
        systemImage: "square.and.pencil",
        title: "Write",
        summary: "Tap the text to write. A bar above the keyboard has what you reach for.",
        points: [
            WelcomeTourPoint(systemImage: "keyboard", title: .words("The bar above the keyboard"),
                             detail: "Attach, commands, links, undo, Aa for text style, and a button for lists and blocks."),
            WelcomeTourPoint(systemImage: "paperclip", title: .words("Attach"),
                             detail: "Photos, a scan, a file, a link to a note, a table or a drawing."),
            WelcomeTourPoint(systemImage: "long.text.page.and.pencil", title: .words("Three ways to look at a note"),
                             detail: "The book is Reading, the page with a pen is Live Preview, </> is Source: the plain text.")
        ],
        pointLayout: .list,
        screenshots: [],
        phonePage: WelcomeTourPhonePage(picture: .writing))

    static let phoneFinding = WelcomeTourPageContent(
        systemImage: "magnifyingglass",
        title: "Find your notes",
        summary: "Find Note, at the bottom of a note, opens another from a few letters of its name.",
        points: [
            WelcomeTourPoint(systemImage: "magnifyingglass", title: .words("Find Note"),
                             detail: "Type a few letters of a name. Type > first to run a command, such as New Folder."),
            WelcomeTourPoint(systemImage: "text.magnifyingglass", title: .words("Search inside notes"),
                             detail: "Search, at the bottom of your files, finds words in every note."),
            WelcomeTourPoint(systemImage: "number", title: .words("Folders, tags and links"),
                             detail: "Sort notes into folders, tag them with #, and link them by typing [[ and a note's name.")
        ],
        pointLayout: .list,
        screenshots: [],
        phonePage: WelcomeTourPhonePage(picture: .finding))

    /// The last page, which is the one place to choose how to start: its three buttons (`WelcomeTourStartChoices`) are the
    /// Guide Vault, Create New Vault and Open Folder as Vault, and no second welcome screen follows it.
    static let phoneGettingStarted = WelcomeTourPageContent(
        systemImage: "checkmark.seal",
        title: "Ready when you are",
        summary: "Look around in the Guide Vault, start a new vault, or open a folder you already have.",
        points: [
            WelcomeTourPoint(systemImage: "exclamationmark.bubble", title: .words("A test version"),
                             detail: "Graphite is still being tested. Your notes are plain files and stay yours. Report what you find.",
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
