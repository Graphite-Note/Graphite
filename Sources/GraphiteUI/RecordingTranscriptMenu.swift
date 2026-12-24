/**
 * File: RecordingTranscriptMenu.swift
 * -----------------------------------
 * Layer: UI
 * Description: Transcribe Recording in the menu of a recording's player, in a note, a canvas or a tab of its own.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import SwiftUI

/// Opens the Transcribe Recording sheet for the recording at a location.
struct TranscribeRecordingAction: Equatable {
    static let title = "Transcribe Recording…"
    static let systemImage = "text.quote"

    /// The workspace it acts in: the views that read this from the environment are not drawn again while it is the same.
    let providerIdentity: ObjectIdentifier
    let choose: @MainActor (URL) -> Void

    static func == (first: TranscribeRecordingAction, second: TranscribeRecordingAction) -> Bool { first.providerIdentity == second.providerIdentity }

    /// The command as a Live Preview block's menu lists it.
    @MainActor
    func blockMenuItem(for recording: URL) -> RenderedBlockMenuItem {
        RenderedBlockMenuItem(title: Self.title, symbolName: Self.systemImage, action: { choose(recording) })
    }
}

extension EnvironmentValues {
    /// Nil while the Recording Transcripts core plugin is off, and where there is no vault to write a transcript into.
    @Entry var transcribeRecording: TranscribeRecordingAction? = nil
}

/// Transcribe Recording on an audio player: its own context menu, or its place in the menu of the Live Preview block it is
/// drawn in, as a video's commands have (`EmbeddedVideoMenuPlacement`). Without the action the player is left as it is.
struct RecordingTranscriptMenuPlacement: ViewModifier {
    let recording: URL
    @Environment(\.transcribeRecording) private var transcribeRecording
    @Environment(\.renderedBlockMenuContext) private var blockMenuContext
    @State private var identifier = UUID()
    /// Where the player is drawn in its block, kept to register it again when it is shown again.
    @State private var frameInBlock = CGRect.null

    func body(content: Content) -> some View {
        // Where the player is drawn never changes, so neither branch replaces the other while it plays.
        if let blockMenuContext {
            content.overlay {
                // Beside the player in the view tree: turning the plugin on or off never makes the player again.
                if let transcribeRecording { place(transcribeRecording, in: blockMenuContext) }
            }
        } else {
            content.contextMenu {
                if let transcribeRecording {
                    Button(TranscribeRecordingAction.title, systemImage: TranscribeRecordingAction.systemImage) { transcribeRecording.choose(recording) }
                }
            }
        }
    }

    private func place(_ action: TranscribeRecordingAction, in context: RenderedBlockMenuContext) -> some View {
        Color.clear
            .allowsHitTesting(false)
            .onGeometryChange(for: CGRect.self) { geometry in
                geometry.frame(in: .named(LivePreviewTableEditor.blockCoordinateSpaceName))
            } action: { frame in
                frameInBlock = frame
                context.videoMenus.setFrame(frame, of: identifier)
            }
            .onAppear {
                context.videoMenus.setFrame(frameInBlock, of: identifier)
                setItems(action, in: context)
            }
            .onChange(of: recording) { setItems(action, in: context) }
            .onDisappear { context.videoMenus.remove(identifier) }
    }

    private func setItems(_ action: TranscribeRecordingAction, in context: RenderedBlockMenuContext) {
        let recording = recording
        context.videoMenus.setItems({ [action.blockMenuItem(for: recording)] }, of: identifier)
    }
}
