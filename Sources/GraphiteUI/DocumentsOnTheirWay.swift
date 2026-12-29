/**
 * File: DocumentsOnTheirWay.swift
 * -------------------------------
 * Layer: UI
 * Description: Which tab of a window waits for its file while something else is shown, and since when, so the views that
 *              stand in for the file one after the other show one wheel, once. Of several files loaded behind the tab
 *              in front, the one asked for last ends up in front. Until the window's first file shows, its file list waits.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore

/// The files a window's tabs wait for. At a launch two views stand in for the documents: one while the vault opens, one
/// while the front tab's file is read. Each counted its own moment before it showed a wheel, so a launch showed a blank
/// page, a wheel, and a blank page again; they share one wait here.
@MainActor @Observable
final class DocumentsOnTheirWay {
    /// The tab in front as the vault's tabs came back, until its file has loaded: a phone's bar does not name the file over
    /// an empty page meanwhile.
    private(set) var tabBeingRestored: UUID?
    /// Until the window's first file has been drawn, or it opens on none, or half a second has passed. A Mac window's document
    /// controls come then, in one piece with the file's own: built before it, they were taken out and built again twice in each
    /// launch, and built with it, they kept its text from the screen for as long as they took (Docs/Snappiness-Mac-todo.md
    /// sections 9 and 14).
    private(set) var isFirstFileAwaited = true
    static let longestWaitForFirstFile = Duration.milliseconds(500)
    /// The tab whose file is the window's first.
    @ObservationIgnored private var tabOfFirstFile: UUID?
    /// Whether a window's file list still waits for the file the window comes up with, while nobody can see the list
    /// (`FileListAfterFirstFile`): making it is about a third of the work before a launch's first frame. Once it ended it
    /// never begins again in the window, as the list would be made anew.
    private(set) var isFileListHeldBack = false
    @ObservationIgnored private var hasFileListWaited = false
    /// From the file's arrival, so that it is laid out and drawn first: the list then takes the main thread for a moment.
    static let restBeforeFileList = Duration.milliseconds(450)
    /// For a file that is slow to come, as one that iCloud still downloads.
    static let longestWaitForFileList = Duration.seconds(2)
    /// A file being loaded into a tab behind the one in front.
    private struct Filling {
        let identifier: UUID
        let tabID: UUID
        /// The tab in front that the filled one comes forward instead of.
        var frontTabID: UUID
    }

    /// The tabs being filled behind the one in front, the one asked for last at the end.
    private var fillings: [Filling] = []
    /// The new tab a file is being loaded into while the tab in front stays there; the one in front shows the progress of
    /// a slow file (`TabDocumentView`).
    var tabFilledBehindTheFront: UUID? { fillings.last?.tabID }
    @ObservationIgnored private let clock: any ApplicationClock
    @ObservationIgnored private var waitBegan: Duration?

    init(clock: any ApplicationClock) {
        self.clock = clock
    }

    /// A file is loaded into `tabID` while `frontTabID` is in front. What names this load to the functions below, or nil
    /// when the file goes into the tab in front itself: asked for last, it stays there when files asked for before arrive.
    func beginFilling(_ tabID: UUID, whileInFront frontTabID: UUID) -> UUID? {
        guard tabID != frontTabID else {
            fillings = []
            return nil
        }
        let filling = Filling(identifier: UUID(), tabID: tabID, frontTabID: frontTabID)
        fillings.append(filling)
        return filling.identifier
    }

    /// The file of a filled tab is there. True when the tab comes to the front: `frontTabID` is still the tab that was in
    /// front as the file was asked for, or one that came forward from an earlier load, never one chosen since. The files
    /// asked for before it then stay behind, and those asked for after it come forward instead of it.
    func comesToFront(filling identifier: UUID, insteadOf frontTabID: UUID) -> Bool {
        guard let index = fillings.firstIndex(where: { filling in filling.identifier == identifier }),
              fillings[index].frontTabID == frontTabID else { return false }
        let tabID = fillings[index].tabID
        fillings.removeSubrange(...index)
        for laterIndex in fillings.indices where fillings[laterIndex].frontTabID == frontTabID { fillings[laterIndex].frontTabID = tabID }
        return true
    }

    func endFilling(_ identifier: UUID?) {
        fillings.removeAll { filling in filling.identifier == identifier }
    }

    /// Whether `tabID` still waits for the file it was left on: another tab's file has its name shown meanwhile.
    func isRestoringFile(ofTab tabID: UUID?) -> Bool {
        guard let tabBeingRestored else { return false }
        return tabBeingRestored == tabID
    }

    /// The first stand-in appeared; a later one goes on with the same wait.
    func beginWait() {
        if waitBegan == nil { waitBegan = clock.now }
    }

    /// The vault's tabs are there: the wait goes on for the file of `tabID`, or ends with nil, when none is open.
    func waitForFile(ofRestoredTab tabID: UUID?) {
        tabBeingRestored = tabID
        if tabID == nil {
            endWaitForRestoredFile()
            endWaitForFirstFile()
        } else if isFirstFileAwaited {
            tabOfFirstFile = tabID
            if !hasFileListWaited {
                hasFileListWaited = true
                isFileListHeldBack = true
                showFileList(after: Self.longestWaitForFileList)
            }
            Task { [weak self, clock] in
                try? await clock.sleep(for: Self.longestWaitForFirstFile) // never cancelled: ending early is harmless
                self?.endWaitForFirstFile()
            }
        }
    }

    private func endWaitForRestoredFile() {
        tabBeingRestored = nil
        waitBegan = nil
        if isFileListHeldBack { showFileList(after: Self.restBeforeFileList) }
    }

    /// `tabID` shows its file, or why it cannot, in the update of the window that is under way: when that is on the screen, the
    /// wait for the first file is over.
    func documentShown(inTab tabID: UUID) {
        guard isFirstFileAwaited, tabID == tabOfFirstFile else { return }
        // The last thing the main run loop does before it rests, after the window's layout and drawing. A task alone ran before
        // them, and the controls were then made before the text was drawn after all (measured 2026-12-29).
        let beforeRest = CFRunLoopActivity.beforeWaiting.rawValue
        let whenDrawn = CFRunLoopObserverCreateWithHandler(kCFAllocatorDefault, beforeRest, false, CFIndex.max) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.endWaitForFirstFile() } // never cancelled: ending twice is harmless
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), whenDrawn, .commonModes)
        // Without it a window that shows the file in this very moment of rest would leave the observer to the next event.
        CFRunLoopWakeUp(CFRunLoopGetMain())
    }

    private func endWaitForFirstFile() {
        if isFirstFileAwaited { isFirstFileAwaited = false }
    }

    private func showFileList(after rest: Duration) {
        Task { [weak self, clock] in
            try? await clock.sleep(for: rest) // never cancelled: ending twice is harmless
            self?.showFileList()
        }
    }

    /// The file list waits no longer, as when it comes into sight.
    func showFileList() {
        if isFileListHeldBack { isFileListHeldBack = false }
    }

    /// The file a tab was given is there, or cannot be.
    func fileArrived(inTab tabID: UUID) {
        if tabBeingRestored == tabID { endWaitForRestoredFile() }
    }

    /// How long a stand-in still stays quiet before it shows its wheel; nothing once the wait can be noticed.
    var remainingDelay: Duration {
        let delay = Duration.seconds(DelayedAppearance.delaySeconds)
        guard let waitBegan else { return delay }
        return max(.zero, delay - (clock.now - waitBegan))
    }
}

extension WorkspaceModel {
    /// The file the tab still shows was chosen again while another one loads in its place: that one, asked for before, does not
    /// come any more. A slow file, as one in iCloud, took the place of the note the person had gone back to.
    func keepShownFile(inTab tabID: UUID) {
        guard let document = tabDocuments[tabID], document.isOpening, document.requestedPath != document.loadedPath else { return }
        document.requestIdentifier = UUID()
        document.requestedPath = document.loadedPath
        document.isOpening = false
        guard let replacedMove = document.historyMoveUnderWay else { return }
        document.historyMoveUnderWay = nil
        _ = layout.moveInHistory(ofTab: tabID, steps: -replacedMove.steps)
    }
}
