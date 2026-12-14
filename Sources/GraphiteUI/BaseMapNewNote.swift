/**
 * File: BaseMapNewNote.swift
 * --------------------------
 * Layer: UI
 * Description: New Note Here on a base's map: what makes the note, the press that drops its pin on SwiftUI's map (a long
 *              press on iOS, a right-click's New Note Here on the Mac, with the point it was at) and the pin it draws.
 *              The conversion of points into places stays in BaseMapView.swift, with the other MapKit code.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

import SwiftUI
import GraphiteCore
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Makes the note a base's New makes, with a place, from the name typed in the new-note card.
struct BaseMapNewNote {
    /// Makes the note and returns nil, or returns why it was not made.
    let create: (_ name: String, _ place: BaseCoordinate) async -> String?
}

extension BaseMapNewNote {
    /// New Note Here on a base's map, which makes the note New makes; nil where New cannot make one.
    @MainActor init?(model: BaseDocumentModel, services: BaseNoteServices?) {
        guard let services, model.canCreateNewItem(services: services) else { return nil }
        create = { name, place in await model.createNote(named: name, placedAt: place, services: services) }
    }
}

/// Drops New Note Here's pin at a point of the map shown, in the map's own coordinates, away from its markers: set by
/// Apple's map (through its proxy) or the tiled map (through MapKit's view).
@MainActor final class NewNoteHereDropper {
    var drop: ((CGPoint) -> Void)?
}

/// New Note Here on a base's map inside a note. The note's block takes a long press (iOS) as the lift of the embed and a
/// secondary click (Mac) as its menu (Edit Source), before the map's own press sees them; over the map, the block's menu
/// stays closed, the lift lifts nothing and hands the press to `dropper` instead (`RenderedBlockMenuContext`). The map's
/// frame is in the block's own space, where the block's points are.
struct NewNoteHereOwnsMapPress: ViewModifier {
    /// False where the map makes no notes, which leaves the presses to the whole block.
    let makesNotes: Bool
    let dropper: NewNoteHereDropper
    @Environment(\.renderedBlockMenuContext) private var blockMenuContext
    @State private var mapArea = MapArea()

    /// The map's frame, which the block's questions read when they are asked.
    @MainActor private final class MapArea {
        var frame = CGRect.zero
        var makesNotes = false
        func contains(_ point: CGPoint) -> Bool { makesNotes && frame.contains(point) }
    }

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { geometry in
                geometry.frame(in: .named(LivePreviewTableEditor.blockCoordinateSpaceName))
            } action: { frame in
                mapArea.frame = frame
            }
            .onChange(of: makesNotes, initial: true) { _, makesNotes in mapArea.makesNotes = makesNotes }
            .onAppear {
                blockMenuContext?.ownsMenuPress = { [mapArea] point in mapArea.contains(point) }
                blockMenuContext?.takeLongPress = { [mapArea, dropper] point in
                    guard mapArea.contains(point) else { return false }
                    dropper.drop?(CGPoint(x: point.x - mapArea.frame.minX, y: point.y - mapArea.frame.minY))
                    return true
                }
            }
            .onDisappear {
                blockMenuContext?.ownsMenuPress = nil
                blockMenuContext?.takeLongPress = nil
            }
    }
}

/// The press on a map that drops a new-note pin: a long press on iOS, a right-click's New Note Here on the Mac. Points are
/// in `coordinateSpace`, the one the map's proxy converts.
struct NewNoteHerePress {
    let coordinateSpace: NamedCoordinateSpace
    /// Whether a pin can be dropped at a point: not on a marker, whose own card it keeps.
    let canDrop: (CGPoint) -> Bool
    let drop: (CGPoint) -> Void
}

#if canImport(UIKit)
extension NewNoteHerePress: UIGestureRecognizerRepresentable {
    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer { UILongPressGestureRecognizer() }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        guard recognizer.state == .began else { return }
        let point = context.converter.location(in: coordinateSpace)
        if canDrop(point) { drop(point) }
    }
}
#else
extension NewNoteHerePress: NSGestureRecognizerRepresentable {
    func makeNSGestureRecognizer(context: Context) -> NSClickGestureRecognizer {
        let rightClick = NSClickGestureRecognizer()
        rightClick.buttonMask = 0x2
        rightClick.delaysSecondaryMouseButtonEvents = false
        return rightClick
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> NewNoteHereMenu { NewNoteHereMenu() }

    func handleNSGestureRecognizerAction(_ recognizer: NSClickGestureRecognizer, context: Context) {
        let point = context.converter.location(in: coordinateSpace)
        guard canDrop(point), let view = recognizer.view else { return }
        let drop = drop
        context.coordinator.menu { drop(point) }.popUp(positioning: nil, at: recognizer.location(in: view), in: view)
    }
}

/// The right-click menu of a base's map: New Note Here.
final class NewNoteHereMenu: NSObject {
    private var chosen: (() -> Void)?

    func menu(choosing chosen: @escaping () -> Void) -> NSMenu {
        self.chosen = chosen
        let menu = NSMenu()
        let item = NSMenuItem(title: "New Note Here", action: #selector(newNoteHere), keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return menu
    }

    @objc private func newNoteHere() { chosen?() }
}
#endif

/// The accent-coloured pin of the note being made on SwiftUI's map, standing on its point.
struct NewNoteMapPin: View {
    let accent: Color

    var body: some View {
        Image(systemName: "plus")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(accent, in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 2))
            .shadow(radius: 2, y: 1)
            .padding(.bottom, 6)
            .contentShape(Rectangle())
            .accessibilityElement()
            .accessibilityLabel("New Note Pin")
    }
}
