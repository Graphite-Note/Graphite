/**
 * File: FileListPullDown.swift
 * ----------------------------
 * Layer: UI
 * Description: Pulling the phone's file list down from its top: far enough searches, further makes a new note. A hint
 *              names what letting go does, and the pull has to begin at the top and still be there at release.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

import SwiftUI
import GraphiteCore

/// Reads a pull on a scroll view from plain numbers: how far the content is pulled below its top and whether a finger
/// is down. Nothing fires by accident: the finger must be down while the list is at its top, the stage is the one the
/// finger holds at the moment it lets go (so a pull given up before release does nothing), and each stage is left only
/// a little below the distance that entered it, so a finger's tremor at a threshold does not flicker the hint.
struct PullDownGesture: Equatable {
    enum Stage: Equatable { case resting, search, newNote }

    /// Points of pull that make Search the choice. The scroll view's rubber band gives about 0.4 point of pull for each point
    /// the finger moves, so Search takes a finger travel of about 190 points and New Note about 330.
    static let searchDistance: CGFloat = 70
    /// Points of pull that make New Note the choice instead.
    static let newNoteDistance: CGFloat = 140
    /// How far below its threshold a stage is kept.
    static let hysteresis: CGFloat = 14
    /// Resting at the top is a pull of at most this much; a finger that lands while the list still bounces is not a pull.
    static let topTolerance: CGFloat = 2
    /// How long New Note has to be the choice before letting go makes one. A quick pull for Search runs past its distance,
    /// and the finger lifts before the changed words are read: that is still a search, and no note is made.
    static let newNoteHold = Duration.milliseconds(250)

    private(set) var stage = Stage.resting {
        didSet { if isHintFollowingTheFinger { hintStage = stage } }
    }
    /// What the hint says: the stage under the finger, and after it let go the one it had then, while the list goes back.
    private(set) var hintStage = Stage.resting
    private var isHintFollowingTheFinger = true
    /// When the pull reached New Note, on the clock the readings carry; nil in any other stage.
    private var newNoteReachedAt: Duration?
    private var beganAtTop = false
    private var isFingerDown = false

    /// Feeds one reading, made at `time`. Returns the stage to act on when the finger has just let go, nil otherwise.
    mutating func update(pull: CGFloat, isFingerDown fingerIsDown: Bool, at time: Duration) -> Stage? {
        if fingerIsDown && !isFingerDown {
            isHintFollowingTheFinger = true
            beganAtTop = pull <= Self.topTolerance
            stage = .resting
        }
        var released: Stage?
        if fingerIsDown {
            if beganAtTop { stage = Self.stage(forPull: pull, keeping: stage) }
            if stage != .newNote { newNoteReachedAt = nil } else if newNoteReachedAt == nil { newNoteReachedAt = time }
        } else if isFingerDown {
            if beganAtTop, stage != .resting { released = releasedStage(at: time) }
            isHintFollowingTheFinger = false
            stage = .resting
            newNoteReachedAt = nil
            beganAtTop = false
        }
        isFingerDown = fingerIsDown
        return released
    }

    /// The stage the finger let go of: New Note only when it had been the choice for a moment, else Search.
    private func releasedStage(at time: Duration) -> Stage {
        guard stage == .newNote, let newNoteReachedAt else { return stage }
        return time - newNoteReachedAt >= Self.newNoteHold ? .newNote : .search
    }

    static func stage(forPull pull: CGFloat, keeping current: Stage) -> Stage {
        let newNoteLimit = current == .newNote ? newNoteDistance - hysteresis : newNoteDistance
        if pull >= newNoteLimit { return .newNote }
        let searchLimit = current == .resting ? searchDistance : searchDistance - hysteresis
        return pull >= searchLimit ? .search : .resting
    }
}

/// What the pulled-down list does.
struct FileListPullDownActions {
    let search: () -> Void
    let newNote: () -> Void
}

/// Adds the pull to a list: tracks the scroll, shows the hint under the bars and runs the action at release.
struct FileListPullDown: ViewModifier {
    /// False where the list is not a phone's file tree (a search, another panel, a wider window): the pull then does nothing.
    let isEnabled: Bool
    let actions: FileListPullDownActions
    @State private var gesture = PullDownGesture()
    @State private var pull: CGFloat = 0
    @State private var isFingerDown = false
    private let clock: any ApplicationClock = LiveApplicationClock()

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                max(0, -(geometry.contentOffset.y + geometry.contentInsets.top))
            } action: { _, newPull in
                pull = newPull
                feed()
            }
            .onScrollPhaseChange { _, phase in
                isFingerDown = phase == .tracking || phase == .interacting
                feed()
            }
            .overlay(alignment: .top) { FileListPullDownHint(stage: gesture.hintStage, pull: pull) }
            .sensoryFeedback(HapticMoment.snap.sensoryFeedback, trigger: gesture.stage) { _, newStage in newStage != .resting }
    }

    private func feed() {
        var updatedGesture = gesture
        let released = updatedGesture.update(pull: pull, isFingerDown: isFingerDown && isEnabled, at: clock.now)
        if updatedGesture != gesture { gesture = updatedGesture }
        switch released {
        case .search: actions.search()
        case .newNote: actions.newNote()
        case .some(.resting), nil: break
        }
    }
}

/// The words under the bars while the list is pulled: what letting go does.
private struct FileListPullDownHint: View {
    let stage: PullDownGesture.Stage
    let pull: CGFloat

    var body: some View {
        if pull > 12 {
            // Every wording is laid out, one over the other, so the capsule keeps the size of the longest and nothing in it
            // moves as the pull passes a stage. One wording takes the other's place at once: a fade showed two wordings
            // through each other, or an empty capsule between them.
            ZStack {
                ForEach(Self.wordings, id: \.stage) { wording in
                    Label(wording.title, systemImage: wording.symbol)
                        .foregroundStyle(wording.stage == .resting ? .secondary : .primary)
                        .opacity(wording.stage == stage ? 1 : 0)
                        .animation(nil, value: stage)
                }
            }
            .font(.footnote.weight(.medium))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.thinMaterial, in: Capsule())
            .padding(.top, 8)
            .opacity(min(1, Double(pull - 12) / 40))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private struct Wording {
        let stage: PullDownGesture.Stage
        let title: String
        let symbol: String
    }

    private static let wordings = [Wording(stage: .resting, title: "Pull to Search", symbol: "magnifyingglass"),
                                   Wording(stage: .search, title: "Release to Search", symbol: "magnifyingglass"),
                                   Wording(stage: .newNote, title: "Release for a New Note", symbol: "square.and.pencil")]
}
