/**
 * File: VaultSwitcher.swift
 * -------------------------
 * Layer: UI
 * Description: The vault switcher at the bottom of the sidebar, its menu (every known vault, Manage Vaults…,
 *              Reveal Vault in Finder on the Mac) and the vault manager.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.23
 * Date: 29/12/2026
 */

import SwiftUI
import UniformTypeIdentifiers
import GraphiteCore
#if canImport(UIKit)
import UIKit
#endif

/// The vault name at the bottom of the sidebar. Like Obsidian's vault switcher, it lists
/// every known vault for a one-tap switch and leads to the vault manager.
struct VaultSwitcherBar: View {
    @Bindable var workspace: WorkspaceModel
    /// Whether the sidebar shows how far the index has come in a line of its own above this bar (the iPad's, with a thin
    /// progress bar), so that this bar does not say it twice while the scan runs.
    var showsIndexingProgressAbove = false
    /// Settings at the bar's end, as Obsidian puts its gear beside the vault's name: the iPad's (2026-12-15: Settings alone
    /// at the top of the sidebar, a bar's width from •••, was the first thing wrong with it). Nil where Settings is elsewhere.
    var openSettings: (() -> Void)?
    let manageVaults: () -> Void
    @Environment(\.vaultNameBeingRestored) private var vaultNameBeingRestored

