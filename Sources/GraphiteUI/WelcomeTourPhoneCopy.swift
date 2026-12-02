/**
 * File: WelcomeTourPhoneCopy.swift
 * --------------------------------
 * Layer: UI
 * Description: The iPhone's own welcome tour, page by page: what Graphite can do, in seven short pages of plain words,
 *              each with a picture the app draws of the iPhone's screens, and nothing about Apple Pencil, recordings or a
 *              sidebar.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 02/12/2026
 */

import Foundation

/// The iPhone's tour shows what Graphite can do, as the iPad's does, written for someone who has never heard of
/// Markdown or a vault: plain files, writing, organizing, bases, finding, syncing and the rest, then how to start. Each
/// page fits one screen of a current iPhone at the standard text size. Every place named is named as the phone labels
/// it (Find, New Note, Add, Links, Back, Files, the book, the eye and `</>`), so a reader can find it.
extension WelcomeTourCopy {
    static let phoneWelcome = WelcomeTourPageContent(
        systemImage: "note.text",
        title: "Welcome to Graphite",
        summary: "Notes on your iPhone, kept as plain files in a folder that belongs to you.",
        points: [
            WelcomeTourPoint(systemImage: "doc.text", title: .words("Plain files"),
                             detail: "Each note is a Markdown file in a folder called a vault. The Files app sees them too."),
            WelcomeTourPoint(systemImage: "lock.shield", title: .words("No account"),
                             detail: "Notes stay on this iPhone, or in iCloud Drive if you choose. Graphite never uploads them."),
            WelcomeTourPoint(systemImage: "arrow.triangle.2.circlepath", title: .words("Works with Obsidian"),
                             detail: "Open an Obsidian vault as it is, and both apps share the same notes.")
        ],
        pointLayout: .list,
        screenshots: [],
        phonePage: WelcomeTourPhonePage(picture: .note))

    static let phoneWriting = WelcomeTourPageContent(
        systemImage: "square.and.pencil",
        title: "Write",
        summary: "Tap the text to write. The book, the eye and </> at the top change how the note looks.",
        points: [
            WelcomeTourPoint(systemImage: "eye", title: .words("Reading, Live Preview or Source"),
                             detail: "The finished note; bold and lists drawn as you type; or the plain Markdown."),
            WelcomeTourPoint(systemImage: "keyboard", title: .words("The bar above the keyboard"),
                             detail: "Headings, bold, lists and links. Touch and hold it to choose its buttons."),
            WelcomeTourPoint(systemImage: "plus.circle.fill", title: .words("Add"),
                             detail: "First on the bar: photos, a scan, a file, a link to a note, a table or a drawing.")
        ],
        pointLayout: .list,
        screenshots: [],
        phonePage: WelcomeTourPhonePage(picture: .writing))

    static let phoneOrganizing = WelcomeTourPageContent(
        systemImage: "folder",
        title: "Organize",
        summary: "Folders, tags and properties keep notes in order, and links tie them together.",
        points: [
            WelcomeTourPoint(systemImage: "number", title: .words("Folders and tags"),
                             detail: "Put notes in folders, and tag them by typing # anywhere in a note."),
            WelcomeTourPoint(systemImage: "list.bullet.rectangle", title: .words("Properties"),
                             detail: "Add Property, under a note's title: a date, a status, an icon or a cover picture."),
            WelcomeTourPoint(systemImage: "link", title: .words("Links and backlinks"),
                             detail: "Type [[ to link to a note. Links, at the bottom, lists the notes that link here."),
            WelcomeTourPoint(systemImage: "point.3.connected.trianglepath.dotted", title: .words("Graph"),
                             detail: "See how your notes connect: the graph button sits at the top of your files.")
        ],
        pointLayout: .list,
        screenshots: [],
        phonePage: WelcomeTourPhonePage(picture: .organizing))

    static let phoneBases = WelcomeTourPageContent(
        systemImage: "tablecells",
        title: "Bases",
        summary: "A base is a table of your notes, made from their properties, that keeps itself up to date.",
        points: [
            WelcomeTourPoint(systemImage: "hand.tap", title: .words("Built by picking"),
                             detail: "Filter, Sort and Columns choose which notes show and how. Nothing to type."),
            WelcomeTourPoint(systemImage: "pencil", title: .words("Edit in the table"),
                             detail: "Change a status or a date in a cell, and the note changes with it."),
            WelcomeTourPoint(systemImage: "plus.circle.fill", title: .words("Make one"),
                             detail: "Type > New Base in Find. It is an Obsidian .base file, so Obsidian shows it too.")
        ],
        pointLayout: .list,
        screenshots: [],
        phonePage: WelcomeTourPhonePage(picture: .bases))

    static let phoneFinding = WelcomeTourPageContent(
        systemImage: "magnifyingglass",
        title: "Find everything",
        summary: "Find, at the bottom of the screen, opens a note from a few letters of its name.",
        points: [
            WelcomeTourPoint(systemImage: "clock", title: .words("Today's note and recents"),
                             detail: "Before you type, Find offers today's note and the notes you opened last."),
            WelcomeTourPoint(systemImage: "text.magnifyingglass", title: .words("Search inside notes"),
                             detail: "The search field under your files finds words in every note."),
            WelcomeTourPoint(systemImage: "chevron.right", title: .words("Commands"),
                             detail: "Type > first in Find to run a command, such as New Folder."),
            WelcomeTourPoint(systemImage: "chevron.backward", title: .words("Back and Files"),
                             detail: "Back goes to the note before, as in a browser; hold it to list them. The folder opens your files.")
        ],
        pointLayout: .list,
        screenshots: [],
        phonePage: WelcomeTourPhonePage(picture: .finding))

    static let phoneSyncAndMore = WelcomeTourPageContent(
        systemImage: "icloud",
        title: "Sync and more",
        summary: "Keep a vault in iCloud Drive and the same notes are on your iPad and Mac.",
        points: [
            WelcomeTourPoint(systemImage: "chevron.down.circle", title: .words("Several vaults"),
                             detail: "Tap the vault's name at the top of your files to switch, or to open another."),
            WelcomeTourPoint(systemImage: "puzzlepiece.extension", title: .words("Plugins"),
                             detail: "Turn features on or off in Settings › Core Plugins, and add Obsidian community plugins."),
            WelcomeTourPoint(systemImage: "doc.richtext", title: .words("PDFs and drawings"),
                             detail: "Read and mark up PDFs, and add a drawing to a note when words are not enough.")
        ],
        pointLayout: .list,
        screenshots: [],
        phonePage: WelcomeTourPhonePage(picture: .vaults))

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
