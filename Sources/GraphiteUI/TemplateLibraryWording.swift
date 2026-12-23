/**
 * File: TemplateLibraryWording.swift
 * ----------------------------------
 * Layer: UI
 * Description: How the Templates folder's problems and a chosen file that cannot become a template are worded.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

import GraphiteCore

extension TemplateLibraryFailure {
    var title: String {
        switch self {
        case .notListed, .legacyTemplatesNotMoved: "Templates"
        case .couldNotKeep: "Template Not Saved"
        case .couldNotChange: "Template Not Changed"
        case .fileChange: "Templates"
        case .couldNotMakeGroup: "Group Not Made"
        }
    }

    var message: String {
        switch self {
        case .notListed:
            "Graphite could not list the Templates folder. Its files may not be available on this device, or Settings › Templates "
                + "may name a folder that cannot be read."
        case .legacyTemplatesNotMoved:
            "Graphite could not move your templates from “.obsidian/graphite-templates” into the Templates folder. They are still there."
        case .couldNotKeep(let templateName):
            "“\(templateName)” could not be saved as a template. Nothing was added."
        case .couldNotChange(let templateName):
            "“\(templateName)” could not be changed."
        case .fileChange(let message): message
        case .couldNotMakeGroup(let groupName):
            "The group “\(groupName)” could not be made. A group is a folder: its name may already be taken, or not be usable as a folder's name."
        }
    }
}

extension TemplateKind {
    /// The kind as a heading and in "Save as" commands.
    var title: String {
        switch self {
        case .cover: "Covers"
        case .paper: "Paper"
        case .note: "Note Templates"
        }
    }

    /// One template of the kind, as in "New Cover".
    var singularTitle: String {
        switch self {
        case .cover: "Cover"
        case .paper: "Paper"
        case .note: "Note Template"
        }
    }

    var systemImage: String {
        switch self {
        case .cover: "book.closed"
        case .paper: "doc.richtext"
        case .note: "doc.on.doc"
        }
    }
}

extension MyTemplateDraftError {
    var message: String {
        switch self {
        case .unreadable: "Graphite could not read this file."
        case .tooLarge: "This file is too large to make a template of."
        case .unsupported: "Choose a PDF or a picture."
        case .locked: "This PDF is locked. Unlock it first, then choose it again."
        }
    }
}