    /// The vault's name; while the window reopens its vault at launch, that vault's name
    /// rather than "Choose a Vault", which would flash up for the moment the vault takes.
    private var label: String {
        if workspace.store != nil { return workspace.title }
        return vaultNameBeingRestored ?? "Choose a Vault"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            vaultMenu
            indexingLine
        }
        .padding(.trailing, openSettings == nil ? 0 : 36)
        // Centred on the name and the line under it, a 44-point target laid over the bar so it adds no height to it.
        .overlay(alignment: .trailing) {
            if let openSettings {
                Button("Settings", systemImage: "gearshape", action: openSettings)
                    .labelStyle(.iconOnly)
                    .font(.body)
                    .foregroundStyle(Color.secondary)
                    .buttonStyle(.borderless)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                    .padding(.trailing, -12)
                    .help("Settings")
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        // The sidebar's bar draws the background (`sidebarBar`); the iPad's is set off from
        // the rows by a line, and the Mac's scroll edge effect needs none.
        #if canImport(UIKit)
        .overlay(alignment: .top) { Hairline() }
        #endif
    }

    private var vaultMenu: some View {
        Menu {
            VaultSwitcherMenuItems(workspace: workspace, manageVaults: manageVaults, showsIndexingMessage: false)
        } label: {
            HStack(spacing: 8) {
                // Concrete colors: a menu label's hierarchical styles would take the tint.
                Image(systemName: "books.vertical").foregroundStyle(Color.secondary)
                Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(Color.secondary)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        // The label alone, with its ⌃⌄: the Mac drew a button around it with a ▾ of its own, two arrows side by side.
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .accessibilityLabel(workspace.store == nil && vaultNameBeingRestored == nil ? "Choose a vault" : "Vault \(label)")
        .accessibilityHint("Switches to another vault")
    }

    @ViewBuilder private var indexingLine: some View {
        if workspace.store != nil && (workspace.indexScan.isRunning || !workspace.indexScan.message.isEmpty)
            && !(showsIndexingProgressAbove && workspace.indexScan.progress != nil) {
            HStack(spacing: 6) {
                if workspace.indexScan.isRunning { ProgressView().controlSize(.mini) }
                Text(workspace.indexScan.message).font(.caption).foregroundStyle(GraphiteChrome.explanatoryText).lineLimit(1)
            }
            .padding(.leading, 30)
        }
    }
}

/// Obsidian's vault manager: every known vault, plus creating a vault or opening a folder
/// as one. Shown as a sheet, and as the welcome screen when no vault is open.
struct VaultManagerView: View {
    @Bindable var workspace: WorkspaceModel
    /// A sheet closes once a vault opens; the welcome screen is replaced by the vault.
    var isPresentedAsSheet = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accent) private var accent
    @State private var showsFolderPicker = false
    @State private var showsNewVaultForm = false
    @State private var showsGuide = false
    @State private var errorMessage: String?
    /// A vault to take off the list that keeps text its files could not take, asked about first.
    @State private var removalLoss: VaultRemovalLoss?

    var body: some View {
        vaultList
        .navigationTitle(isPresentedAsSheet ? "Vaults" : "")
        #if canImport(UIKit)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if isPresentedAsSheet { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .fileImporter(isPresented: $showsFolderPicker, allowedContentTypes: [.folder]) { pickedFolder in
            switch pickedFolder {
            case .success(let folder): Task { await open { try await workspace.openFolderAsVault(folder) } }
            case .failure(let error): errorMessage.report(error)
            }
        }
        .sheet(isPresented: $showsNewVaultForm) {
            NewVaultForm(workspace: workspace) { if isPresentedAsSheet { dismiss() } }
                .tint(accent)
        }
        .errorAlert($errorMessage)
        .alert("Remove “\(removalLoss?.vault.name ?? "")” and Its Unsaved Text?",
               isPresented: Binding(get: { removalLoss != nil }, set: { isPresented in if !isPresented { removalLoss = nil } }),
               presenting: removalLoss) { loss in
            Button("Remove and Delete Text", role: .destructive) { Task { await removeFromList(loss.vault) } }
            Button("Cancel", role: .cancel) {}
        } message: { loss in
            Text(loss.message)
        }
    }

    /// On the Mac, a grouped form like System Settings', its rows the width of the window;
    /// the welcome screen's has no background of its own, so it sits on the window's.
    @ViewBuilder private var vaultList: some View {
        #if os(macOS)
        if isPresentedAsSheet {
            Form { vaultSections }.formStyle(.grouped)
        } else {
            VStack(spacing: 0) {
                welcomeHeader.padding(.top, 56).padding(.horizontal, 24)
                Form { vaultSections }.formStyle(.grouped).scrollContentBackground(.hidden)
            }
        }
        #else
        List {
            if !isPresentedAsSheet {
                Section {
                    welcomeHeader
                        .padding(.vertical, 24)
                        .listRowBackground(Color.clear)
                }
            }
            vaultSections
        }
        .listStyle(.insetGrouped)
        #endif
    }

    private var welcomeHeader: some View {
        VStack(spacing: 12) {
            Image(systemName: "pencil.and.scribble").font(.system(size: 52, weight: .light)).foregroundStyle(.tint)
            Text("Welcome to Graphite").font(.largeTitle.weight(.semibold))
            Text(welcomeSummary)
                .font(.title3).foregroundStyle(GraphiteChrome.explanatoryText).multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button("Take the Tour", systemImage: "sparkles") { workspace.isWelcomeTourAskedFor = true }
                Button("Guide", systemImage: "book") { showsGuide = true }
            }
            .buttonStyle(.bordered)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .guide(isPresented: $showsGuide)
    }

    /// The phone says where vaults live (`VaultLocationWords`); the iPad and the Mac keep their words.
    private var welcomeSummary: String {
        SettingsDevice.current == .phone ? VaultLocationWords.welcomeSummary(deviceName: "iPhone")
            : "Notes, handwriting, PDFs, and lectures, kept in ordinary files you own. A vault is a folder, and it can be an existing Obsidian vault."
    }

    @ViewBuilder private var vaultSections: some View {
        if !workspace.vaultLibrary.vaults.isEmpty {
            Section {
                ForEach(workspace.vaultLibrary.vaults) { vault in
                    KnownVaultRow(vault: vault, location: workspace.vaultLibrary.readableLocation(of: vault), isOpen: vault.id == workspace.currentVaultIdentifier) {
                        Task { await open { try await workspace.openVault(vault) } }
                    } remove: {
                        Task {
                            removalLoss = await workspace.unsavedTextLostByRemoving(vault)
                            if removalLoss == nil { await removeFromList(vault) }
                        }
                    }
                }
            } header: {
                // The sheet's title already says "Vaults".
                if !isPresentedAsSheet { Text("Your vaults") }
            }
        }
        Section {
            GuideVaultButton(title: "Try the Guide Vault", note: nil, isListRow: true) { if isPresentedAsSheet { dismiss() } }
            Button { showsNewVaultForm = true } label: {
                VaultActionLabel(title: "Create New Vault", detail: "Start a vault in a new, empty folder.", systemImage: "plus.rectangle.on.folder")
            }
            Button { showsFolderPicker = true } label: {
                VaultActionLabel(title: "Open Folder as Vault", detail: "Choose an existing folder, such as an Obsidian vault in iCloud Drive.", systemImage: "folder")
            }
        } footer: {
            if !workspace.vaultLibrary.vaults.isEmpty {
                Text("Removing a vault from this list forgets it and deletes its File recovery snapshots on this device. The folder and its files stay where they are.")
                    .explanatoryFooterText()
            }
        }
        #if os(macOS)
        // Rows of the form, as the vaults above are, rather than bordered buttons.
        .buttonStyle(.plain)
        #endif
    }

    /// Runs an opening action and closes the sheet once the vault is open.
    private func open(_ opening: () async throws -> Void) async {
        await perform(closingSheetOnSuccess: true) {
            try await opening()
            workspace.commitFeedback.play()
        }
    }

    private func removeFromList(_ vault: KnownVault) async {
        await perform(closingSheetOnSuccess: false) { try workspace.removeFromVaultList(vault) }
    }

    /// Runs an action of the sheet and shows why it failed in the sheet, where the window's
    /// alert cannot appear.
    private func perform(closingSheetOnSuccess: Bool, _ action: () async throws -> Void) async {
        do {
            try await action()
            if closingSheetOnSuccess, isPresentedAsSheet { dismiss() }
        } catch { errorMessage.report(error) }
    }
}

private struct KnownVaultRow: View {
    let vault: KnownVault
    let location: String
    let isOpen: Bool
    let open: () -> Void
    let remove: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 14) {
                Image(systemName: isOpen ? "folder.fill" : "folder").font(.title2).foregroundStyle(.tint).frame(width: 32)
                VStack(alignment: .leading, spacing: 3) {
                    Text(vault.name).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                    details.font(.caption).foregroundStyle(GraphiteChrome.explanatoryText).lineLimit(1)
                }
                Spacer(minLength: 8)
                if isOpen { Text("Open").font(.caption.weight(.semibold)).foregroundStyle(GraphiteChrome.explanatoryText) }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        .contextMenu {
            if !isOpen { Button("Remove from List", systemImage: "minus.circle", role: .destructive, action: remove) }
        }
        .swipeActions {
            // Red like other destructive swipes, rather than the app's accent tint.
            if !isOpen { Button("Remove", systemImage: "minus.circle", role: .destructive, action: remove).tint(.red) }
        }
    }

