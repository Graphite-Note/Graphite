/**
 * File: PlacedNoteMarkerView.swift
 * --------------------------------
 * Layer: UI
 * Description: A note's marker on the vault's and the sidebar's maps, with its context menu (a long press, or a
 *              secondary click on the Mac): Open Note and Icon….
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */

import MapKit
import GraphiteCore

/// What a note marker's context menu does.
struct PlacedNoteMenuActions {
    let open: (VaultPath) -> Void
    /// Opens the icon picker for the note, starting from its icon.
    let chooseIcon: (VaultPath, NoteIcon?) -> Void
}

/// One note on the map. Its icon changes in place when the note's does, so the map is neither filled again nor framed
/// again for it.
final class PlacedNoteAnnotation: NSObject, MKAnnotation {
    let path: VaultPath
    let coordinate: CLLocationCoordinate2D
    let title: String?
    var icon: NoteIcon?

    init(note: PlacedNote, title: String) {
        path = note.path
        coordinate = CLLocationCoordinate2D(latitude: note.coordinate.latitude, longitude: note.coordinate.longitude)
        self.title = title
        icon = note.icon
    }
}

/// MapKit's marker for a note, which also offers its note's actions in a context menu, as a file's row does.
final class PlacedNoteMarkerView: MKMarkerAnnotationView {
    /// Nil offers no menu.
    var menuActions: PlacedNoteMenuActions? {
        didSet { describeActionsForAccessibility() }
    }

    private var note: PlacedNoteAnnotation? { annotation as? PlacedNoteAnnotation }

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        #if canImport(UIKit)
        addInteraction(UIContextMenuInteraction(delegate: self))
        #endif
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    func openNote() {
        guard let note, let menuActions else { return }
        menuActions.open(note.path)
    }

    func chooseIcon() {
        guard let note, let menuActions else { return }
        menuActions.chooseIcon(note.path, note.icon)
    }

    #if canImport(UIKit)
    /// VoiceOver offers the menu's actions on the marker itself.
    private func describeActionsForAccessibility() {
        accessibilityCustomActions = menuActions == nil ? nil : [
            UIAccessibilityCustomAction(name: "Icon…") { [weak self] _ in
                self?.chooseIcon()
                return true
            },
        ]
    }
    #else
    private func describeActionsForAccessibility() {}

    override func menu(for event: NSEvent) -> NSMenu? {
        guard menuActions != nil, note != nil else { return super.menu(for: event) }
        let menu = NSMenu()
        for (title, action) in [("Open Note", #selector(openNoteFromMenu(_:))), ("Icon…", #selector(chooseIconFromMenu(_:)))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        return menu
    }

    // Not named perform(_:), which is NSObject's performSelector: and never reaches a menu's action.
    @objc private func openNoteFromMenu(_ sender: NSMenuItem) { openNote() }
    @objc private func chooseIconFromMenu(_ sender: NSMenuItem) { chooseIcon() }
    #endif
}

#if canImport(UIKit)
extension PlacedNoteMarkerView: UIContextMenuInteractionDelegate {
    func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard menuActions != nil, note != nil else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            UIMenu(children: [
                UIAction(title: "Open Note", image: UIImage(systemName: "arrow.up.forward.square")) { _ in self?.openNote() },
                UIAction(title: "Icon…", image: UIImage(systemName: "face.smiling")) { _ in self?.chooseIcon() },
            ])
        }
    }
}
#endif
