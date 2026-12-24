/**
 * File: LibraryFailureNotice.swift
 * --------------------------------
 * Layer: UI
 * Description: The words of the library's notices about what went wrong with a folder's look.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

extension LibraryFailure {
    var noticeTitle: String {
        switch self {
        case .styleNotSaved: "Folder Look Not Saved"
        case .finderLookNotWritten: "Finder Not Updated"
        case .folderStylesSetAside, .folderStylesUnreadable, .folderUnreadable: "Folder Colors Reset"
        }
    }

    /// What the library tells the person once; a folder it cannot list is shown in place instead.
    var noticeMessage: String? {
        switch self {
        case .styleNotSaved:
            "Graphite could not write the folder's color to “.obsidian/graphite-folder-styles.json”. The folder is unchanged."
        case .finderLookNotWritten:
            "The folder's look is saved for Graphite, but Finder could not be given it, so Finder still shows the folder as before."
        case .folderStylesSetAside(let keptCopyName):
            "“.obsidian/graphite-folder-styles.json” was not in a form Graphite can read, so it was kept as “\(keptCopyName)” and the folders show plain."
        case .folderStylesUnreadable:
            "“.obsidian/graphite-folder-styles.json” is not in a form Graphite can read, so the folders show plain. The file is left as it is."
        case .folderUnreadable:
            nil
        }
    }
}
