/**
 * File: BaseStarterView.swift
 * ---------------------------
 * Layer: UI
 * Description: What a new base asks first on the iPhone, the iPad and the Mac, in place of every file of the vault: the notes in a folder,
 *              with a tag, with a property, or every note, each chosen from the vault's own.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import SwiftUI
import GraphiteCore

/// The second step of the starter, after the kind of notes was chosen; nil is the first step.
enum BaseStarterStep: Hashable {
    case folder, tag, property

    static func heading(of step: BaseStarterStep?) -> String {
        switch step {
        case nil: "What should this base show?"
        case .folder: "Which folder?"
        case .tag: "Which tag?"
        case .property: "Which property?"
        }
    }

    /// What the step's choice shows, in the words of that step.
    static func subheading(of step: BaseStarterStep?) -> String {
        switch step {
        case nil: "It starts as a table of those notes and the details they share. Filter changes it later."
        case .folder: "Notes inside it are shown, subfolders included."
        case .tag: "Notes with it are shown, nested tags included."
        case .property: "Notes that have it are shown, whatever its value."
        }
    }
}

/// What a new base asks first on every device, in place of every file of the vault.
struct BaseStarterView: View {
    let model: BaseDocumentModel
    let controls: BaseControls
    let vaultChoices: BaseVaultChoices

    @State private var step: BaseStarterStep?
    @State private var searchText = ""
    @State private var folders: [BaseFolderChoice] = []
    @State private var tags: [BaseCountedChoice] = []
    @State private var properties: [BasePropertyChoice] = []
    @State private var isApplying = false
    /// At the accessibility text sizes the rows leave their icons out, as Settings' lists do: a fixed 28-point slot let
    /// the larger icons run into the names, and a slot as wide as them broke "Property" in two (checked 2026-12-02).
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// A finger's row on the phone and the iPad; the Mac's pointer needs less, as its own lists have.
    #if os(macOS)
    private static let rowMinimumHeight: CGFloat = 28
    #else
    private static let rowMinimumHeight: CGFloat = 44
    #endif
    /// On a wide pane the choices keep a reading width rather than stretching across it.
    private static let maximumWidth: CGFloat = 640

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(BaseStarterStep.heading(of: step)).font(.title3.weight(.semibold))
                    Text(BaseStarterStep.subheading(of: step)).font(.subheadline).foregroundStyle(.secondary)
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
        .frame(maxWidth: Self.maximumWidth)
        .frame(maxWidth: .infinity)
        .disabled(isApplying)
        .overlay { if isApplying { ProgressView().controlSize(.large) } }
        .animation(GraphiteMotion.animation(for: .surface), value: step)
        .task(id: step) { await loadChoices() }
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
                .frame(minHeight: Self.rowMinimumHeight)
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
                .literalTextEntry()
                .frame(minHeight: Self.rowMinimumHeight)
            Button("Back", systemImage: "chevron.backward") {
                step = nil
                searchText = ""
            }
            .frame(minHeight: Self.rowMinimumHeight)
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
            .frame(minHeight: Self.rowMinimumHeight)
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
            .frame(minHeight: Self.rowMinimumHeight)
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
