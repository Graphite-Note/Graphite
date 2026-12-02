/**
 * File: BaseStarterView.swift
 * ---------------------------
 * Layer: UI
 * Description: What a new base asks first on the phone, in place of every file of the vault: the notes in a folder,
 *              with a tag, with a property, or every note, each chosen from the vault's own.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

#if os(iOS)
import SwiftUI
import GraphiteCore

struct BaseStarterView: View {
    let model: BaseDocumentModel
    let controls: BasePhoneControls
    let vaultChoices: BaseVaultChoices

    private enum Step { case folder, tag, property }

    @State private var step: Step?
    @State private var searchText = ""
    @State private var folders: [BaseFolderChoice] = []
    @State private var tags: [BaseCountedChoice] = []
    @State private var properties: [BasePropertyChoice] = []
    @State private var isApplying = false
    /// At the accessibility text sizes the rows leave their icons out, as Settings' lists do: a fixed 28-point slot let
    /// the larger icons run into the names, and a slot as wide as them broke "Property" in two (checked 2026-12-02).
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(heading).font(.title3.weight(.semibold))
                    Text(subheading).font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            }
            switch step {
            case nil: firstChoices
            case .folder: folderChoices
            case .tag: tagChoices
            case .property: propertyChoices
            }
        }
        .disabled(isApplying)
        .overlay { if isApplying { ProgressView().controlSize(.large) } }
        .animation(GraphiteMotion.animation(for: .surface), value: step)
        .task(id: step) { await loadChoices() }
    }

    private var heading: String {
        switch step {
        case nil: "What should this base show?"
        case .folder: "Which folder?"
        case .tag: "Which tag?"
        case .property: "Which property?"
        }
    }

    private var subheading: String {
        step == nil ? "It starts as a table of those notes and the details they share. Filter changes it later."
                    : "Notes inside it are shown, subfolders included."
    }

    @ViewBuilder private var firstChoices: some View {
        Section {
            choiceRow("Notes in a Folder", systemImage: "folder") { step = .folder }
            choiceRow("Notes with a Tag", systemImage: "tag") { step = .tag }
            choiceRow("Notes with a Property", systemImage: "list.bullet.rectangle") { step = .property }
            choiceRow("Every Note", systemImage: "doc.on.doc") { apply(.everyNote) }
        }
        Section {
            Button("Every File, Pictures Included") { controls.isStarterDismissed = true }
                .frame(minHeight: 44)
        }
    }

    @ViewBuilder private var folderChoices: some View {
        searchSection(prompt: "Find a folder")
        Section {
            ForEach(folders.filter { folder in matches(folder.path) }) { folder in
                countedRow(folder.path, count: folder.noteCount, systemImage: "folder") { apply(.folder(folder.path)) }
            }
        }
    }

    @ViewBuilder private var tagChoices: some View {
        searchSection(prompt: "Find a tag")
        Section {
            ForEach(tags.filter { tag in matches(tag.text) }) { tag in
                countedRow("#" + tag.text, count: tag.noteCount, systemImage: "tag") { apply(.tag(tag.text)) }
            }
        }
    }

    @ViewBuilder private var propertyChoices: some View {
        searchSection(prompt: "Find a property")
        Section {
            ForEach(properties.filter { choice in matches(choice.title) }) { choice in
                choiceRow(choice.title, systemImage: choice.systemImage, detail: choice.typeTitle) { apply(.property(choice.property.name)) }
            }
        }
    }

    private func searchSection(prompt: String) -> some View {
        Section {
            TextField(prompt, text: $searchText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .frame(minHeight: 44)
            Button("Back", systemImage: "chevron.backward") {
                step = nil
                searchText = ""
            }
            .frame(minHeight: 44)
        }
    }

    private func matches(_ text: String) -> Bool {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        return query.isEmpty || text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    private func choiceRow(_ title: String, systemImage: String, detail: String? = nil, choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            HStack(spacing: 12) {
                if !dynamicTypeSize.isAccessibilitySize { Image(systemName: systemImage).foregroundStyle(.tint).frame(width: 28) }
                Text(title).foregroundStyle(Color.primary)
                Spacer()
                if let detail { Text(detail).font(.footnote).foregroundStyle(.secondary) }
                Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
    }

    private func countedRow(_ title: String, count: Int, systemImage: String, choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            HStack(spacing: 12) {
                if !dynamicTypeSize.isAccessibilitySize { Image(systemName: systemImage).foregroundStyle(.secondary).frame(width: 28) }
                Text(title).foregroundStyle(Color.primary).lineLimit(2)
                Spacer()
                Text(count == 1 ? "1 note" : "\(count.formatted()) notes").font(.footnote).foregroundStyle(.secondary).monospacedDigit()
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
    }

    private func loadChoices() async {
        switch step {
        case nil: return
        case .folder: if folders.isEmpty { folders = await vaultChoices.folders() }
        case .tag: if tags.isEmpty { tags = await vaultChoices.tags() }
        case .property:
            if properties.isEmpty { properties = await vaultChoices.properties().filter { choice in choice.section == .note } }
        }
    }

    private func apply(_ choice: BaseStarterChoice) {
        isApplying = true
        controls.perform { [model] in await model.applyStarterChoice(choice) }
        Task {
            await controls.finishPendingEdits()
            isApplying = false
        }
    }
}
#endif
