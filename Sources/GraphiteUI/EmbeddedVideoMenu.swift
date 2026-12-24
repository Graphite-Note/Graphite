/**
 * File: EmbeddedVideoMenu.swift
 * -----------------------------
 * Layer: UI
 * Description: The commands of a video embed (Play, Open in Full Screen, Download or Offload, Keep Downloaded), and
 *              where its menu opens: its own long-press and right-click menu, or inside a Live Preview block, the
 *              block's menu, which took the long press and the secondary click from the video's own. Play on a video
 *              played to its end starts it again.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import AVFoundation
import SwiftUI

/// A command of a video embed's menu, in its bar's "•••" menu and its long-press and right-click menu.
enum EmbeddedVideoCommand: Hashable {
    case play
    case openInFullScreen
    /// Brings a video only the cloud has down to this device, without playing it.
    case download
    /// Leaves the video's contents to the cloud; the file stays in the vault.
    case offload
    /// A switch: the video stays downloaded until offloaded by hand.
    case keepDownloaded

    var title: String {
        switch self {
        case .play: "Play"
        case .openInFullScreen: "Open in Full Screen"
        case .download: "Download"
        case .offload: "Offload"
        case .keepDownloaded: "Keep Downloaded"
        }
    }

    var systemImage: String {
        switch self {
        case .play: "play"
        case .openInFullScreen: "arrow.up.left.and.arrow.down.right"
        case .download: "icloud.and.arrow.down"
        case .offload: "icloud.and.arrow.up"
        case .keepDownloaded: "pin"
        }
    }

    /// Acts on the file through its cloud, listed after a divider.
    var actsThroughTheCloud: Bool {
        self == .download || self == .offload || self == .keepDownloaded
    }

    /// The commands a video offers: Play and Open in Full Screen always; for a file a cloud keeps, Download while only
    /// the cloud has it or Offload once it is here, and Keep Downloaded where the vault's downloads are kept.
    static func offered(isInCloud: Bool, needsDownload: Bool, keepsDownloads: Bool) -> [EmbeddedVideoCommand] {
        var commands: [EmbeddedVideoCommand] = [.play, .openInFullScreen]
        guard isInCloud else { return commands }
        commands.append(needsDownload ? .download : .offload)
        if keepsDownloads { commands.append(.keepDownloaded) }
        return commands
    }
}

/// The videos drawn in one Live Preview block, where its menu finds the one pressed: a block's view carries its own
/// menu (`RenderedBlockEditSourceMenu`), which took the long press on the iPhone and the iPad and the secondary click
/// on the Mac from the video's, so a video there offered only "Edit Source".
@MainActor
final class RenderedBlockVideoMenus {
    private struct DrawnVideo {
        var frame: CGRect = .null
        var items: () -> [RenderedBlockMenuItem] = { [] }
    }

    private var videos: [UUID: DrawnVideo] = [:]

    /// Where the video is drawn, in the block's coordinates (`LivePreviewTableEditor.blockCoordinateSpaceName`).
    func setFrame(_ frame: CGRect, of video: UUID) {
        videos[video, default: DrawnVideo()].frame = frame
    }

    /// The video's commands, made when the menu opens, so they say what the video is doing then.
    func setItems(_ items: @escaping () -> [RenderedBlockMenuItem], of video: UUID) {
        videos[video, default: DrawnVideo()].items = items
    }

    func remove(_ video: UUID) {
        videos[video] = nil
    }

    /// The commands of the video drawn at `point`, in the block's coordinates; none elsewhere.
    func items(at point: CGPoint) -> [RenderedBlockMenuItem] {
        videos.values.first { video in video.frame.contains(point) }?.items() ?? []
    }
}

/// What a video's menus offer at a moment: which commands, and which of them can be chosen.
struct EmbeddedVideoMenuState {
    var isInCloud: Bool
    var needsDownload: Bool
    /// The vault's downloads are kept on this device (`VideoDownloads`), so Keep Downloaded is offered.
    var keepsDownloads: Bool
    var isKeptDownloaded: Bool
    var transfer: EmbeddedMediaPlayer.Transfer?
    /// The video's player is shown and runs now; a paused or finished one offers Play.
    var isPlaying: Bool

    var commands: [EmbeddedVideoCommand] {
        EmbeddedVideoCommand.offered(isInCloud: isInCloud, needsDownload: needsDownload, keepsDownloads: keepsDownloads)
    }

    func isEnabled(_ command: EmbeddedVideoCommand) -> Bool {
        switch command {
        case .play: transfer == nil && !isPlaying
        case .openInFullScreen, .download: transfer == nil
        case .offload: transfer != .offloading
        case .keepDownloaded: true
        }
    }

    /// The commands as a Live Preview block's menu lists them.
    func blockMenuItems(perform: @escaping (EmbeddedVideoCommand) -> Void) -> [RenderedBlockMenuItem] {
        commands.map { command in
            RenderedBlockMenuItem(title: command.title, symbolName: command.systemImage, isEnabled: isEnabled(command),
                                  isChosen: command == .keepDownloaded && isKeptDownloaded, action: { perform(command) })
        }
    }
}

/// The video's commands as SwiftUI menu items: those that act through the cloud after a divider, Keep Downloaded as
/// a switch.
struct EmbeddedVideoMenuItems: View {
    let state: EmbeddedVideoMenuState
    let perform: (EmbeddedVideoCommand) -> Void

    var body: some View {
        let commands = state.commands
        ForEach(commands.filter { command in !command.actsThroughTheCloud }, id: \.self, content: item)
        if commands.contains(where: \.actsThroughTheCloud) {
            Divider()
            ForEach(commands.filter(\.actsThroughTheCloud), id: \.self, content: item)
        }
    }

    @ViewBuilder private func item(_ command: EmbeddedVideoCommand) -> some View {
        if command == .keepDownloaded {
            Toggle(isOn: Binding(get: { state.isKeptDownloaded }, set: { _ in perform(command) })) {
                Label(command.title, systemImage: command.systemImage)
            }
        } else {
            Button(command.title, systemImage: command.systemImage) { perform(command) }.disabled(!state.isEnabled(command))
        }
    }
}

/// A video's menu: its own context menu, or inside a Live Preview block, its place in the block's menu, where its
/// commands come first, above Edit Source.
struct EmbeddedVideoMenuPlacement: ViewModifier {
    /// Changes when the view shows another video, so the block's menu is given that video's commands.
    let video: URL
    /// The system player shown in place of the poster, nil while the poster shows: Play is offered once it pauses or ends.
    let player: AVPlayer?
    /// Read when the menu opens, so it says what the video is doing then.
    let state: () -> EmbeddedVideoMenuState
    let perform: (EmbeddedVideoCommand) -> Void
    @Environment(\.renderedBlockMenuContext) private var blockMenuContext
    @Environment(\.transcribeRecording) private var transcribeRecording
    @State private var identifier = UUID()
    /// The shown player's rate, followed so the context menu, which SwiftUI makes with the view, is made again and
    /// offers Play once the video pauses or ends.
    @State private var playerRate: Float = 0
    /// Where the video is drawn in its block, kept to register it again when it is shown again.
    @State private var frameInBlock = CGRect.null

    func body(content: Content) -> some View {
        if let blockMenuContext {
            let videoMenus = blockMenuContext.videoMenus
            content
                .onGeometryChange(for: CGRect.self) { geometry in
                    geometry.frame(in: .named(LivePreviewTableEditor.blockCoordinateSpaceName))
                } action: { frame in
                    frameInBlock = frame
                    videoMenus.setFrame(frame, of: identifier)
                }
                .onAppear {
                    videoMenus.setFrame(frameInBlock, of: identifier)
                    videoMenus.setItems(blockMenuItems, of: identifier)
                }
                .onChange(of: video) { videoMenus.setItems(blockMenuItems, of: identifier) }
                .onDisappear { videoMenus.remove(identifier) }
        } else {
            content
                // Made again as the player runs, pauses or ends.
                .contextMenu {
                    let _ = playerRate
                    EmbeddedVideoMenuItems(state: state(), perform: perform)
                    if let transcribeRecording {
                        Divider()
                        Button(TranscribeRecordingAction.title, systemImage: TranscribeRecordingAction.systemImage) { transcribeRecording.choose(video) }
                    }
                }
                .task(id: player.map(ObjectIdentifier.init)) { await followRate(of: player) }
        }
    }

    private func followRate(of player: AVPlayer?) async {
        guard let player else { playerRate = 0; return }
        playerRate = player.rate
        for await _ in NotificationCenter.default.notifications(named: AVPlayer.rateDidChangeNotification, object: player) {
            playerRate = player.rate
        }
    }

    private var blockMenuItems: () -> [RenderedBlockMenuItem] {
        let state = state
        let perform = perform
        let transcription = transcribeRecording?.blockMenuItem(for: video)
        return { state().blockMenuItems(perform: perform) + [transcription].compactMap(\.self) }
    }
}

extension EmbeddedMediaPlayback {
    /// A video played to its end starts again from the beginning, as the system player's own Play does: the menu offers
    /// Play on a paused or finished video, and on a finished one it did nothing.
    func startOverIfFinished() {
        guard let item = player.currentItem, item.duration.isNumeric, player.currentTime() >= item.duration else { return }
        player.seek(to: .zero)
    }
}
