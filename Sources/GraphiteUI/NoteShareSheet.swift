/**
 * File: NoteShareSheet.swift
 * --------------------------
 * Layer: UI
 * Description: The sheet a note's Share opens: the forms the note can go in, the progress of making the chosen one, and the
 *              system's share sheet with it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Shows a window's requests to share a note, attached once at the root.
struct NoteSharePresentation: ViewModifier {
    @Binding var request: NoteShareRequest?
    let accentColor: Color
    /// What sharing a note reads of the open vault; nil while none is open.
    let source: (VaultPath) -> NoteShareSource?

    func body(content: Content) -> some View {
        content.sheet(item: $request) { shownRequest in
            if let source = source(shownRequest.note) {
                NoteShareSheet(source: source) { isShown in request = request?.whenSystemShareSheet(isShown: isShown) }.tint(accentColor)
            }
        }
    }
}

extension NoteShareRequest {
    /// The request once the system's share sheet opened or closed; nil when the choices close too.
    func whenSystemShareSheet(isShown: Bool) -> NoteShareRequest? {
        if !isShown, isOfVaultLeft { return nil }
        var changed = self
        changed.isWithSystemShareSheet = isShown
        return changed
    }
}

/// The forms a note can be shared in; choosing one makes it and hands it to the system's share sheet.
struct NoteShareSheet: View {
    @State private var sharing: NoteSharing
    @Environment(\.dismiss) private var dismiss
    private let systemShareSheetChanged: (_ isShown: Bool) -> Void

    init(source: NoteShareSource, systemShareSheetChanged: @escaping (_ isShown: Bool) -> Void) {
        self.systemShareSheetChanged = systemShareSheetChanged
        _sharing = State(initialValue: NoteSharing(source: source))
    }

    var body: some View {
        NavigationStack {
            Form { content }
                .formStyle(.grouped)
                .navigationTitle("Share “\(sharing.title)”")
                #if canImport(UIKit)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                }
        }
        .presentationDetents([.medium, .large])
        .sheetMinimumSize(width: 420, height: 300)
        .task { await sharing.readNote() }
        .onChange(of: sharing.parcel != nil) { _, isShown in systemShareSheetChanged(isShown) }
        .onChange(of: sharing.isSent) { _, isSent in if isSent { dismiss() } }
        .onDisappear { sharing.close() }
    }

    @ViewBuilder private var content: some View {
        switch sharing.phase {
        case .reading:
            ProgressView().appearsAfterDelay().frame(maxWidth: .infinity)
        case .failed(let message):
            Text(message)
        case .confirming(_, let leftOut):
            Section { Text(leftOut) }
            Button("Share Without Missing Files") { sharing.shareWithoutLeftOutFiles() }
        case .preparing(let form, let fractionDone):
            formRows
            Section {
                ProgressView(form.progressTitle, value: fractionDone)
                Button("Stop", role: .cancel) { sharing.stopPreparing() }
            }
        case .choosing:
            formRows
        }
    }

    private var isPreparing: Bool {
        if case .preparing = sharing.phase { true } else { false }
    }

    private var formRows: some View {
        Section {
            ForEach(sharing.forms) { form in
                Button { sharing.choose(form) } label: { NoteShareFormLabel(form: form) }
                    .buttonStyle(.plain)
                    .background {
                        NoteShareSystemSheet(parcel: sharing.parcel?.form == form ? sharing.parcel : nil) { sent in sharing.shareSheetClosed(sent: sent) }
                    }
            }
        }
        .disabled(isPreparing)
    }
}

private struct NoteShareFormLabel: View {
    let form: NoteShareForm

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(form.title)
                Text(form.explanation).font(.subheadline).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: form.systemImage).foregroundStyle(.tint)
        }
        .frame(maxWidth: .infinity, minHeight: GraphiteChrome.minimumTarget, alignment: .leading)
        .contentShape(Rectangle())
    }
}

#if canImport(UIKit)
/// The system's share sheet with the note, opened from the row of the form chosen once its file is made: a sheet on the
/// iPhone, a popover pointing at the row on the iPad. Presented by UIKit, not as a SwiftUI sheet, whose own closing came before the
/// share sheet said whether the note was sent, and while the app that took the file could still be reading it.
private struct NoteShareSystemSheet: UIViewRepresentable {
    let parcel: SharedNoteParcel?
    let closed: (_ sent: Bool) -> Void

    @MainActor
    final class Coordinator {
        var shownParcelIdentifier: UUID?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIView { UIView() }

    func updateUIView(_ view: UIView, context: Context) {
        guard let parcel, parcel.id != context.coordinator.shownParcelIdentifier else { return }
        context.coordinator.shownParcelIdentifier = parcel.id
        // After this update, as presenting changes the window it is part of.
        Task { @MainActor in present(parcel, from: view) }
    }

    private func present(_ parcel: SharedNoteParcel, from view: UIView) {
        guard var presenter = view.window?.rootViewController else { return closed(false) }
        while let presented = presenter.presentedViewController, !presented.isBeingDismissed { presenter = presented }
        let shareSheet = UIActivityViewController(activityItems: [SharedNoteItemSource(parcel: parcel)], applicationActivities: nil)
        shareSheet.completionWithItemsHandler = { _, completed, _, _ in closed(completed) }
        shareSheet.popoverPresentationController?.sourceView = view
        shareSheet.popoverPresentationController?.sourceRect = view.bounds
        presenter.present(shareSheet, animated: !GraphiteMotion.isReduced)
    }
}

/// Gives the share sheet the file, whose name and picture it shows, and gives an app that may take text the note's text with it.
final class SharedNoteItemSource: NSObject, UIActivityItemSource {
    /// The system's own activities (AirDrop, Mail, Messages, Print, opening a copy in another app) take files.
    private static let systemActivityPrefix = "com.apple.UIKit.activity."
    private static let saveToFiles = UIActivity.ActivityType("com.apple.DocumentManagerUICore.SaveToFiles")

    private let parcel: SharedNoteParcel

    init(parcel: SharedNoteParcel) {
        self.parcel = parcel
    }

    func activityViewControllerPlaceholderItem(_ controller: UIActivityViewController) -> Any { parcel.location }

    func activityViewController(_ controller: UIActivityViewController, itemForActivityType activityType: UIActivity.ActivityType?) -> Any? {
        guard parcel.text != nil, let activityType, Self.mayTakeText(activityType) else { return parcel.location }
        return parcel.itemProvider
    }

    /// Another app's share extension, and Copy. Given the file alone, an app that takes text got its address.
    static func mayTakeText(_ activityType: UIActivity.ActivityType) -> Bool {
        activityType == .copyToPasteboard || (activityType != saveToFiles && !activityType.rawValue.hasPrefix(systemActivityPrefix))
    }
}
#else
/// The Mac's share menu, opened on the row of the form chosen once its file is made.
private struct NoteShareSystemSheet: NSViewRepresentable {
    let parcel: SharedNoteParcel?
    let closed: (_ sent: Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.closed = closed
        guard let parcel, parcel.id != context.coordinator.shownParcelIdentifier else { return }
        context.coordinator.shownParcelIdentifier = parcel.id
        let picker = NSSharingServicePicker(items: Self.items(of: parcel))
        picker.delegate = context.coordinator
        // After this update, as the menu runs its own event loop.
        Task { @MainActor in picker.show(relativeTo: view.bounds, of: view, preferredEdge: .maxY) }
    }

    static func items(of parcel: SharedNoteParcel) -> [Any] {
        parcel.text == nil ? [parcel.location] : [parcel.itemProvider]
    }

    @MainActor
    final class Coordinator: NSObject, @preconcurrency NSSharingServicePickerDelegate, NSSharingServiceDelegate {
        var closed: (_ sent: Bool) -> Void = { _ in }
        var shownParcelIdentifier: UUID?

        func sharingServicePicker(_ picker: NSSharingServicePicker, didChoose service: NSSharingService?) {
            if service == nil { closed(false) }
        }

        // The sheet stays until the service is done: a service may show its own window over it.
        func sharingServicePicker(_ picker: NSSharingServicePicker, delegateFor service: NSSharingService) -> (any NSSharingServiceDelegate)? { self }
        func sharingService(_ service: NSSharingService, didShareItems items: [Any]) { closed(true) }
        func sharingService(_ service: NSSharingService, didFailToShareItems items: [Any], error: any Error) { closed(false) }
    }
}
#endif
