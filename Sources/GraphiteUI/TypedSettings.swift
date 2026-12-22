/**
 * File: TypedSettings.swift
 * -------------------------
 * Layer: UI
 * Description: Saves what was typed in a Settings page without Return: as the page closes, and before Graphite quits
 *              with it open.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import SwiftUI

/// What the open Settings page holds typed and not saved yet. A page saves as it closes, which at quitting is after
/// everything was waited for: quitting asks the page here first, and waits for what is still being written.
@MainActor
final class TypedSettings {
    private var savesOfOpenPages: [UUID: @MainActor () -> Void] = [:]
    private var latestWrite: Task<Void, Never>?

    /// `save` starts writing what `page` holds typed, and says so with `isBeingWritten(by:)`.
    func pageOpened(_ page: UUID, save: @escaping @MainActor () -> Void) {
        savesOfOpenPages[page] = save
    }

    func pageClosed(_ page: UUID) {
        savesOfOpenPages[page] = nil
    }

    func isBeingWritten(by write: Task<Void, Never>) {
        latestWrite = Task { [previousWrite = latestWrite] in
            await previousWrite?.value
            await write.value
        }
    }

    /// Saves what the open page holds, and returns once that and what was saved before it is written.
    func save() async {
        for savePage in Array(savesOfOpenPages.values) { savePage() }
        await latestWrite?.value
    }
}

/// Runs a page's save as the page closes, and has `typedSettings` run it when Graphite quits before that.
private struct TypedSettingsSaving: ViewModifier {
    let typedSettings: TypedSettings
    let save: @MainActor () -> Void
    @State private var page = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { typedSettings.pageOpened(page, save: save) }
            .onDisappear {
                typedSettings.pageClosed(page)
                save()
            }
    }
}

extension View {
    /// Saves what was typed in this Settings page and not submitted, with `save`.
    func savesWhatWasTyped(in typedSettings: TypedSettings, with save: @escaping @MainActor () -> Void) -> some View {
        modifier(TypedSettingsSaving(typedSettings: typedSettings, save: save))
    }
}
