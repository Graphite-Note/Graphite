/**
 * File: RecordingControls.swift
 * -----------------------------
 * Layer: UI
 * Description: The recording control in the window's toolbar: starts an audio or a video recording, then shows its
 *              time with every action in one menu.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 30/12/2026
 */

import SwiftUI
import AVFoundation
import GraphiteCore
import GraphiteApple

// MARK: Menu bar items

#if os(macOS)
/// Tools › Record Audio and Record Video on the Mac. The toolbar shows the recording control only while a recording runs
/// (`GraphiteRootView.showsRecordingControl`), so a recording starts here, as QuickTime Player's does from its menu.
struct RecordingMenuItems: View {
    /// False while the Audio Recorder core plugin is off, which leaves the items out.
    let isOffered: Bool
    /// Nil, which dims the items, while no window with a vault is in front.
    let actions: RecordingMenuActions?

    var body: some View {
        if isOffered {
            Divider()
            Button("Record Audio") { actions?.start(.audio) }
                .disabled(actions?.canStart != true)
            Button("Record Video") { actions?.start(.video) }
                .disabled(actions?.canStart != true)
            if let actions, actions.canStop { Button("Stop and Save Recording", action: actions.stop) }
        }
    }
}

/// What Tools' recording items do, read from the workspace when the menu is drawn.
struct RecordingMenuActions {
    let canStart: Bool
    let canStop: Bool
    let start: @MainActor (RecordingKind) -> Void
    let stop: @MainActor () -> Void
}

extension WorkspaceModel {
    var recordingMenuActions: RecordingMenuActions? {
        guard preferences.isEnabled(.audioRecorder) else { return nil }
        return RecordingMenuActions(canStart: recording.canStartRecording, canStop: recording.state.canStop,
                                    start: { [self] kind in Task { await startRecording(kind) } }, stop: { [self] in recording.stop() })
    }
}
#endif

// MARK: Toolbar control

/// The recording control in the window's toolbar: starts an audio or a video recording,
/// then shows its time with every action in one menu.
struct RecordingControl: View {
    @Bindable var workspace: WorkspaceModel
    @State private var showsDiscardConfirmation = false
    @Environment(\.openURL) private var openURL

    /// Whether the control goes into the bar before More, which ends an iPhone's or iPad's bar: the system puts More last by
    /// itself only since iOS 27 (`MoreToolbarMenu`). The Mac's bar ends with the control.
    static var standsBeforeMore: Bool {
        #if os(iOS)
        true
        #else
        false
        #endif
    }

    /// The control as an item of the window's toolbar.
    var toolbarItem: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) { tint(.primary) }
    }

    private var controller: RecordingController { workspace.recording }

    var body: some View {
        control
            .confirmationDialog("Delete this recording?", isPresented: $showsDiscardConfirmation, titleVisibility: .visible) {
                Button("Delete Recording", role: .destructive) { controller.discardRecoveredRecording() }
            } message: {
                Text("It could not be saved into the vault, and this is its only copy.")
            }
    }

    @ViewBuilder private var control: some View {
        if controller.canStartRecording && controller.message == nil {
            Menu("Record Lecture", systemImage: "mic") { startItems }
                .help("Record Lecture", command: .startRecording)
                // No ▾ beside the symbol: a menu in the Mac toolbar drew one, five arrows in one bar (2026-12-12).
                .menuIndicator(.hidden)
                .accessibilityIdentifier("recordLecture")
        } else {
            // One menu, not a row of buttons: a toolbar gives a custom view one narrow slot,
            // which cut the row's Pause and Stop buttons off.
            Menu {
                if let message = controller.message { Text(message) }
                if let accessProblem = controller.accessProblem, accessProblem.canBeChangedInSettings {
                    Button("Open Settings", systemImage: "gear") { openURL(RecordingControlModel.settingsLocation(for: accessProblem)) }
                }
                if controller.state == .recording { Button("Pause", systemImage: "pause.fill") { controller.pause() } }
                if controller.state.canResume { Button("Resume", systemImage: "record.circle") { controller.resume() } }
                if controller.state.canStop { Button("Stop and Save", systemImage: "stop.fill") { controller.stop() } }
                if controller.state == .requestingPermission { Button("Cancel", systemImage: "xmark") { controller.cancelStart() } }
                if controller.kind == .video && controller.state.canStop { videoItems }
                if controller.state == .failed && controller.recoveryURL != nil {
                    Button("Try Saving Again") { Task { await workspace.retryRecordingPublication() } }
                    Button("Discard Recording…", systemImage: "trash", role: .destructive) { showsDiscardConfirmation = true }
                }
                if RecordingControlModel.canDismissMessage(state: controller.state, message: controller.message, hasRecordingToSave: controller.recoveryURL != nil) {
                    Button("Dismiss Message", systemImage: "xmark.circle") { controller.dismissMessage() }
                }
                // A recording waiting to be saved or discarded is the only copy of its lecture.
                if controller.canStartRecording {
                    Divider()
                    startItems
                }
            } label: {
                HStack(spacing: 6) {
                    if controller.state.canStart {
                        Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                    } else {
                        Circle().fill(controller.state == .recording ? Color.red : Color.orange).frame(width: 8, height: 8)
                        switch controller.state {
                        case .requestingPermission: Text("Starting…")
                        case .finalizing: Text("Saving…")
                        default:
                            RecordingElapsedTime(controller: controller)
                        }
                        // Something happened that the menu explains, such as a video
                        // that paused while Graphite was off screen.
                        if controller.message != nil { Image(systemName: "exclamationmark.circle").foregroundStyle(.orange) }
                    }
                }
                .font(.callout)
            }
            .accessibilityLabel(RecordingControlModel.accessibilityDescription(state: controller.state, kind: controller.kind, hasMessage: controller.message != nil))
            .accessibilityIdentifier("recordingControl")
        }
    }

    @ViewBuilder private var startItems: some View {
        Button("Record Audio", systemImage: "mic") { Task { await workspace.startRecording(.audio) } }
        Button("Record Video", systemImage: "video") { Task { await workspace.startRecording(.video) } }
        Picker("Camera", systemImage: "arrow.triangle.2.circlepath.camera", selection: Binding(get: { workspace.preferences.recordingCamera },
                                                                                                set: { camera in workspace.preferences.recordingCamera = camera })) {
            ForEach(CameraPosition.allCases, id: \.self) { camera in Text(RecordingControlModel.title(of: camera)).tag(camera) }
        }
        .pickerStyle(.menu)
    }

    @ViewBuilder private var videoItems: some View {
        if let otherCamera = RecordingControlModel.cameraToSwitchTo(from: controller.camera, available: controller.availableCameras), controller.state != .interrupted {
            Button("Use \(RecordingControlModel.title(of: otherCamera))", systemImage: "arrow.triangle.2.circlepath.camera") {
                controller.switchCamera(to: otherCamera)
                workspace.preferences.recordingCamera = otherCamera
            }
        }
        Button(workspace.showsRecordingPreview ? "Hide Camera Preview" : "Show Camera Preview", systemImage: workspace.showsRecordingPreview ? "eye.slash" : "eye") {
            workspace.showsRecordingPreview.toggle()
        }
    }
}

