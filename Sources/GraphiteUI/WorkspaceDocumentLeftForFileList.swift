/**
 * File: WorkspaceDocumentLeftForFileList.swift
 * --------------------------------------------
 * Layer: UI
 * Description: A phone's Back from a tab's first file to the file list closes that file, as leaving a note in Notes
 *              does: the next file opened starts a history of its own, and a launch with the list in front shows the list.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 02/12/2026
 */

import Foundation
import GraphiteCore

/// On a phone, Back from the file opened from the file list goes to the list (`PhoneBackTarget.fileList`). Until HUNT-401 the
/// file stayed in the tab behind the list: the next file opened from the list was added after it in the tab's history,
/// so Back from that file went to it again, and a launch with the list in front opened it again (reported on #220: a
/// picture opened once came back at every launch). The file is now closed once the list is in front, with an empty
/// tab in its place: the other tabs stay, and Reopen Closed Tab brings it back. The Back menu's Files does the same
/// since the Files button beside Back went (2026-12-03), as going back to a list leaves the pages opened from it.
extension WorkspaceModel {
    /// Back is taking the active tab's file to the file list: it closes once the list is in front.
    func leaveDocumentForFileList() {
        let activeTab = layout.activeTab
        tabLeftForFileList = activeTab.path == nil ? nil : activeTab.id
    }

    /// The document came back to the front before it closed, as when its row is chosen again: it stays open.
    func keepDocumentLeftForFileList() {
        tabLeftForFileList = nil
    }

    /// Closes the file Back left for the file list, once the list is in front (or before another file opens): its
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
        // An empty tab takes its place in front, so the list stays in front rather than a tab beside it, and the
        // next file opened goes into it with a history of its own. The closed file reopens as a closed tab's does.
        if layout.activeTab.id == tabID { layout.addTab(inGroup: groupID) }
        layout.closeTab(tabID)
        removeTabDocuments([tabID])
    }
}
