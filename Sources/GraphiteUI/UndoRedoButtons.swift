/**
 * File: UndoRedoButtons.swift
 * ---------------------------
 * Layer: UI
 * Description: Undo and Redo for a document's toolbar and the Pencil's palettes, each with "Move Through Changes…" on a
 *              long press, and the scrubber that goes back or forward through many changes with one drag.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 10/12/2026
 */

import SwiftUI

/// Undo and Redo for a document's toolbar. Every workspace puts them just before its
/// Write toggle (the drawing editor, which has none, just before Insert or Done),
/// and they act on that document's own history.
///
/// A tap undoes or redoes one change; a long press offers "Move Through Changes…", which
/// opens a scrubber to go back or forward many changes with one drag.
struct UndoRedoButtons: View {
    let availability: UndoAvailability

    var body: some View {
        UndoRedoButton(direction: .undo, availability: availability)
        UndoRedoButton(direction: .redo, availability: availability)
    }
}

/// Undo or Redo alone, as every place that offers them draws it: the toolbars, the Pencil's palettes. A tap takes one step;
/// a long press, or a right click, offers "Move Through Changes…".
struct UndoRedoButton: View {
    enum Direction { case undo, redo }

    let direction: Direction
    let availability: UndoAvailability
    @State private var showsScrubber = false

    var body: some View {
        let isUndo = direction == .undo
        let actionName = isUndo ? availability.undoActionName : availability.redoActionName
        let title = isUndo ? "Undo" : "Redo"
        Menu {
            Button("Move Through Changes…", systemImage: "clock.arrow.circlepath") { showsScrubber = true }
        } label: {
            Label(title, systemImage: isUndo ? "arrow.uturn.backward" : "arrow.uturn.forward")
        } primaryAction: {
            if isUndo { availability.undo() } else { availability.redo() }
        }
        .disabled(isUndo ? !availability.canUndo : !availability.canRedo)
        .help(actionName.isEmpty ? title : "\(title) \(actionName)")
        .accessibilityIdentifier(isUndo ? "documentUndo" : "documentRedo")
        .popover(isPresented: $showsScrubber) {
            UndoHistoryScrubber(availability: availability)
                .presentationCompactAdaptation(.popover)
        }
    }
}

/// Goes back or forward through a document's changes with one drag: each step of the drag
/// toward the leading side undoes a change, each step back redoes one, as far as the
/// history goes. Undo and Redo at its ends take one step.
struct UndoHistoryScrubber: View {
    let availability: UndoAvailability
    /// Changes redone (positive) or undone (negative) since the scrubber opened.
    @State private var stepsFromStart = 0
    @State private var stepsWhenDragStarted: Int?

    /// How far the finger or Pencil moves for one change.
    static let stepWidth: CGFloat = 22
    private static let trackWidth: CGFloat = 220

    /// The steps from the start a drag asks for: one per `stepWidth` of its translation,
    /// negative toward the leading side.
    static func requestedSteps(forDragOf translation: CGFloat, from startingSteps: Int) -> Int {
        guard translation.isFinite else { return startingSteps }
        return startingSteps + Int((translation / stepWidth).rounded())
    }

    var body: some View {
        VStack(spacing: 14) {
            Text(summary)
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            HStack(spacing: 14) {
                Button("Undo", systemImage: "arrow.uturn.backward") { move(to: stepsFromStart - 1) }
                    .help("Undo")
                    .disabled(!availability.canUndo)
                track
                Button("Redo", systemImage: "arrow.uturn.forward") { move(to: stepsFromStart + 1) }
                    .help("Redo")
                    .disabled(!availability.canRedo)
            }
            .labelStyle(.iconOnly)
        }
        .padding(18)
    }

    private var summary: String {
        switch stepsFromStart {
        case 0: "Drag to go back through your changes"
        case ..<0: stepsFromStart == -1 ? "1 change undone" : "\(-stepsFromStart) changes undone"
        default: stepsFromStart == 1 ? "1 change redone" : "\(stepsFromStart) changes redone"
        }
    }

    private var track: some View {
        let halfTrack = Self.trackWidth / 2
        let knobOffset = min(max(CGFloat(stepsFromStart) * Self.stepWidth, -halfTrack), halfTrack)
        return ZStack {
            Capsule().fill(.quaternary).frame(height: 6)
            HStack(spacing: Self.stepWidth - 1) {
                ForEach(0..<Int(Self.trackWidth / Self.stepWidth), id: \.self) { _ in
                    Capsule().fill(.tertiary).frame(width: 1, height: 10)
                }
            }
            Circle()
                .fill(.background)
                .shadow(radius: 2, y: 1)
                .overlay { Circle().strokeBorder(.tint, lineWidth: 2) }
                .frame(width: 26, height: 26)
                .offset(x: knobOffset)
        }
        .frame(width: Self.trackWidth + 26, height: GraphiteChrome.minimumTarget)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { drag in
                let startingSteps = stepsWhenDragStarted ?? stepsFromStart
                stepsWhenDragStarted = startingSteps
                move(to: Self.requestedSteps(forDragOf: drag.translation.width, from: startingSteps))
            }
            .onEnded { _ in stepsWhenDragStarted = nil })
        .accessibilityElement()
        .accessibilityLabel("Changes")
        .accessibilityValue(summary)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: move(to: stepsFromStart + 1)
            case .decrement: move(to: stepsFromStart - 1)
            @unknown default: break
            }
        }
    }

    private func move(to requestedSteps: Int) {
        guard requestedSteps != stepsFromStart else { return }
        stepsFromStart += availability.step(by: requestedSteps - stepsFromStart)
    }
}

#if canImport(UIKit)
import UIKit

/// The scrubber opened from a UIKit button, as a popover on the iPhone too, as the toolbar's buttons open it. The
/// controller is its own popover's delegate, for as long as it is shown.
final class UndoHistoryScrubberPopover: UIHostingController<UndoHistoryScrubber>, UIPopoverPresentationControllerDelegate {
    static func present(availability: UndoAvailability, from view: UIView) {
        var presenter = view.window?.rootViewController
        while let presented = presenter?.presentedViewController, !presented.isBeingDismissed { presenter = presented }
        guard let presenter else { return }
        let scrubber = UndoHistoryScrubberPopover(rootView: UndoHistoryScrubber(availability: availability))
        scrubber.sizingOptions = .preferredContentSize
        scrubber.modalPresentationStyle = .popover
        scrubber.popoverPresentationController?.sourceView = view
        scrubber.popoverPresentationController?.sourceRect = view.bounds
        scrubber.popoverPresentationController?.delegate = scrubber
        presenter.present(scrubber, animated: true)
    }

    func adaptivePresentationStyle(for controller: UIPresentationController, traitCollection: UITraitCollection) -> UIModalPresentationStyle { .none }
}
#endif
