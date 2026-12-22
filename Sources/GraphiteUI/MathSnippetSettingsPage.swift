/**
 * File: MathSnippetSettingsPage.swift
 * -----------------------------------
 * Layer: UI
 * Description: Settings › Math Snippets: the vault's snippets, the ones left out and why, and LaTeX Suite's switches and
 *              fields that work in Graphite.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import SwiftUI
import GraphiteCore

/// LaTeX Suite's settings of the open vault. Every change is written into the plugin's own
/// data.json, where Obsidian finds it.
struct MathSnippetSettingsPage: View {
    let library: MathSnippetLibrary
    @State private var editedText: MathSnippetTextSheet.Kind?
    @State private var usesLaTeXSuiteInObsidian = false

    var body: some View {
        Form {
            if let contents = library.contents {
                snippetsSection(contents)
                if !library.problems.isEmpty { problemsSection }
                keysSection(contents.files.settings)
                fractionSection(contents.files.settings)
                matrixSection(contents.files.settings)
                bracketSection(contents.files.settings)
                previewSection(contents.files.settings)
                advancedSection(contents.files.settings)
            } else if library.failureMessage == nil {
                ProgressView().frame(maxWidth: .infinity)
            }
            if let failureMessage = library.failureMessage {
                Section { Label(failureMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            }
        }
        .navigationTitle("Math Snippets")
        .task {
            usesLaTeXSuiteInObsidian = await library.usesLaTeXSuiteInObsidian()
            await library.readNow()
        }
        .sheet(item: $editedText) { kind in MathSnippetTextSheet(kind: kind, library: library) }
    }

    // MARK: Snippets

    private func snippetsSection(_ contents: MathSnippetLibrary.Contents) -> some View {
        let settings = contents.files.settings
        return Section {
            LabeledContent("Snippets", value: contents.collection.snippetCount.formatted())
            if library.isPaused { Button("Turn On Again", systemImage: "play") { library.isPaused = false } }
            toggle("Expand Snippets", .expandsSnippets, settings)
            if settings[.loadsSnippetsFromFile] {
                text("Snippets File or Folder", .snippetsFile, settings)
            } else {
                Button("Edit Snippets…", systemImage: "square.and.pencil") { editedText = .snippets }
            }
            toggle("Read Snippets from a File", .loadsSnippetsFromFile, settings)
            if settings[.loadsVariablesFromFile] {
                text("Variables File or Folder", .variablesFile, settings)
            } else {
                Button("Edit Snippet Variables…", systemImage: "square.and.pencil") { editedText = .variables }
            }
            toggle("Read Variables from a File", .loadsVariablesFromFile, settings)
        } header: {
            Text("Snippets")
        } footer: {
            Text(origin(contents.files)).formFooterAlignment()
        }
    }

    private func origin(_ files: MathSnippetVaultFiles) -> String {
        guard files.hasSettingsFile else {
            return "These are LaTeX Suite's own snippets. Once something is changed here, the snippets and settings are kept in this vault, "
                + "where the LaTeX Suite plugin for Obsidian finds them."
        }
        return usesLaTeXSuiteInObsidian
            ? "These are the snippets and settings of LaTeX Suite in this vault. A change here also changes them in Obsidian."
            : "These snippets and settings are kept in this vault in the form of the LaTeX Suite plugin for Obsidian, which finds them there."
    }

    private var problemsSection: some View {
        Section {
            ForEach(library.problems) { problem in
                VStack(alignment: .leading, spacing: 2) {
                    Text(problem.line.map { line in "\(problem.name), line \(line)" } ?? problem.name).font(.callout.monospaced())
                    Text(problem.explanation).font(.caption).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        } header: {
            Text("Left Out")
        } footer: {
            Text("The other snippets work.").formFooterAlignment()
        }
    }

    // MARK: Keys and helpers

    private func keysSection(_ settings: MathSnippetSettings) -> some View {
        Section {
            key("Expand a Snippet", .expandKey, settings)
            key("Next Place to Fill In", .nextTabstopKey, settings)
            key("Previous Place", .previousTabstopKey, settings)
        } header: {
            Text("Keys")
        } footer: {
            Text("A character, Space, Tab or Enter, alone or with Shift, as in Shift-Tab. Automatic snippets need no key.").formFooterAlignment()
        }
    }

    private func fractionSection(_ settings: MathSnippetSettings) -> some View {
        Section {
            toggle("Make Fractions", .makesFractions, settings)
            if settings[.makesFractions] {
                key("Key", .fractionKey, settings)
                text("Command", .fractionCommand, settings)
                text("Ends the Numerator", .fractionBreakingCharacters, settings)
                text("Not Inside", .fractionExcludedEnvironments, settings)
            }
        } header: {
            Text("Fractions")
        } footer: {
            Text("Typing / after a term, as in x/, writes \\frac{x}{} with the cursor in the denominator.").formFooterAlignment()
        }
    }

    private func matrixSection(_ settings: MathSnippetSettings) -> some View {
        Section {
            toggle("Matrix Keys", .hasMatrixShortcuts, settings)
            if settings[.hasMatrixShortcuts] {
                key("Next Cell", .matrixCellKey, settings)
                key("New Row", .matrixNewLineKey, settings)
                key("Leave the Matrix", .matrixExitKey, settings)
                text("Environments", .matrixEnvironments, settings)
                text("Commands", .matrixMacros, settings)
            }
        } header: {
            Text("Matrices")
        } footer: {
            Text("In a matrix or an aligned environment, Tab writes & and Return starts a row.").formFooterAlignment()
        }
    }

    private func bracketSection(_ settings: MathSnippetSettings) -> some View {
        Section {
            toggle("Tab Leaves Brackets", .tabsOut, settings)
            if settings[.tabsOut] {
                key("Key", .taboutKey, settings)
                text("Closing Symbols", .taboutClosingSymbols, settings)
                toggle("Leave the Formula Only at Its End", .tabsOutOnlyAtEnd, settings)
            }
            toggle("Enlarge Brackets", .enlargesBrackets, settings)
            if settings[.enlargesBrackets] {
                text("Around", .enlargingCommands, settings)
                toggle("Space Inside", .spacesEnlargedBrackets, settings)
            }
            toggle("Color Pairs in a Formula", .colorsBrackets, settings)
            toggle("Highlight the Pair at the Cursor", .highlightsBrackets, settings)
        } header: {
            Text("Brackets")
        } footer: {
            Text("Brackets around a sum or a fraction become \\left( and \\right) when the snippet expands.").formFooterAlignment()
        }
    }

    private func previewSection(_ settings: MathSnippetSettings) -> some View {
        Section {
            toggle("Show the Formula While Typing", .showsPreview, settings)
            if settings[.showsPreview] {
                toggle("Above the Line", .showsPreviewAbove, settings)
                toggle("Highlight the Group at the Cursor", .highlightsBracketsInPreview, settings)
                text("Cursor", .previewCursor, settings)
            }
        } header: {
            Text("Preview")
        } footer: {
            Text("The formula at the cursor, typeset beside its lines. Cursor is what marks your place in it: a character or LaTeX.").formFooterAlignment()
        }
    }

    private func advancedSection(_ settings: MathSnippetSettings) -> some View {
        Section("Advanced") {
            toggle("Delete Both $ of an Empty Formula", .deletesEmptyMath, settings)
            toggle("Trim Spaces at the End in Inline Math", .trimsInlineMath, settings)
            text("Characters Between Words", .wordDelimiters, settings)
            text("Code Blocks That Count as Math", .mathCodeLanguages, settings)
            text("Commands That Hold Text", .textMacros, settings)
        }
    }

    // MARK: Rows

    private func toggle(_ title: String, _ name: MathSnippetSettings.Switch, _ settings: MathSnippetSettings) -> some View {
        Toggle(title, isOn: Binding(get: { settings[name] }, set: { isOn in Task { await library.change { settings in settings[name] = isOn } } }))
    }

    private func text(_ title: String, _ field: MathSnippetSettings.Field, _ settings: MathSnippetSettings) -> some View {
        MathSnippetSettingField(title: title, savedText: settings[field], defaultText: settings.defaultText(of: field)) { text in
            Task { await library.change { settings in settings[field] = text } }
        }
    }

    private func key(_ title: String, _ field: MathSnippetSettings.Field, _ settings: MathSnippetSettings) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            text(title, field, settings)
            if MathSnippetKey(written: settings[field])?.isAvailable != true {
                Text("Graphite cannot use this key.").font(.caption).foregroundStyle(.red)
            }
        }
    }
}

/// A text of the settings, written when Return is pressed or the field is left, not at every letter.
private struct MathSnippetSettingField: View {
    let title: String
    let savedText: String
    let defaultText: String
    let save: (String) -> Void
    @State private var draft = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        LabeledContent(title) {
            TextField(title, text: $draft, prompt: Text(defaultText.isEmpty ? "None" : defaultText))
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .literalTextEntry()
                .focused($isFocused)
                .onSubmit(saveDraft)
        }
        .onAppear { draft = savedText }
        .onChange(of: savedText) { draft = savedText }
        .onChange(of: isFocused) { if !isFocused { saveDraft() } }
        .onDisappear(perform: saveDraft)
        .contextMenu {
            Button("Restore Default", systemImage: "arrow.counterclockwise") { save(defaultText) }.disabled(savedText == defaultText)
        }
    }

    private func saveDraft() {
        if draft != savedText { save(draft) }
    }
}

/// The snippets or the variables as LaTeX Suite writes them, to edit as text.
struct MathSnippetTextSheet: View {
    enum Kind: Identifiable {
        case snippets, variables
        var id: Self { self }
        var title: String { self == .snippets ? "Snippets" : "Snippet Variables" }
        var field: MathSnippetSettings.Field { self == .snippets ? .snippets : .snippetVariables }
    }

    let kind: Kind
    let library: MathSnippetLibrary
    @Environment(\.dismiss) private var dismiss
    @State private var editing = BaseSourceTextEditing()
    @State private var problem: String?
    @State private var isSaving = false
    @State private var asksToRestore = false

    private var savedText: String { library.contents?.files.settings[kind.field] ?? "" }
    private var defaultText: String { library.contents?.files.settings.defaultText(of: kind.field) ?? "" }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let problem {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                }
                TextEditor(text: $editing.text)
                    .font(.callout.monospaced())
                    .literalTextEditorEntry()
                    .padding(.horizontal, 12)
            }
            .navigationTitle(kind.title)
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .automatic) {
                    Button("Restore Default…", systemImage: "arrow.counterclockwise") { asksToRestore = true }.disabled(editing.text == defaultText)
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: save).fontWeight(.semibold).disabled(isSaving) }
            }
        }
        .frame(minWidth: SettingsDevice.current == .mac ? 620 : nil, minHeight: SettingsDevice.current == .mac ? 480 : nil)
        .interactiveDismissDisabled(editing.hasChanges)
        .onAppear { editing = BaseSourceTextEditing(openedText: savedText) }
        .onChange(of: savedText) { editing.follow(savedText) }
        .confirmationDialog("Replace these with LaTeX Suite's own?", isPresented: $asksToRestore, titleVisibility: .visible) {
            Button("Restore Default", role: .destructive) { editing.text = defaultText }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Nothing is saved until you choose Done.")
        }
    }

    /// The keyboard's smart quotes would end no string: a text that had none gets straight ones back.
    private func withStraightQuotes(_ text: String) -> String {
        let straightQuotes = ["\u{201C}": "\"", "\u{201D}": "\"", "\u{2018}": "'", "\u{2019}": "'"]
        guard !straightQuotes.keys.contains(where: savedText.contains) else { return text }
        return straightQuotes.reduce(text) { result, quote in result.replacingOccurrences(of: quote.key, with: quote.value) }
    }

    /// The sheet stays open, with what was typed, until that is saved, and tells once when Obsidian or another device
    /// changed the text meanwhile.
    private func save() {
        guard editing.hasChanges else { return dismiss() }
        isSaving = true
        Task {
            await library.readNow()
            editing.text = withStraightQuotes(editing.text)
            switch editing.finish(currentText: savedText) {
            case .nothingToSave: problem = nil
            case .changedElsewhere:
                problem = "This text changed elsewhere while you were editing it. Done again replaces it with your text; Cancel keeps the change."
            case .save(let newText): problem = await library.change { settings in settings[kind.field] = newText }
            }
            isSaving = false
            if problem == nil { dismiss() }
        }
    }
}

extension MathSnippetProblem {
    /// Why it was left out, in a sentence for Settings.
    var explanation: String {
        switch reason {
        case .noList: "No list of snippets was found in this text."
        case .unreadable: "The text here could not be read."
        case .missingField(let field): "It has no \(field), or one that cannot be read."
        case .regularExpression(let pattern): "Its regular expression cannot be used: \(pattern)"
        case .triggerIsCode: "Its trigger is made by code, which Graphite does not run."
        case .needsObsidianEditor(let field): "It uses \(field), which works only in Obsidian's editor."
        case .keyNotAvailable(let key): "Graphite cannot use its key, \(key)."
        case .visualTriggerTooLong: "A snippet for selected text has a trigger of one character."
        case .functionFailed(let message): "Its function failed: \(message)"
        case .functionTookTooLong: "Its function took too long."
        case .fileNotFound: "No snippets were found at this place in the vault."
        }
    }
}
