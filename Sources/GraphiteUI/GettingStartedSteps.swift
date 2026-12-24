/**
 * File: GettingStartedSteps.swift
 * -------------------------------
 * Layer: UI
 * Description: The steps of the getting-started tour, in order, for the iPhone, the iPad and the Mac and for bars that
 *              stand on the side: what each step says and which step comes after it.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import Foundation

/// A step of the tour, each about one control on the note's screen.
enum GettingStartedStep: String, CaseIterable, Sendable {
    case reading, livePreview, source, findNote, newNote, holdForHelp

    /// The tour's value before it starts, and once it is over: the steps are numbered from 0.
    static let notStarted = -1
    static let finished = 1_000

    /// The step the tour starts with, on every screen.
    static let first = GettingStartedStep.reading

    /// The steps a screen shows. The phone names its bottom bar's Find Note and New Note too. The iPad's and the Mac's
    /// other bar buttons are drawn by the system, where a popover cannot be pointed (the Inspector's step never showed on
    /// the iPad, 2026-12-19), so their tour is the view control's. Each ends by saying how to learn any other button, but
    /// with the bars on the side, whose buttons do nothing more when held.
    static func steps(for screen: GettingStartedScreen) -> [GettingStartedStep] {
        [.reading, .livePreview, .source]
            + (screen.hasPhoneBar ? [.findNote, .newNote] : [])
            + (screen.barsStandOnSide ? [] : [.holdForHelp])
    }

    /// The step to show for a number kept from before: a step this screen has not (a tour moved between versions,
    /// iPhone Duo opened or closed during it) goes on to the screen's next one.
    static func resolvedNumber(_ number: Int, on screen: GettingStartedScreen) -> Int {
        guard number >= 0, number != finished else { return number }
        return steps(for: screen).first { step in step.number >= number }?.number ?? finished
    }

    /// The tour's number for this step: its place among all steps, the same on every device.
    var number: Int { Self.allCases.firstIndex(of: self) ?? 0 }

    /// The step a number names, nil before the tour and after it.
    static func step(numbered number: Int) -> GettingStartedStep? {
        allCases.indices.contains(number) ? allCases[number] : nil
    }

    /// The identifiers of a step's actions: Next (titled Done on the last step), and Skip Tour.
    static let nextAction = "next"
    static let skipAction = "skip"

    /// The step shown after this one's action: Next moves on, and ends the tour after the last step; Skip Tour ends it.
    func numberAfter(_ actionIdentifier: String, on screen: GettingStartedScreen) -> Int {
        actionIdentifier == Self.nextAction ? nextNumber(on: screen) : Self.finished
    }

    /// The number of the step after this one on `screen`, or `finished` after the last.
    func nextNumber(on screen: GettingStartedScreen) -> Int {
        let steps = Self.steps(for: screen)
        guard let index = steps.firstIndex(of: self), index + 1 < steps.count else { return Self.finished }
        return steps[index + 1].number
    }

    func isLast(on screen: GettingStartedScreen) -> Bool { Self.steps(for: screen).last == self }

    var title: String {
        switch self {
        case .reading: "Reading"
        case .livePreview: "Live Preview"
        case .source: "Source"
        case .findNote: "Find Note"
        case .newNote: "New Note"
        case .holdForHelp: "What does a button do?"
        }
    }

    /// What the step says, as the device is used: a finger holds a button, a pointer rests on it. With the bars on the
    /// side the three views are one button's menu.
    func message(on screen: GettingStartedScreen) -> String {
        let tap = screen.device == .mac ? "Click" : "Tap"
        switch self {
        case .reading where screen.barsStandOnSide:
            return "The button with this symbol, beside the note, has its three views. "
                + "Choose Reading for a finished page, whose links, checkboxes and pictures answer a tap."
        case .livePreview where screen.barsStandOnSide: return "Choose Live Preview to write. Formatting shows as you type."
        case .source where screen.barsStandOnSide: return "Choose Source to see the note’s plain text, with every mark that formats it."
        case .reading: return "\(tap) the book to read the note as a finished page. Links, checkboxes and pictures answer a \(tap.lowercased())."
        case .livePreview: return "\(tap) the page with a pen to write. Formatting shows as you type."
        case .source: return "\(tap) </> to see the note’s plain text, with every mark that formats it."
        case .findNote: return "Opens any note from a few letters of its name."
        case .newNote: return "Starts a new note."
        case .holdForHelp:
            return screen.device == .mac ? "Rest the pointer on any button to see what it does."
                : "Hold any button for a moment to see what it does. Letting go then does not press it."
        }
    }

    /// The step's symbol: the last step's is what the device uses to learn a button, a finger or the pointer. With the
    /// bars on the side the views' steps show the one button they are about, which has the symbol of `shownView`.
    func systemImage(on screen: GettingStartedScreen, shownView: NoteViewMode? = nil) -> String {
        switch self {
        case .reading, .livePreview, .source:
            let ownMode: NoteViewMode = self == .reading ? .reading : self == .source ? .source : .livePreview
            return NoteViewModeSegment.segment(for: screen.barsStandOnSide ? shownView ?? ownMode : ownMode).symbolName
        case .findNote: return "magnifyingglass"
        case .newNote: return "square.and.pencil"
        case .holdForHelp: return screen.device == .mac ? "cursorarrow" : "hand.point.up.left"
        }
    }

    /// The step a view mode's segment of the view control shows.
    static func viewMode(_ mode: NoteViewMode) -> GettingStartedStep {
        switch mode {
        case .reading: .reading
        case .livePreview: .livePreview
        case .source: .source
        }
    }
}
