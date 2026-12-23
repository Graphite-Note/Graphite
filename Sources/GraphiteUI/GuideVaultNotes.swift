/**
 * File: GuideVaultNotes.swift
 * ---------------------------
 * Layer: UI
 * Description: The note of the Graphite Guide vault that shows each topic of the Guide in use.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 22/12/2026
 */

import GraphiteCore

extension GuideTopic {
    /// The note of the Graphite Guide vault of `device` that shows this topic working, as a path inside the vault without
    /// `.md`, or nil for a topic that vault has no note about (Apple Pencil on an iPhone). `GuideVaultTests` checks each exists.
    func guideVaultNote(on device: GuideDevice) -> String? {
        let hasPencil = device == .iPad || device == .iPhoneDuo
        let pdfFolder = hasPencil ? "3 Handwriting and PDFs/" : "3 PDFs and recordings/"
        return switch self {
        case .vaults: "8 Files and other apps/What a vault is"
        case .syncAndObsidian: "8 Files and other apps/Where a vault can live"
        case .fileRecovery: "8 Files and other apps/Backups"
        case .drawings: device == .mac ? nil : pdfFolder + "Drawings in notes"
        case .pencilTools: hasPencil ? pdfFolder + "Pencil tools" : nil
        case .annotatingPDFs:
            pdfFolder + (hasPencil ? "Writing on slides" : device == .mac ? "PDF markup on the Mac" : "Reading and highlighting PDFs")
        case .notebooks: hasPencil ? pdfFolder + "Notebooks and paper" : nil
        case .recording: pdfFolder + "Recording a lecture"
        case .firstNote: "1 Learn Graphite/Lesson 2 - Your first note"
        case .readAndWrite: "1 Learn Graphite/Lesson 3 - Making text look good"
        case .formatting: "4 Making notes look good/Headings and text"
        case .embeds, .imagesAndAttachments: "4 Making notes look good/Pictures and embeds"
        case .listsAndTasks: "4 Making notes look good/Lists and tasks"
        case .tables: "4 Making notes look good/Tables"
        case .calloutsMathAndCode: "4 Making notes look good/Quotes and callouts"
        case .links: "5 Connecting notes/Links and backlinks"
        case .propertiesAndTags: "5 Connecting notes/Tags and properties"
        case .search, .quickSwitcherAndCommands: "5 Connecting notes/Search"
        case .bases: "5 Connecting notes/Bases"
        case .canvas: "5 Connecting notes/Canvas"
        case .graphAndMap: "5 Connecting notes/Graph and map"
        case .templatesAndDailyNotes: "5 Connecting notes/Daily notes and templates"
        case .filesAndFolders, .tabsAndSplit, .library: "7 Making it yours/Library and list"
        case .appearance: "7 Making it yours/Themes and snippets"
        case .corePlugins, .communityPlugins: "7 Making it yours/Plugins"
        case .keyboardShortcuts: device == .iPhone ? nil : "7 Making it yours/Keyboard shortcuts"
        case .readAloud: pdfFolder + "Read aloud"
        case .mathSnippets, .sourceCodeAndFeedback: nil
        }
    }
}
