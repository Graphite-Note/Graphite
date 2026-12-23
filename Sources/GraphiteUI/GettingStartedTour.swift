/**
 * File: GettingStartedTour.swift
 * ------------------------------
 * Layer: UI
 * Description: The getting-started tour: Apple's TipKit popovers, with an arrow at the real controls of the note's
 *              screen, one after another (`GettingStartedStep`), the first time a note shows after the welcome tour.
 *              Next moves on, Skip Tour or the popover's close button ends it, Settings shows it again.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import SwiftUI
import TipKit
import GraphiteCore

/// Starts, moves and ends the tour. The step shown is a TipKit parameter, which TipKit keeps on the device, outside the
/// vault; Settings' Getting Started Tour starts a new round of tips, so the ones closed before can show again.
public enum GettingStartedTour {
    /// The round of tips: each Getting Started Tour from Settings starts a new one.
    static let roundKey = "GraphiteGettingStartedRound"
    /// How long after the welcome tour closes, or a note first shows, the first step waits, so its popover does not
    /// open while the screen is still moving.
    static let startDelay: Duration = .milliseconds(800)

    /// Whether TipKit was set up in this process: never in a launch that hosts tests.
    @MainActor static private(set) var isConfigured = false

    /// Whether the tour shows in this launch, from its start or from the step it was left at: not in the first one after an
    /// update, which belongs to What's New. The page opens over the note a moment later and would have the popover on top of
    /// it (seen on the iPad, 2026-12-21), and on an iPhone an open popover kept the page from showing (2026-12-23). Settings'
    /// Getting Started Tour shows it in any launch.
    @MainActor static private(set) var showsInThisLaunch = true

    /// Sets TipKit up for the tour, at launch. Only for a normal launch: a launch that hosts tests shows no tour.
    @MainActor public static func configure(defaults: UserDefaults = .standard) {
        guard !isConfigured else { return }
        showsInThisLaunch = !leavesThisLaunchToWhatsNew(currentBuild: WhatsNewPreference.currentBuild,
                                                        lastShownBuild: defaults.string(forKey: WhatsNewPreference.lastShownBuildKey),
                                                        hasSeenWelcomeTour: defaults.bool(forKey: WelcomeTourPreference.shownKey))
        do {
            try Tips.configure([.displayFrequency(.immediate), .datastoreLocation(.applicationDefault)])
            isConfigured = true
        } catch {
            isConfigured = false
        }
    }

    /// Whether this is the first launch of a build on a device that had Graphite before. A new install, whose welcome tour is
    /// still to come, records its build without opening What's New (`WhatsNewAtLaunch`), so its tour starts at once.
    static func leavesThisLaunchToWhatsNew(currentBuild: String?, lastShownBuild: String?, hasSeenWelcomeTour: Bool) -> Bool {
        guard let currentBuild, !currentBuild.isEmpty else { return false }
        return hasSeenWelcomeTour && currentBuild != lastShownBuild
    }

    /// The step on the screen, nil before the tour starts, after it ends and in a launch that belongs to What's New.
    @MainActor static var currentStep: GettingStartedStep? {
        guard isConfigured, showsInThisLaunch else { return nil }
        return GettingStartedStep.step(numbered: GettingStartedTip.currentStep)
    }

    /// Whether the tour is going on: the iPad's hints wait for it.
    @MainActor static var isRunning: Bool { currentStep != nil }

    /// The first time a note shows, once the welcome tour has closed: the first step. After an update, at the launch after it.
    @MainActor static func startIfNeverShown(on device: SettingsDevice) {
        guard isConfigured, showsInThisLaunch, let first = GettingStartedStep.steps(for: device).first else { return }
        let current = GettingStartedTip.currentStep
        let resolved = current == GettingStartedStep.notStarted ? first.number : GettingStartedStep.resolvedNumber(current, on: device)
        if resolved != current { GettingStartedTip.currentStep = resolved }
    }

    /// Settings' Getting Started Tour: a new round from the first step.
    @MainActor static func showAgain(on device: SettingsDevice, defaults: UserDefaults = .standard) {
        guard isConfigured, let first = GettingStartedStep.steps(for: device).first else { return }
        // Before the round, whose change makes the controls look at it again.
        showsInThisLaunch = true
        defaults.set(defaults.integer(forKey: roundKey) + 1, forKey: roundKey)
        GettingStartedTip.currentStep = first.number
    }

    /// Settings' Getting Started Tour, once Settings has closed over the note: its popovers would otherwise open over
    /// Settings, pointing at the note's buttons behind it (seen on the iPad, 2026-12-19).
    @MainActor static func showAgainOnceSettingsClose(on device: SettingsDevice, clock: any ApplicationClock = LiveApplicationClock()) {
        Task { @MainActor in
            try? await clock.sleep(for: startDelay) // never cancelled: nothing holds this task
            showAgain(on: device)
        }
    }

    /// A step's button: Next shows the next step, Skip Tour ends the tour.
    @MainActor static func perform(_ actionIdentifier: String, at step: GettingStartedStep, on device: SettingsDevice) {
        guard GettingStartedTip.currentStep == step.number else { return }
        GettingStartedTip.currentStep = step.numberAfter(actionIdentifier, on: device)
    }

    /// The popover's close button: the whole tour ends, not only the step.
    @MainActor static func finish() {
        guard isConfigured else { return }
        GettingStartedTip.currentStep = GettingStartedStep.finished
    }
}

/// One step's tip. Its identity includes the round, so a tip closed in an earlier round shows in the next.
struct GettingStartedTip: Tip {
    static let nextAction = GettingStartedStep.nextAction
    static let skipAction = GettingStartedStep.skipAction

    /// The number of the step shown (`GettingStartedStep.number`), kept by TipKit.
    @Parameter static var currentStep: Int = -1

    let step: GettingStartedStep
    let round: Int
    let device: SettingsDevice

    var id: String { "GettingStarted.\(round).\(step.rawValue)" }
    var title: Text { Text(step.title) }
    var message: Text? { Text(step.message(on: device)) }
    var image: Image? { Image(systemName: step.systemImage(on: device)) }

    var rules: [Rule] {
        let number = step.number
        return [#Rule(Self.$currentStep) { $0 == number }]
    }

    var actions: [Action] {
        step.isLast(on: device)
            ? [Action(id: Self.nextAction, title: "Done")]
            : [Action(id: Self.nextAction, title: "Next"), Action(id: Self.skipAction, title: "Skip Tour")]
    }

    var options: [any TipOption] { [Tips.IgnoresDisplayFrequency(true)] }

    /// The tip a control gets: none in a launch that belongs to What's New, although TipKit kept the step the tour was left at.
    func shown(inThisLaunch showsInThisLaunch: Bool) -> GettingStartedTip? {
        showsInThisLaunch ? self : nil
    }
}

extension View {
    /// Points the tour's `step` at this control, its popover's arrow on `arrowEdge`. Nothing where TipKit is not set up.
    func gettingStartedTip(_ step: GettingStartedStep, arrowEdge: Edge) -> some View {
        modifier(GettingStartedTipAnchor(step: step, arrowEdge: arrowEdge))
    }

    /// Starts the tour the first time this shows (a note's view control), once the welcome tour has closed.
    func startsGettingStartedTour() -> some View {
        modifier(GettingStartedTourStart())
    }
}

private struct GettingStartedTipAnchor: ViewModifier {
    let step: GettingStartedStep
    let arrowEdge: Edge
    @AppStorage(GettingStartedTour.roundKey) private var round = 0

    func body(content: Content) -> some View {
        let device = SettingsDevice.current
        // Set once at launch, so the content's identity never changes with it.
        if GettingStartedTour.isConfigured, GettingStartedStep.steps(for: device).contains(step) {
            let tip = GettingStartedTip(step: step, round: round, device: device)
            content
                .popoverTip(tip.shown(inThisLaunch: GettingStartedTour.showsInThisLaunch), arrowEdge: arrowEdge) { action in
                    GettingStartedTour.perform(action.id, at: step, on: device)
                }
                .task(id: tip.id) {
                    for await status in tip.statusUpdates {
                        if case .invalidated(let reason) = status, reason == .tipClosed { GettingStartedTour.finish() }
                    }
                }
        } else {
            content
        }
    }
}

private struct GettingStartedTourStart: ViewModifier {
    @AppStorage(WelcomeTourPreference.shownKey) private var welcomeTourShown = false

    func body(content: Content) -> some View {
        content.task(id: welcomeTourShown) {
            guard welcomeTourShown, GettingStartedTour.isConfigured else { return }
            try? await LiveApplicationClock().sleep(for: GettingStartedTour.startDelay) // cancelled when the control leaves the screen: checked below
            guard !Task.isCancelled else { return }
            GettingStartedTour.startIfNeverShown(on: SettingsDevice.current)
        }
    }
}

/// Settings' row that closes Settings and shows the tour again, from its first step, over the note in front.
struct GettingStartedTourButton: View {
    let start: () -> Void

    var body: some View {
        if GettingStartedTour.isConfigured {
            Button("Getting Started Tour", systemImage: "hand.point.up.left", action: start)
                .accessibilityIdentifier("gettingStartedTourAgain")
        }
    }
}