    /// Where the folder is and when it was last opened, on one line where both fit, else one under the other: cut in the
    /// middle, a line of both lost the end of the place and the start of "opened". Only a place too long for a line of its
    /// own is cut, between its ends, which tell folders apart.
    @ViewBuilder private var details: some View {
        if isOpen {
            Text(location).truncationMode(.middle)
        } else {
            let lastOpened = vault.lastOpenedDate.formatted(.relative(presentation: .named))
            ViewThatFits(in: .horizontal) {
                Text("\(location) · opened \(lastOpened)")
                VStack(alignment: .leading, spacing: 1) {
                    Text(location).truncationMode(.middle)
                    Text("Opened \(lastOpened)")
                }
            }
        }
    }
}

private struct VaultActionLabel: View {
    let title: String
    let detail: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: systemImage).font(.title2).frame(width: 32)
                #if os(macOS)
                .foregroundStyle(.tint)
                #endif
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.medium))
                // A concrete color, so the button's tint does not wash out the description.
                Text(detail).font(.caption).foregroundStyle(GraphiteChrome.explanatoryText)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        // The whole row answers a click, as a vault's row does.
        .contentShape(Rectangle())
    }
}

/// Names a new vault and chooses where its folder goes.
struct NewVaultForm: View {
    @Bindable var workspace: WorkspaceModel
    let didCreate: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    /// Where the vault's folder goes; nil on a Mac until a folder is picked.
    @State private var place = NewVaultPlace.defaultPlace(isApplicationICloudFolderAvailable: false)
    /// Found when the form appears, off the main thread.
    @State private var isApplicationICloudFolderAvailable = false
    @State private var showsParentFolderPicker = false
    @State private var isCreating = false
    @State private var errorMessage: String?
    @FocusState private var isNameFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Vault name", text: $name, prompt: Text("My Notes"))
                        .accessibilityLabel("Vault name")
                        #if canImport(UIKit)
                        .textInputAutocapitalization(.words)
                        #endif
                        .focused($isNameFocused)
                        .onSubmit(create)
                } header: {
                    // A visible label: the placeholder alone went away as soon as a letter was typed.
                    Text("Name")
                } footer: {
                    Text("A vault is an ordinary folder. Graphite creates an empty folder with this name.").explanatoryFooterText()
                }
                Section {
                    locationRow
                    Button("Choose Folder…", systemImage: "folder") { showsParentFolderPicker = true }
                } footer: {
                    Text(locationFooter).explanatoryFooterText()
                }
            }
            .formStyle(.grouped)
            .navigationTitle("New Vault")
            #if canImport(UIKit)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create", action: create).disabled(!canCreate)
                }
            }
            .fileImporter(isPresented: $showsParentFolderPicker, allowedContentTypes: [.folder]) { pickedFolder in
                switch pickedFolder {
                case .success(let folder): place = .pickedFolder(folder)
                case .failure(let error): errorMessage.report(error)
                }
            }
            .errorAlert($errorMessage)
            .onAppear { isNameFocused = true }
            .task { await findApplicationICloudFolder() }
        }
        .sheetMinimumSize(width: 360, height: 320)
    }

    /// The places to choose from, or a prompt to choose a folder when there is none (a Mac
    /// without iCloud).
    @ViewBuilder private var locationRow: some View {
        let choices = NewVaultPlace.choices(isApplicationICloudFolderAvailable: isApplicationICloudFolderAvailable, selection: place)
        if choices.isEmpty {
            LabeledContent("Location") { Text("Choose a folder").foregroundStyle(GraphiteChrome.explanatoryText) }
        } else {
            Picker("Location", selection: $place) {
                ForEach(choices, id: \.self) { choice in
                    Text(choice.title(deviceName: deviceName)).tag(Optional(choice))
                }
            }
        }
    }

    /// Offers Graphite's iCloud Drive folder once it is known to be reachable, and starts
    /// there unless a place was already chosen.
    private func findApplicationICloudFolder() async {
        isApplicationICloudFolderAvailable = await workspace.isApplicationICloudFolderAvailable()
        if place == NewVaultPlace.defaultPlace(isApplicationICloudFolderAvailable: false) {
            place = NewVaultPlace.defaultPlace(isApplicationICloudFolderAvailable: isApplicationICloudFolderAvailable)
        }
    }

    private var deviceName: String {
        #if canImport(UIKit)
        UIDevice.current.model
        #else
        "Mac"
        #endif
    }

    /// One line on the phone: where the vault will live and whether it reaches the other devices (`VaultLocationWords`).
    private var locationFooter: String {
        if SettingsDevice.current == .phone {
            return place.map { place in VaultLocationWords.newVaultLine(place: place, deviceName: "iPhone") } ?? ""
        }
        let obsidianAdvice = NewVaultPlace.offersApplicationDocuments
            ? "To use the vault in Obsidian on this device too, choose iCloud Drive › Obsidian."
            : "To use the vault in Obsidian too, choose the folder where you keep your Obsidian vaults."
        guard isApplicationICloudFolderAvailable else {
            return NewVaultPlace.offersApplicationDocuments
                ? "Graphite's folder appears in the Files app. To sync with your other devices, choose a folder in iCloud Drive. " + obsidianAdvice
                : obsidianAdvice
        }
        return "Graphite's folder in iCloud Drive keeps the vault on your other devices too. " + obsidianAdvice
    }

    private var canCreate: Bool {
        !isCreating && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && place != nil
    }

    private func create() {
        guard canCreate, let place else { return }
        isCreating = true
        Task {
            defer { isCreating = false }
            do {
                try await workspace.createVault(named: name, in: place)
                dismiss(); didCreate()
            } catch { errorMessage.report(error) }
        }
    }
}