/// What the recording control shows, apart from its views.
enum RecordingControlModel {
    /// Where the person changes the access a problem names. iOS and iPadOS open Graphite's
    /// own settings page, which has both switches; macOS opens the refused device's privacy pane.
    static func settingsLocation(for accessProblem: CaptureAccessProblem) -> URL {
        #if canImport(UIKit)
        URL(string: UIApplication.openSettingsURLString) ?? URL(fileURLWithPath: "/")
        #else
        macPrivacyPaneLocation(for: accessProblem)
        #endif
    }

    /// The System Settings privacy pane of the camera or the microphone on macOS. Missing
    /// hardware is never offered Settings; its device's pane is named only to keep the switch whole.
    static func macPrivacyPaneLocation(for accessProblem: CaptureAccessProblem) -> URL {
        let paneAnchor = switch accessProblem {
        case .microphoneDenied, .microphoneRestricted, .noMicrophone: "Privacy_Microphone"
        case .cameraDenied, .cameraRestricted, .noCamera: "Privacy_Camera"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(paneAnchor)") ?? URL(fileURLWithPath: "/")
    }

    static func title(of camera: CameraPosition) -> String {
        switch camera {
        case .back: "Back Camera"
        case .front: "Front Camera"
        }
    }

    /// The camera a recording can change to; nil when the device has only the one in use.
    static func cameraToSwitchTo(from camera: CameraPosition, available: [CameraPosition]) -> CameraPosition? {
        available.first { availableCamera in availableCamera != camera }
    }

    /// A message can be dismissed when it only reports what happened: while recording goes
    /// on, after a recording was saved, or when one could not start. One about a recording
    /// that waits for a decision stays.
    static func canDismissMessage(state: RecordingState, message: String?, hasRecordingToSave: Bool) -> Bool {
        guard message != nil else { return false }
        switch state {
        case .recording, .idle: return true
        case .failed: return !hasRecordingToSave
        case .requestingPermission, .paused, .interrupted, .finalizing: return false
        }
    }

    static func accessibilityDescription(state: RecordingState, kind: RecordingKind, hasMessage: Bool) -> String {
        let subject = kind == .video ? "Video recording" : "Recording"
        switch state {
        case .requestingPermission: return "\(subject) is starting"
        case .recording: return hasMessage ? "\(subject), with a message" : subject
        case .paused, .interrupted: return "\(subject) paused"
        case .finalizing: return "Saving the recording"
        case .idle, .failed: return hasMessage ? "Recording message" : "Recording problem"
        }
    }
}

/// The recording's time, whose digits roll as each second passes.
struct RecordingElapsedTime: View {
    let controller: RecordingController

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let elapsedSeconds = controller.elapsedSeconds
            Text(Duration.seconds(elapsedSeconds).formatted(.time(pattern: .hourMinuteSecond)))
                .monospacedDigit()
                .contentTransition(.numericText(value: elapsedSeconds))
                .animation(GraphiteMotion.animation(for: .control), value: Int(elapsedSeconds))
        }
    }
}
