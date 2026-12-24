/**
 * File: InkReplayModel.swift
 * --------------------------
 * Layer: UI
 * Description: A replay of a recording over the PDF or the drawing written during it: opening it, playing, moving in time, following the
 *              writing, closing.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import Foundation
import Observation
import PDFKit
import GraphiteCore
import GraphiteApple

/// Shows a replay's writing; `InkReplayPages` does it over a PDF view, `DrawingReplayStrips` over a drawing's canvas, and
/// tests note what is asked.
@MainActor
protocol InkReplayDisplay: AnyObject {
    /// Shows the writing made by this time of the recording, and dims the rest.
    func show(seconds: Double)
    /// Brings the page, or the part of a drawing (`DrawingReplayInk.parts`), into view, unless it is in view already.
    func bringIntoView(pageAt pageIndex: Int)
    /// Gives the pages their own ink back and lets every picture go.
    func stop()
}

/// What the display of a replay reports back.
struct InkReplayDisplayActions {
    /// A stroke written at this time of the recording was tapped or clicked.
    let strokeWasChosen: @MainActor (_ seconds: Double) -> Void
    /// The person scrolled the pages by hand.
    let personScrolled: @MainActor () -> Void
}

/// What a replay needs of the writing and the vault, read away from the main actor.
struct InkReplayReading: Sendable {
    let recordings: [InkRecording]
    let recording: InkRecording
    /// The audio file; nil when it is not found.
    let file: URL?
    /// When each page's strokes were written (`PDFInkRecordingReader.strokeDates(at:)`).
    let strokeDates: [[Double]]

    init(recordings: [InkRecording], recording: InkRecording, file: URL?, strokeDates: [[Double]]) {
        self.recordings = recordings
        self.recording = recording
        self.file = file
        self.strokeDates = strokeDates
    }

    /// Throws only when its task is cancelled.
    init(of chosenRecording: InkRecording, in snapshot: PDFBaselineSnapshot, vaultRoot: URL?, pdfLocation: URL) throws {
        recordings = PDFInkRecordingReader.recordings(at: snapshot.location)
        // Its address may have changed in the save, as after the recording was moved.
        let recording = recordings.first { recording in recording.start == chosenRecording.start } ?? chosenRecording
        self.recording = recording
        file = InkReplayFile.location(of: recording, vaultRoot: vaultRoot, besideFileAt: pdfLocation)
        strokeDates = try PDFInkRecordingReader.strokeDates(at: snapshot.location)
    }
}

/// The replay of one PDF pane or drawing editor: a recording played while the writing made during it appears on the pages.
///
/// The replay shows the PDF's file as it was saved when the player opened, from a snapshot no save replaces; nothing of the
/// PDF is changed. An edit from elsewhere closes it (`documentDidChange(to:)`), so it never shows ink that is not there.
/// A drawing is replayed as its canvas has it, saved or not (`DrawingReplay.swift`).
///
/// While it plays, the recording's time is read ten times a second. A page is drawn on only when a stroke of it comes, and
/// nothing runs while it is paused.
@MainActor @Observable
final class InkReplayModel {
    enum Phase: Equatable {
        case closed
        /// Opening; what is being waited for, in words, when it takes a while.
        case preparing(String)
        case ready
        case failed(String)
    }

    static let speeds: [Double] = [0.75, 1, 1.25, 1.5, 2]
    /// How often the recording's time is read while it plays.
    static let updateInterval = Duration.milliseconds(100)
    /// Play this close to the end starts from the beginning, as in other players.
    private static let endToleranceSeconds = 0.25

    typealias DisplayFactory = @MainActor (PDFView, PDFBaselineSnapshot, InkRecording, InkReplayDisplayActions) -> any InkReplayDisplay

    private(set) var phase = Phase.closed
    /// The recordings the ink was written during: a PDF's in page order, a drawing's as they were made. None for most.
    private(set) var recordings: [InkRecording] = []
    private(set) var recording: InkRecording?
    private(set) var elapsedSeconds = 0.0
    private(set) var lengthSeconds = 0.0
    private(set) var isPlaying = false
    /// Whether the pages go to where the writing is; not after the person scrolled away, until they ask.
    private(set) var followsWriting = true
    private(set) var speed = 1.0

    @ObservationIgnored private let clock: any ApplicationClock
    @ObservationIgnored private let makeAudio: @MainActor (URL) -> any InkReplayAudio
    @ObservationIgnored private let makeDisplay: DisplayFactory
    @ObservationIgnored private var audio: (any InkReplayAudio)?
    @ObservationIgnored private var display: (any InkReplayDisplay)?
    @ObservationIgnored private var timeline: InkReplayTimeline?
    @ObservationIgnored private var opening: Task<Void, Never>?
    @ObservationIgnored private var playing: Task<Void, Never>?
    @ObservationIgnored private var isScrubbing = false
    @ObservationIgnored private var lastFollowedPageIndex: Int?
    /// The version the replay shows (`PDFSession.changeVersion`, `DrawingCanvasController.changeCount`); nil until it is read.
    @ObservationIgnored private var shownChangeVersion: Int?

    init(clock: any ApplicationClock = LiveApplicationClock(),
         makeAudio: @escaping @MainActor (URL) -> any InkReplayAudio = { location in RecordingFileReplayAudio(location: location) },
         makeDisplay: @escaping DisplayFactory = { view, snapshot, recording, actions in
             InkReplayPages(view: view, snapshot: snapshot, recording: recording, actions: actions)
         }) {
        self.clock = clock
        self.makeAudio = makeAudio
        self.makeDisplay = makeDisplay
    }

    var isOpen: Bool { phase != .closed }

    // MARK: Opening and closing

    /// Finds the recordings the PDF's file names, so the command is offered. Read away from the main actor.
    func findRecordings(in session: PDFSession) async {
        guard !session.isPasswordProtected else { return }
        let snapshot = session.currentBaseline
        let found = await Task.detached(priority: .utility) { PDFInkRecordingReader.recordings(at: snapshot.location) }.value
        guard !Task.isCancelled else { return }
        offer(found)
    }

    /// The recordings the command offers.
    func offer(_ found: [InkRecording]) {
        if found != recordings { recordings = found }
    }

    /// Opens the player on `chosenRecording`, at its beginning and paused. The PDF is saved first: the replay reads its file.
    /// Writing stops, as the replay shows the ink itself.
    func open(_ chosenRecording: InkRecording, in session: PDFSession, shownBy viewer: PDFSessionViewer, linkActions: PDFLinkActions?) {
        guard let view = viewer.view else { return }
        session.isWriting = false
        open(chosenRecording, in: session, view: view, vaultRoot: linkActions?.sectionLinks?.vaultRoot)
    }

    /// - Parameter vaultRoot: The open vault's folder, where the recording's address leads.
    func open(_ chosenRecording: InkRecording, in session: PDFSession, view: PDFView, vaultRoot: URL?) {
        beginOpening(chosenRecording) { [weak self] in await self?.prepare(chosenRecording, in: session, view: view, vaultRoot: vaultRoot) }
    }

    /// Opens the player on writing that needs no file saved first, as a drawing's on its canvas.
    /// - Parameters:
    ///   - changeVersion: The version of the writing that is read; `documentDidChange(to:)` with another closes the replay.
    ///   - read: Reads the writing away from the main actor, and what the display shows of it. Throws only when cancelled.
    func open<Ink: Sendable>(_ chosenRecording: InkRecording, changeVersion: Int, read: @escaping @Sendable () throws -> (reading: InkReplayReading, ink: Ink),
                             makeDisplay: @escaping @MainActor (Ink, InkReplayDisplayActions) -> any InkReplayDisplay) {
        beginOpening(chosenRecording) { [weak self] in await self?.show(atVersion: changeVersion, read: read, makeDisplay: makeDisplay) }
    }

    private func beginOpening(_ chosenRecording: InkRecording, prepare: @escaping @MainActor () async -> Void) {
        close()
        recording = chosenRecording
        phase = .preparing("Preparing…")
        opening = Task { await prepare() }
    }

    private func prepare(_ chosenRecording: InkRecording, in session: PDFSession, view: PDFView, vaultRoot: URL?) async {
        do { try await session.save() } catch {
            guard !Task.isCancelled else { return }
            phase = .failed("The PDF has changes that could not be saved, so its recording cannot be replayed.")
            return
        }
        guard !Task.isCancelled else { return }
        let snapshot = session.currentBaseline
        let pdfLocation = session.location
        await show(atVersion: session.changeVersion) {
            let reading = try InkReplayReading(of: chosenRecording, in: snapshot, vaultRoot: vaultRoot, pdfLocation: pdfLocation)
            return (reading, reading.recording)
        } makeDisplay: { [makeDisplay] recording, actions in makeDisplay(view, snapshot, recording, actions) }
    }

    /// Reads the writing, then makes the player and the display of it.
    private func show<Ink: Sendable>(atVersion changeVersion: Int, read: @escaping @Sendable () throws -> (reading: InkReplayReading, ink: Ink),
                                     makeDisplay: @MainActor (Ink, InkReplayDisplayActions) -> any InkReplayDisplay) async {
        shownChangeVersion = changeVersion
        let task = Task.detached(priority: .userInitiated, operation: read)
        let result = await withTaskCancellationHandler { try? await task.value } onCancel: { task.cancel() } // Only cancelling throws.
        guard !Task.isCancelled, let (read, ink) = result else { return }
        recordings = read.recordings
        recording = read.recording
        guard let file = read.file else {
            phase = .failed("“\(read.recording.name)” was not found.")
            return
        }
        await start(read, file: file) { actions in makeDisplay(ink, actions) }
    }

    /// Makes the recording's player and the display, once its file is on this device.
    private func start(_ read: InkReplayReading, file: URL, makeDisplay: @MainActor (InkReplayDisplayActions) -> any InkReplayDisplay) async {
        if await Task.detached(operation: { EmbeddedMediaDownload.isNotDownloaded(file) }).value {
            phase = .preparing("Downloading from iCloud…")
            await EmbeddedMediaDownload.makeLocal(file)
            guard !Task.isCancelled else { return }
        }
        let openedAudio = makeAudio(file)
        let length = await openedAudio.loadLength()
        guard !Task.isCancelled else { return }
        guard let length else {
            phase = .failed("“\(read.recording.name)” can't be played.")
            return
        }
        audio = openedAudio
        timeline = InkReplayTimeline(strokeDatesByPage: read.strokeDates, recording: read.recording)
        // The file can be a little shorter or longer than the notebook said; the player goes to the end of both.
        lengthSeconds = length > 0 ? length : read.recording.lengthSeconds
        display = makeDisplay(InkReplayDisplayActions(
            strokeWasChosen: { [weak self] seconds in self?.seek(to: seconds) },
            personScrolled: { [weak self] in self?.personScrolled() }))
        display?.show(seconds: 0)
        phase = .ready
    }

    /// Stops the recording, gives the pages their ink back and lets go of everything the replay held.
    func close() {
        opening?.cancel()
        opening = nil
        playing?.cancel()
        playing = nil
        audio?.pause()
        audio = nil
        display?.stop()
        display = nil
        timeline = nil
        shownChangeVersion = nil
        lastFollowedPageIndex = nil
        isScrubbing = false
        followsWriting = true
        isPlaying = false
        elapsedSeconds = 0
        lengthSeconds = 0
        if phase != .closed { phase = .closed }
    }

    /// The PDF or the drawing changed while it was replayed (a file changed elsewhere, a moved recording, Undo): the replay would show ink that is
    /// no longer there, so it closes. The save it asked for itself is no such change.
    func documentDidChange(to changeVersion: Int) {
        guard let shownChangeVersion, shownChangeVersion != changeVersion else { return }
        close()
    }

    // MARK: Playing

    func togglePlayback() { isPlaying ? pause() : play() }

    func play() {
        guard phase == .ready, let audio, !isPlaying else { return }
        if elapsedSeconds >= lengthSeconds - Self.endToleranceSeconds { move(to: 0) }
        audio.play(atSpeed: speed)
        isPlaying = true
        followTheWriting()
        playing = Task { [weak self, clock] in
            while !Task.isCancelled {
                do { try await clock.sleep(for: Self.updateInterval) } catch { return }
                guard let self, self.readTime() else { return }
            }
        }
    }

    func pause() {
        playing?.cancel()
        playing = nil
        audio?.pause()
        if isPlaying { isPlaying = false }
    }

    func choose(speed newSpeed: Double) {
        speed = newSpeed
        if isPlaying { audio?.play(atSpeed: newSpeed) }
    }

    /// Reads the recording's time and shows the writing made by then; false once the recording has stopped.
    private func readTime() -> Bool {
        guard let audio, isPlaying else { return false }
        if !isScrubbing {
            elapsedSeconds = min(max(audio.currentSeconds, 0), lengthSeconds)
            display?.show(seconds: elapsedSeconds)
            followTheWriting()
        }
        guard audio.isPlaying else {
            // At its end, or stopped by a call or another player.
            playing = nil
            isPlaying = false
            return false
        }
        return true
    }

    // MARK: Moving in time

    /// Goes to a time of the recording, as a stroke tapped or a step of the slider asks. The pages follow again.
    func seek(to seconds: Double) {
        guard phase == .ready else { return }
        followsWriting = true
        move(to: seconds)
        followTheWriting()
    }

    /// The slider is dragged: the pages show each time it passes, and the recording goes there once it is let go.
    func scrub(to seconds: Double) {
        guard phase == .ready else { return }
        guard isScrubbing else {
            seek(to: seconds)
            return
        }
        elapsedSeconds = min(max(seconds, 0), lengthSeconds)
        display?.show(seconds: elapsedSeconds)
        followsWriting = true
        followTheWriting()
    }

    func scrubbingDidChange(isScrubbing isNowScrubbing: Bool) {
        guard isScrubbing != isNowScrubbing else { return }
        isScrubbing = isNowScrubbing
        if !isNowScrubbing { seek(to: elapsedSeconds) }
    }

    private func move(to seconds: Double) {
        elapsedSeconds = min(max(seconds, 0), lengthSeconds)
        audio?.seek(to: elapsedSeconds)
        display?.show(seconds: elapsedSeconds)
    }

    // MARK: Following the writing

    private func personScrolled() {
        if phase == .ready, followsWriting { followsWriting = false }
    }

    /// Goes back to where the writing is, and stays with it.
    func followWritingAgain() {
        guard phase == .ready else { return }
        followsWriting = true
        lastFollowedPageIndex = nil
        followTheWriting()
    }

    /// Brings the page being written into view when it is another than before.
    private func followTheWriting() {
        guard followsWriting, let pageIndex = timeline?.pageIndex(at: elapsedSeconds), pageIndex != lastFollowedPageIndex else { return }
        lastFollowedPageIndex = pageIndex
        display?.bringIntoView(pageAt: pageIndex)
    }
}
