/**
 * File: GettingStartedSteps.swift
 * -------------------------------
 * Layer: UI
 * Description: The steps of the getting-started tour, in order, for the iPhone, the iPad and the Mac: what each step
 *              says and which step comes after it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 21/12/2026
 */

import Foundation

/// A step of the tour, each about one control on the note's screen.
enum GettingStartedStep: String, CaseIterable, Sendable {
    case reading, livePreview, source, findNote, newNote, holdForHelp

    /// The tour's value before it starts, and once it is over: the steps are numbered from 0.
    static let notStarted = -1
    static let finished = 1_000

    /// The steps a device shows. The phone names its bottom bar's Find Note and New Note too. The iPad's and the Mac's
    /// other bar buttons are drawn by the system, where a popover cannot be pointed (the Inspector's step never showed on
    /// the iPad, 2026-12-19), so their tour is the view control's. Each ends by saying how to learn any other button.
    static func steps(for device: SettingsDevice) -> [GettingStartedStep] {
        switch device {
        case .phone: [.reading, .livePreview, .source, .findNote, .newNote, .holdForHelp]
        case .pad, .mac: [.reading, .livePreview, .source, .holdForHelp]
        }
    }

    /// The step to show for a number kept from before: a step this device has not (a tour moved between versions)
    /// goes on to the device's next one.
    static func resolvedNumber(_ number: Int, on device: SettingsDevice) -> Int {
        guard number >= 0, number != finished else { return number }
        return steps(for: device).first { step in step.number >= number }?.number ?? finished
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
    func numberAfter(_ actionIdentifier: String, on device: SettingsDevice) -> Int {
        actionIdentifier == Self.nextAction ? nextNumber(on: device) : Self.finished
    }

    /// The number of the step after this one on `device`, or `finished` after the last.
    func nextNumber(on device: SettingsDevice) -> Int {
        let steps = Self.steps(for: device)
        guard let index = steps.firstIndex(of: self), index + 1 < steps.count else { return Self.finished }
        return steps[index + 1].number
    }

    func isLast(on device: SettingsDevice) -> Bool { Self.steps(for: device).last == self }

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

    /// What the step says, as the device is used: a finger holds a button, a pointer rests on it.
    func message(on device: SettingsDevice) -> String {
        let tap = device == .mac ? "Click" : "Tap"
        switch self {
        case .reading: return "\(tap) the book to read the note as a finished page. Links, checkboxes and pictures answer a \(tap.lowercased())."
        case .livePreview: return "\(tap) the page with a pen to write. Formatting shows as you type."
        case .source: return "\(tap) </> to see the note’s plain text, with every mark that formats it."
        case .findNote: return "Opens any note from a few letters of its name."
        case .newNote: return "Starts a new note."
        case .holdForHelp:
            return device == .mac ? "Rest the pointer on any button to see what it does."
                : "Hold any button for a moment to see what it does. Letting go then does not press it."
        }
    }

    /// The step's symbol: the last step's is what the device uses to learn a button, a finger or the pointer.
    func systemImage(on device: SettingsDevice) -> String {
        switch self {
        case .reading: "book"
        case .livePreview: "long.text.page.and.pencil"
        case .source: "chevron.left.forwardslash.chevron.right"
        case .findNote: "magnifyingglass"
        case .newNote: "square.and.pencil"
        case .holdForHelp: device == .mac ? "cursorarrow" : "hand.point.up.left"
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
