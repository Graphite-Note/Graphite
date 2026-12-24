/**
 * File: DrawingReplay.swift
 * -------------------------
 * Layer: UI
 * Description: The replay of a recording in the drawing editor: what the editor needs of the window, the player over the canvas, and
 *              when it closes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */
#if canImport(UIKit)
import SwiftUI
import GraphiteApple
import GraphiteCore

/// What a drawing's editor needs of its window to replay a recording.
struct DrawingReplaySurroundings {
    /// The open vault's folder, where the recordings are.
    var vaultRoot: URL?
    /// Whether a window records: the microphone would hear the replay.
    var isRecording: @MainActor () -> Bool = { false }
}

/// The commands that open a replay, among the drawing's options.
struct DrawingReplayMenuItems: View {
    let replay: InkReplayModel
    let surroundings: DrawingReplaySurroundings
    let open: (InkRecording) -> Void

    var body: some View {
        InkReplayMenuItems(replay: replay, open: open).disabled(surroundings.isRecording())
    }
}

/// Puts a replay's player over the canvas of the drawing editor, and closes it as the drawing changes, a tool is taken up or
/// pictures are arranged.
struct DrawingReplayPresentation: ViewModifier {
    let replay: InkReplayModel
    let controller: DrawingCanvasController
    let recordedWriting: DrawingRecordedWriting
    let surroundings: DrawingReplaySurroundings
    let choose: (InkRecording) -> Void

    /// Which writing and recordings those offered are from. Undo can take back all that was written during one.
    private struct WritingRead: Equatable {
        let recordings: [InkRecording]
        let changeCount: Int
        let isReady: Bool
    }

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if replay.isOpen { InkReplayPlayerBar(replay: replay, choose: choose).transition(.opacity) }
            }
            .animation(GraphiteMotion.animation(for: .control), value: replay.isOpen)
            .task(id: WritingRead(recordings: recordedWriting.recordings, changeCount: controller.changeCount, isReady: controller.isReady)) {
                guard let canvas = controller.canvasView else { return }
                await replay.findRecordings(among: recordedWriting.recordings, in: canvas.drawingWithDraggedInk)
            }
            .onChange(of: controller.changeCount) { _, changeCount in replay.documentDidChange(to: changeCount) }
            // The strips show the paper and the pictures as they were.
            .onChange(of: controller.showsSavedAppearance) { _, _ in replay.close() }
            .onChange(of: controller.isArrangingPictures) { _, isArranging in if isArranging { replay.close() } }
            // The recording has another address or stretches: the replay shows what it was.
            .onChange(of: recordedWriting.recordings) { _, recordings in
                if let recording = replay.recording, !recordings.contains(recording) { replay.close() }
            }
            // The microphone would hear it.
            .onChange(of: surroundings.isRecording()) { _, isRecording in if isRecording { replay.pause() } }
            .onDisappear { replay.close() }
    }
}

extension InkReplayModel {
    /// Opens the player over the editor's canvas, on the ink it has now.
    func open(_ recording: InkRecording, of recordedWriting: DrawingRecordedWriting, in controller: DrawingCanvasController,
              fileLocation: URL?, vaultRoot: URL?) {
        guard let canvas = controller.canvasView, controller.isReady else { return }
        // Pictures are arranged with frames over the canvas, and a selection holds strokes over it.
        controller.finishArrangingPictures()
        canvas.endInteractionsBeforeHistory()
        canvas.endLassoSelection()
        open(recording, among: recordedWriting.recordings, in: (canvas.drawing, controller.canvasWidth, controller.changeCount),
             fileLocation: fileLocation, vaultRoot: vaultRoot) { [weak canvas] ink, actions in
            guard let canvas else { return DrawingReplayWithoutCanvas() }
            return DrawingReplayStrips(canvas: canvas, ink: ink, actions: actions)
        }
    }
}

/// The editor closed while its replay was read.
private final class DrawingReplayWithoutCanvas: InkReplayDisplay {
    func show(seconds: Double) {}
    func bringIntoView(pageAt pageIndex: Int) {}
    func stop() {}
}
#endif
