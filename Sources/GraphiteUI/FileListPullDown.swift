/**
 * File: FileListPullDown.swift
 * ----------------------------
 * Layer: UI
 * Description: Pulling the phone's file list down from its top: far enough searches, further makes a new note. A hint
 *              names what letting go does, and the pull has to begin at the top and still be there at release.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import SwiftUI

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

    private(set) var stage = Stage.resting
    private var beganAtTop = false
    private var isFingerDown = false

    /// Feeds one reading. Returns the stage to act on when the finger has just let go, nil otherwise.
    mutating func update(pull: CGFloat, isFingerDown fingerIsDown: Bool) -> Stage? {
        if fingerIsDown && !isFingerDown {
            beganAtTop = pull <= Self.topTolerance
            stage = .resting
        }
        var released: Stage?
        if fingerIsDown {
            if beganAtTop { stage = Self.stage(forPull: pull, keeping: stage) }
        } else if isFingerDown {
            if beganAtTop, stage != .resting { released = stage }
            stage = .resting
            beganAtTop = false
        }
        isFingerDown = fingerIsDown
        return released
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
            .overlay(alignment: .top) { FileListPullDownHint(stage: gesture.stage, pull: pull) }
            .sensoryFeedback(HapticMoment.snap.sensoryFeedback, trigger: gesture.stage) { _, newStage in newStage != .resting }
    }

    private func feed() {
        var updatedGesture = gesture
        let released = updatedGesture.update(pull: pull, isFingerDown: isFingerDown && isEnabled)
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
            Label(title, systemImage: symbol)
                .font(.footnote.weight(.medium))
                .foregroundStyle(stage == .resting ? .secondary : .primary)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(.thinMaterial, in: Capsule())
                .padding(.top, 8)
                .opacity(min(1, Double(pull - 12) / 40))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var title: String {
        switch stage {
        case .resting: "Pull to Search"
        case .search: "Release to Search"
        case .newNote: "Release for a New Note"
        }
    }

    private var symbol: String {
        switch stage {
        case .resting, .search: "magnifyingglass"
        case .newNote: "square.and.pencil"
        }
    }
}
