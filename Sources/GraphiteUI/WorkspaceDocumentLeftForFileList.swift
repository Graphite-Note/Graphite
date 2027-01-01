/**
 * File: WorkspaceDocumentLeftForFileList.swift
 * --------------------------------------------
 * Layer: UI
 * Description: The iPhone's Home: the file list comes to the front at the vault's root, and the file left for it
 *              closes, as leaving a note in Notes does, with an empty tab in its place that keeps the tab's history.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 01/01/2027
 */

import Foundation
import GraphiteCore

/// On a phone, Home (its button beside Back, or the swipe from the left edge) takes the file in front to the file list.
/// Until HUNT-401 the file stayed in the tab behind the list, and a launch with the list in front opened it again
/// (reported on #220: a picture opened once came back at every launch). The next launch opens on a note again since 2026-12-24,
/// the opening note or the last one, never a picture (`WorkspaceModel.landingNote`). The file is closed once the list is in
/// front, with an empty tab in its place: the other tabs stay, and Reopen Closed Tab brings it back. The empty tab goes
/// on with the closed tab's history (decided 2026-12-04, when Back became the previous note): the next file opened from
/// the list is added after the closed one, so Back from it goes to it, as Back goes to the previous note anywhere else.
extension WorkspaceModel {
    /// The phone's Home: the file in front leaves for the file list (`leaveDocumentForFileList`), and the list shows the
    /// vault's root, the files with no search and no plugin's view (`showFileTree`), scrolled to its top
    /// (`fileListHomeRequest`). The folders stay as they were: opening a note opens none of them (asked 2026-12-07; Home's
    /// Show in File List shows the way down to it), and Home closes none, so the folder a note was opened from is still
    /// open when the list comes back (asked 2026-12-09, #220). The root view brings the list to the front.
    func showVaultRootForPhoneHome() {
        leaveDocumentForFileList()
        showFileTree()
        fileListHomeRequest += 1
    }

    /// Home is taking the active tab's file to the file list: it closes once the list is in front.
    func leaveDocumentForFileList() {
        let activeTab = layout.activeTab
        tabLeftForFileList = activeTab.path == nil ? nil : activeTab.id
    }

    /// The document came back to the front before it closed, as when its row is chosen again: it stays open.
    func keepDocumentLeftForFileList() {
        tabLeftForFileList = nil
    }

    /// The slide from the note to the list has ended: the file Home left closes, and a file being shown in the list is
    /// scrolled to once more, now that the bars are over the list (`FileListReveal`). Closing takes the window 45 to 75 ms of
    /// the main thread in one go, so a list a finger is already scrolling lies still first (HUNT-2162).
    func phoneFileListCameToRestInFront() {
        fileTreeContents.listCameToRestInFront()
        Task {
            await fileTreeContents.listLiesStill()
            await closeDocumentLeftForFileList()
        }
    }

    /// Closes the file Home left for the file list, once the list is in front (or before another file opens): its
    /// changes are saved first, and a file that cannot be saved stays open, as a tab that is closed does.
    func closeDocumentLeftForFileList() async {
        guard let tabID = tabLeftForFileList else { return }
        guard layout.tab(withID: tabID)?.path != nil else {
            tabLeftForFileList = nil
            return
        }
        guard await saveBeforeClosing([tabID]) else {
            tabLeftForFileList = nil
            return
        }
        // Shown again while it saved: it stays.
        guard tabLeftForFileList == tabID else { return }
        tabLeftForFileList = nil
        guard let groupID = layout.group(containing: tabID)?.id else { return }
        // An empty tab takes its place in front, so the list stays in front rather than a tab beside it, and the next
        // file opened goes into it, after the closed file in the history the empty tab goes on with. The closed file
        // reopens as a closed tab's does. Histories are not saved: a launch starts each tab's afresh.
        if layout.activeTab.id == tabID { layout.addTab(inGroup: groupID, continuedHistory: layout.tab(withID: tabID)?.history) }
        layout.closeTab(tabID)
        removeTabDocuments([tabID])
    }
}