extension VaultManagerView {
    /// The vault manager in a window with no vault open: 600 points wide in the middle, with the list's grouped
    /// grey reaching the window's edges on iOS instead of stopping at the list's sides.
    func centredInEmptyWindow() -> some View {
        #if os(iOS)
        modifier(CentredInEmptyWindow())
        #else
        frame(maxWidth: 600).frame(maxWidth: .infinity)
        #endif
    }
}

#if os(iOS)
/// A list has margins of its own only in a compact window. Beside the open sidebar of iPhone Duo's inner display the room is
/// narrower than 600 points and the window regular: the list's cards stood against the sidebar (seen 2026-12-24).
private struct CentredInEmptyWindow: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: 600)
            .padding(.horizontal, horizontalSizeClass == .regular ? 20 : 0)
            .frame(maxWidth: .infinity)
            .background(Color(uiColor: .systemGroupedBackground))
    }
}
#endif

extension View {
    /// An alert for an error that belongs to this view, such as one inside a sheet.
    func errorAlert(_ errorMessage: Binding<String?>) -> some View {
        alert("Graphite", isPresented: Binding(get: { errorMessage.wrappedValue != nil }, set: { isPresented in if !isPresented { errorMessage.wrappedValue = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage.wrappedValue ?? "") }
    }
}

extension EnvironmentValues {
    /// The name of the vault a window is reopening at launch, until it has opened or failed
    /// to; nil otherwise. The sidebar then shows that the vault is coming rather than that
    /// none is open (`GraphiteRootView`).
    @Entry var vaultNameBeingRestored: String? = nil
}
