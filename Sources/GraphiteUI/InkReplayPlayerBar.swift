/**
 * File: InkReplayPlayerBar.swift
 * ------------------------------
 * Layer: UI
 * Description: The floating bar of a replayed recording: play, the place in it, speed, the choice of recording, following and closing.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// The replay's player, floating over the bottom of the pages while a replay is open; it takes no row of its own.
struct InkReplayPlayerBar: View {
    let replay: InkReplayModel
    /// Opens another recording the PDF or the drawing was written during.
    let choose: (InkRecording) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The smallest width and height of a control to touch.
    static let touchSide: CGFloat = 44
    static let maximumWidth: CGFloat = 520
    /// Room between the bar and the window's edges.
    static let margin: CGFloat = 12
    /// What an increment of VoiceOver's or the keyboard's moves the recording by.
    static let accessibilityStepSeconds = 10.0

    var body: some View {
        VStack(spacing: 8) {
            if replay.phase == .ready, !replay.followsWriting { followButton }
            bar
        }
        .padding(Self.margin)
        .animation(GraphiteMotion.animation(for: .control), value: replay.followsWriting)
    }

    private var bar: some View {
        Group {
            switch replay.phase {
            case .closed: EmptyView()
            case .preparing(let message): statusRow { ProgressView().controlSize(.small); Text(message) }
            case .failed(let message): statusRow { Image(systemName: "exclamationmark.triangle").accessibilityHidden(true); Text(message) }
            // Large text takes a row of its own for the slider: beside the times and the speed it had no width left.
            case .ready where dynamicTypeSize.isAccessibilitySize:
                VStack(spacing: 0) {
                    slider.padding(.horizontal, 10)
                    HStack(spacing: 8) { playButton; elapsedText; Spacer(minLength: 0); optionsMenu; closeButton }
                }
            case .ready: HStack(spacing: 4) { playButton; elapsedText; slider; lengthText; optionsMenu; closeButton }
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .frame(maxWidth: Self.maximumWidth)
        .background { FloatingPlayerBackground() }
        // Dark in both appearances, so its labels read the same over any page.
        .tint(.white)
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Recording")
    }

    private func statusRow<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 8, content: content)
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            closeButton
        }
        .padding(.leading, 10)
    }

    // MARK: Controls

    private var playButton: some View {
        barButton(replay.isPlaying ? "Pause" : "Play", systemImage: replay.isPlaying ? "pause.fill" : "play.fill") { replay.togglePlayback() }
            .animation(GraphiteMotion.animation(for: .control), value: replay.isPlaying)
            .accessibilityIdentifier("inkReplayPlayPause")
    }

    private var closeButton: some View {
        barButton("Close Recording", systemImage: "xmark") { replay.close() }
            .accessibilityIdentifier("inkReplayClose")
    }

    private var followButton: some View {
        Button("Follow Writing", systemImage: "arrow.uturn.backward") { replay.followWritingAgain() }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .frame(minHeight: Self.touchSide)
            .background { FloatingPlayerBackground() }
            .contentShape(Rectangle())
            .environment(\.colorScheme, .dark)
            .transition(.opacity)
    }

    private func barButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: Self.touchSide, height: Self.touchSide)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: systemImage) }
    }

    private var slider: some View {
        Slider(value: Binding(get: { replay.elapsedSeconds }, set: { seconds in replay.scrub(to: seconds) }), in: 0...max(replay.lengthSeconds, 1)) {
            Text("Position")
        } onEditingChanged: { isEditing in
            replay.scrubbingDidChange(isScrubbing: isEditing)
        }
        .labelsHidden()
        .frame(minWidth: 80, minHeight: Self.touchSide)
        .accessibilityLabel("Position")
        .accessibilityValue("\(Self.formatted(replay.elapsedSeconds)) of \(Self.formatted(replay.lengthSeconds))")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: replay.seek(to: replay.elapsedSeconds + Self.accessibilityStepSeconds)
            case .decrement: replay.seek(to: replay.elapsedSeconds - Self.accessibilityStepSeconds)
            @unknown default: break
            }
        }
    }

    private var elapsedText: some View { timeText(replay.elapsedSeconds) }
    private var lengthText: some View { timeText(replay.lengthSeconds).foregroundStyle(.secondary) }

    /// The slider says both times to VoiceOver.
    private func timeText(_ seconds: Double) -> some View {
        Text(Self.formatted(seconds)).font(.footnote.monospacedDigit()).lineLimit(1).fixedSize().accessibilityHidden(true)
    }

    /// Minutes and seconds, with hours from an hour on.
    static func formatted(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: seconds < 3600 ? .minuteSecond : .hourMinuteSecond))
    }

    /// The speed, and the recording when the PDF was written during several.
    private var optionsMenu: some View {
        Menu {
            Picker("Speed", selection: Binding(get: { replay.speed }, set: { speed in replay.choose(speed: speed) })) {
                ForEach(InkReplayModel.speeds, id: \.self) { speed in Text(speed.formatted() + "×").tag(speed) }
            }
            .pickerStyle(.inline)
            if replay.recordings.count > 1 {
                Picker("Recording", selection: Binding(get: { replay.recording }, set: { recording in if let recording { choose(recording) } })) {
                    ForEach(replay.recordings, id: \.self) { recording in Text(recording.name).tag(Optional(recording)) }
                }
                .pickerStyle(.inline)
            }
        } label: {
            Text(replay.speed.formatted() + "×")
                .font(.footnote.monospacedDigit().weight(.semibold))
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: Self.touchSide, minHeight: Self.touchSide)
                .contentShape(Rectangle())
        }
        .menuOrder(.fixed)
        .floatingPlayerMenuStyle()
        .help("Speed")
        .accessibilityLabel(replay.recordings.count > 1 ? "Speed and Recording" : "Speed")
        .accessibilityValue("\(replay.speed.formatted()) times")
    }
}

/// The commands that open a replay, in the More menu of a PDF and the options of a drawing: nothing for one without writing
/// timed by a recording.
struct InkReplayMenuItems: View {
    let replay: InkReplayModel
    let open: (InkRecording) -> Void

    var body: some View {
        if let onlyRecording = replay.recordings.first, replay.recordings.count == 1 {
            Button("Replay Recording", systemImage: "waveform") { open(onlyRecording) }
        } else if !replay.recordings.isEmpty {
            Menu("Replay Recording", systemImage: "waveform") {
                ForEach(replay.recordings, id: \.self) { recording in Button(recording.name) { open(recording) } }
            }
        }
    }
}

/// Puts a replay's player over a PDF pane's pages and closes it as the pane goes, the PDF changes, or writing starts.
struct InkReplayPresentation: ViewModifier {
    let replay: InkReplayModel
    let session: PDFSession
    /// The pages are written on, or a markup tool is in hand (`PDFAnnotationInput.isMarkingUp`).
    let isMarkingUp: Bool
    let isRecording: Bool
    let choose: (InkRecording) -> Void

    /// Which reading of the file the recordings offered are from: pages written on while Graphite records name one later.
    private struct RecordingsRead: Equatable {
        let session: ObjectIdentifier
        let version: Int
    }

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if replay.isOpen { InkReplayPlayerBar(replay: replay, choose: choose).transition(.opacity) }
            }
            .animation(GraphiteMotion.animation(for: .control), value: replay.isOpen)
            .task(id: RecordingsRead(session: ObjectIdentifier(session), version: session.recordedWriting.version)) {
                await replay.findRecordings(in: session)
            }
            .onChange(of: session.changeVersion) { _, changeVersion in replay.documentDidChange(to: changeVersion) }
            // The pages are rebuilt, or written on: the ink is theirs again.
            .onChange(of: session.viewGeneration) { _, _ in replay.close() }
            .onChange(of: isMarkingUp) { _, isMarkingUp in if isMarkingUp { replay.close() } }
            // The microphone would hear it.
            .onChange(of: isRecording) { _, isRecording in if isRecording { replay.pause() } }
            .onDisappear { replay.close() }
    }
}
