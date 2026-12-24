/**
 * File: MacMapWindow.swift
 * ------------------------
 * Layer: UI
 * Description: The Mac's Map View in a window of its own, beside the notes it shows, and what opens it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(macOS)
import SwiftUI

/// The map the map's window shows: that of the window of notes that asked for one last.
@MainActor @Observable
final class MacMapWindowContent {
    private(set) var map: VaultMapScreen?
    /// Counts the maps shown: another window's, or one centred on another note, starts anew; Map View chosen again only
    /// brings the map to the front as it was left.
    private(set) var mapNumber = 0

    func show(_ requested: VaultMapScreen) {
        var shown = requested
        // The note is asked for once: the map keeps it, and the next one asked for starts without it.
        shown.focusPathInItsWindow = requested.workspace.mapFocusPath
        requested.workspace.mapFocusPath = nil
        if requested.workspace !== map?.workspace || shown.focusPathInItsWindow != nil {
            mapNumber += 1
        } else {
            shown.focusPathInItsWindow = map?.focusPathInItsWindow
        }
        map = shown
    }

    func windowClosed() { map = nil }

    /// A window of notes that closes takes its map along.
    func windowOfNotesClosed(showing closedMap: VaultMapScreen) {
        if map?.workspace === closedMap.workspace { windowClosed() }
    }
}

/// The map's window. A note opened from it shows in the window of notes, which comes to the front; the map stays open.
struct MacMapWindow: View {
    let processServices: ProcessServices
    let content: MacMapWindowContent
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let map = content.map {
                map
                    .id(content.mapNumber)
                    .modifier(MacMapWindowClosing(isOffered: map.workspace.preferences.isEnabled(.map) && map.workspace.store != nil,
                                                  close: { dismiss() }))
            } else {
                Color.clear
            }
        }
        .tint(accentColor)
        .environment(\.accent, accentColor)
        .environment(\.deviceLocation, processServices.deviceLocation)
        .preferredColorScheme(processServices.preferences.appearanceMode.colorScheme)
        .onChange(of: content.map == nil, initial: true) { _, isEmpty in if isEmpty { dismiss() } }
        .onDisappear { content.windowClosed() }
        .closesWindowWithCommandW("Close Map")
    }

    /// The accent color of the vault the map shows.
    private var accentColor: Color { content.map?.workspace.accentColor ?? .accentColor }
}

/// Closes the map once its vault is closed or Map View is turned off.
private struct MacMapWindowClosing: ViewModifier {
    let isOffered: Bool
    let close: () -> Void

    func body(content: Content) -> some View {
        content.onChange(of: isOffered) { _, isOffered in if !isOffered { close() } }
    }
}

/// Opens the map's window for a window of notes that asked for the map (`WorkspaceModel.isMapPresented`).
struct MacMapWindowOpening: ViewModifier {
    @Binding var isMapAskedFor: Bool
    let map: VaultMapScreen
    @Environment(MacMapWindowContent.self) private var mapWindowContent: MacMapWindowContent?
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content
            .onChange(of: isMapAskedFor, initial: true) { _, isAskedFor in
                guard isAskedFor, let mapWindowContent else { return }
                isMapAskedFor = false
                mapWindowContent.show(map)
                openWindow(id: GraphiteMacScenes.mapWindowIdentifier)
            }
            .onDisappear { mapWindowContent?.windowOfNotesClosed(showing: map) }
    }
}
#endif
