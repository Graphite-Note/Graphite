/**
 * File: FileListFolderDrop.swift
 * ------------------------------
 * Layer: UI
 * Description: Drops on a folder of the file list on the iPhone and the iPad: a file or folder dragged onto a folder's row
 *              moves into it, a file from another app is copied into it, and the folder is marked while the drag is over
 *              it. SwiftUI's list sends every drop to its own drop delegate, which never asks a row's onDrop, so the list's
 *              delegate is wrapped here and the rows of folders say which folder they are.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

#if canImport(UIKit)
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import GraphiteCore

/// Placed behind a row of the file list: names the folder a drop on it lands in, the folder itself or the one that holds
/// the file, for `FileListFolderDropInteraction`, which finds it under the drag, and puts that interaction on the list
/// around the row once the row is in a window.
struct FileListFolderDropTarget: UIViewRepresentable {
    let folder: VaultPath
    /// Takes what is dropped on the folder (`WorkspaceModel.receiveDrop(_:into:)`); false when nothing in it can be used.
    let receive: ([NSItemProvider], VaultPath) -> Bool
    /// Told when a drag comes over the row and when it leaves.
    let setTargeted: (Bool) -> Void

    func makeUIView(context: Context) -> FileListFolderDropMarker { FileListFolderDropMarker() }

    func updateUIView(_ marker: FileListFolderDropMarker, context: Context) {
        marker.target = self
    }
}

/// The view behind a row; it takes no touches.
final class FileListFolderDropMarker: UIView {
    var target: FileListFolderDropTarget?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        var ancestor = superview
        while let view = ancestor, !(view is UICollectionView) { ancestor = view.superview }
        guard let list = ancestor as? UICollectionView else { return } // a row outside a list takes its drops from SwiftUI
        FileListFolderDropInteraction.install(on: list)
    }
}

/// The list's drop delegate in front of SwiftUI's: over a row it takes the drop for the row's folder, anywhere else it
/// leaves the drop to SwiftUI's delegate. An interaction of the list, so the list keeps it for as long as it lives.
final class FileListFolderDropInteraction: NSObject, UIInteraction, UICollectionViewDropDelegate {
    private(set) weak var view: UIView?
    /// SwiftUI's own drop delegate of the list (the list holds it weakly, SwiftUI keeps it).
    private weak var listDelegate: UICollectionViewDropDelegate?
    /// The row the drag is over.
    private weak var targetedMarker: FileListFolderDropMarker?

    /// Puts the interaction on `list`, or puts it back in front of the delegate SwiftUI set again.
    static func install(on list: UICollectionView) {
        let interaction = list.interactions.lazy.compactMap { interaction in interaction as? FileListFolderDropInteraction }.first
            ?? { let made = FileListFolderDropInteraction(); list.addInteraction(made); return made }()
        guard list.dropDelegate !== interaction else { return }
        interaction.listDelegate = list.dropDelegate
        list.dropDelegate = interaction
    }

    func willMove(to view: UIView?) {}
    func didMove(to view: UIView?) { self.view = view }

    // MARK: Drop delegate

    func collectionView(_ collectionView: UICollectionView, canHandle session: UIDropSession) -> Bool {
        session.hasItemsConforming(toTypeIdentifiers: [UTType.item.identifier])
            || listDelegate?.collectionView?(collectionView, canHandle: session) == true
    }

    func collectionView(_ collectionView: UICollectionView, dropSessionDidUpdate session: UIDropSession,
                        withDestinationIndexPath destinationIndexPath: IndexPath?) -> UICollectionViewDropProposal {
        if let marker = folderMarker(under: session.location(in: collectionView), in: collectionView) {
            target(marker)
            // An item of the vault moves; a file from another app is copied in.
            return UICollectionViewDropProposal(operation: session.localDragSession == nil ? .copy : .move, intent: .unspecified)
        }
        target(nil)
        return listDelegate?.collectionView?(collectionView, dropSessionDidUpdate: session, withDestinationIndexPath: destinationIndexPath)
            ?? UICollectionViewDropProposal(operation: .forbidden)
    }

    func collectionView(_ collectionView: UICollectionView, performDropWith coordinator: UICollectionViewDropCoordinator) {
        let location = coordinator.session.location(in: collectionView)
        // The drop goes into the folder shown marked while its row is still under the finger; UIKit sends no update while the
        // drag rests, so the mark is what the person last saw.
        let marked = targetedMarker.flatMap { marker in Self.isShown(marker, at: location, in: collectionView) ? marker : nil }
        target(nil)
        guard let marker = marked ?? folderMarker(under: location, in: collectionView), let folderTarget = marker.target else {
            listDelegate?.collectionView(collectionView, performDropWith: coordinator)
            return
        }
        _ = folderTarget.receive(coordinator.items.map(\.dragItem.itemProvider), folderTarget.folder)
    }

    func collectionView(_ collectionView: UICollectionView, dropSessionDidExit session: UIDropSession) {
        target(nil)
        listDelegate?.collectionView?(collectionView, dropSessionDidExit: session)
    }

    func collectionView(_ collectionView: UICollectionView, dropSessionDidEnd session: UIDropSession) {
        target(nil)
        listDelegate?.collectionView?(collectionView, dropSessionDidEnd: session)
    }

    func collectionView(_ collectionView: UICollectionView, dropSessionDidEnter session: UIDropSession) {
        listDelegate?.collectionView?(collectionView, dropSessionDidEnter: session)
    }

    func collectionView(_ collectionView: UICollectionView, dropPreviewParametersForItemAt indexPath: IndexPath) -> UIDragPreviewParameters? {
        listDelegate?.collectionView?(collectionView, dropPreviewParametersForItemAt: indexPath)
    }

    // MARK: The folder under the drag

    /// The marker of the row at `location`, nil between rows. A cell SwiftUI gave to another row
    /// can still hold the marker of the row it showed before, out of sight or elsewhere: only a marker shown where the drag
    /// is counts.
    func folderMarker(under location: CGPoint, in collectionView: UICollectionView) -> FileListFolderDropMarker? {
        guard let indexPath = collectionView.indexPathForItem(at: location), let cell = collectionView.cellForItem(at: indexPath) else { return nil }
        return Self.markers(in: cell).first { marker in Self.isShown(marker, at: location, in: collectionView) }
    }

    private static func markers(in view: UIView) -> [FileListFolderDropMarker] {
        if let marker = view as? FileListFolderDropMarker { return [marker] }
        return view.subviews.flatMap { subview in markers(in: subview) }
    }

    /// Whether `marker` names a folder, is in the window with nothing above it hidden, and covers `location`.
    private static func isShown(_ marker: FileListFolderDropMarker, at location: CGPoint, in collectionView: UICollectionView) -> Bool {
        guard marker.target != nil, marker.window != nil else { return false }
        var view: UIView? = marker
        while let shownView = view, shownView !== collectionView {
            if shownView.isHidden || shownView.alpha == 0 { return false }
            view = shownView.superview
        }
        return marker.convert(marker.bounds, to: collectionView).contains(location)
    }

    /// Marks the folder of the row the drag is over, and unmarks that of the row it left.
    private func target(_ marker: FileListFolderDropMarker?) {
        guard marker !== targetedMarker else { return }
        targetedMarker?.target?.setTargeted(false)
        targetedMarker = marker
        marker?.target?.setTargeted(true)
    }
}
#endif
