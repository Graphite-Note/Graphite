/**
 * File: FurtherShortcutCommands.swift
 * -----------------------------------
 * Layer: UI
 * Description: The iPad's menu items for the second and later shortcuts `hotkeys.json` gives a command: an item of the menu
 *              bar answers one shortcut, and on the iPad only an item, or the text view, answers any. And, on every platform,
 *              the buttons that answer those of the canvas's own commands.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

import SwiftUI
import GraphiteCore

/// One command under a shortcut its own menu item does not hold.
struct FurtherShortcut: Identifiable {
    let command: PaletteCommand
    let combination: KeyCombination

    var id: String { command.id + "|" + combination.symbols }

    /// The command's shortcuts after the one its own menu item holds. None for the editor's commands, whose text view answers
    /// every shortcut itself, for a key that types, and for one another command uses too: UIKit refuses the menu it is in.
    static func combinations(of commandIdentifier: String, in table: KeyboardShortcutTable) -> [KeyCombination] {
        let assigned = table.combinations(for: commandIdentifier)
        guard assigned.count > 1, GraphiteCommand(rawValue: commandIdentifier)?.editorCommand == nil,
              let menuCombination = assigned.first(where: { combination in combination.keyboardShortcut != nil }) else { return [] }
        return combinations(of: commandIdentifier, besides: menuCombination, in: table)
    }

    /// The command's shortcuts other than `heldCombination`, when something else answers one: each once, without those that
    /// type and those another command uses too.
    static func combinations(of commandIdentifier: String, besides heldCombination: KeyCombination?, in table: KeyboardShortcutTable) -> [KeyCombination] {
        var seenCombinations = Set([heldCombination].compactMap { combination in combination })
        return table.combinations(for: commandIdentifier).filter { combination in
            combination.keyboardShortcut != nil && combination.isRecordable && table.commandIdentifiers(using: combination) == [commandIdentifier]
                && seenCombinations.insert(combination).inserted
        }
    }

    /// Whether the vault gives any command further shortcuts, asked before the commands are listed.
    static func isAnyAssigned(in table: KeyboardShortcutTable) -> Bool {
        table.commands.contains { command in !combinations(of: command.identifier, in: table).isEmpty }
    }

    /// The further shortcuts of `commands`, in their order, each combination once: a command listed twice would claim its keys twice.
    static func all(of commands: [PaletteCommand], in table: KeyboardShortcutTable) -> [FurtherShortcut] {
        var seenCombinations: Set<KeyCombination> = []
        return commands.flatMap { command in
            (command.shortcutCommandIdentifier.map { identifier in combinations(of: identifier, in: table) } ?? [])
                .filter { combination in seenCombinations.insert(combination).inserted }
                .map { combination in FurtherShortcut(command: command, combination: combination) }
        }
    }
}

extension VaultKeyboardShortcuts {
    /// The shortcuts of a canvas's own command that its button or menu item does not answer; none while one is recorded.
    func furtherCanvasShortcuts(for command: GraphiteCommand, pluginCommands: [CommunityPluginCommand]) -> [KeyCombination] {
        guard recordingCommandIdentifier == nil else { return [] }
        let table = table(pluginCommands: pluginCommands)
        // The canvas's Select All is an item of its More menu, which answers no shortcut while it is closed: neither the Mac's
        // toolbar menu nor the iPad's overflow menu (measured with hardware keys). On the Mac, Edit › Select All holds ⌘A; on
        // the iPad nothing does, and a text field being typed in still takes ⌘A before a button's shortcut.
        if command == .canvasSelectAll {
            #if os(macOS)
            let menuBarCombination: KeyCombination? = KeyCombination(.command, .character("A"))
            #else
            let menuBarCombination: KeyCombination? = nil
            #endif
            return FurtherShortcut.combinations(of: command.identifier, besides: menuBarCombination, in: table)
        }
        return FurtherShortcut.combinations(of: command.identifier, in: table)
    }
}

/// Answers further shortcuts of a command while it is in the window: a button holds one. Nothing is drawn, touched, reached
/// with Tab or read by VoiceOver, as the command has a button or an item of its own.
struct FurtherShortcutButtons: View {
    let title: LocalizedStringKey
    let combinations: [KeyCombination]
    let action: () -> Void

    var body: some View {
        ForEach(combinations, id: \.self) { combination in
            Button(title, action: action)
                .keyboardShortcut(combination.keyboardShortcut)
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .focusable(false)
        }
    }
}

#if os(iOS)
/// View › More Shortcuts, there only while the vault has such shortcuts, beside View › Commands with Shortcuts.
public struct FurtherShortcutCommands: Commands {
    @FocusedValue(\.workspaceMenuActions) private var actions
    @FocusedValue(\.notePDFExport) private var notePDFExport
    @FocusedValue(\.notePresentation) private var notePresentation

    public init() {}

    public var body: some Commands {
        CommandGroup(after: .sidebar) {
            if let actions, actions.workspace.store != nil {
                let shortcutItems = furtherShortcuts(for: actions)
                if !shortcutItems.isEmpty {
                    Menu("More Shortcuts") {
                        ForEach(shortcutItems) { furtherShortcut in
                            Button(furtherShortcut.command.title) { actions.window.actOnTabs { furtherShortcut.command.run() } }
                                .keyboardShortcut(furtherShortcut.combination.keyboardShortcut)
                        }
                    }
                }
            }
        }
    }

    private func furtherShortcuts(for actions: WorkspaceMenuActions) -> [FurtherShortcut] {
        let workspace = actions.workspace, shortcuts = workspace.keyboardShortcuts
        // While a shortcut is recorded the menu bar gives up its own, so the keys reach the recorder.
        guard shortcuts.recordingCommandIdentifier == nil else { return [] }
        let table = shortcuts.table(pluginCommands: workspace.communityPlugins.commands)
        guard FurtherShortcut.isAnyAssigned(in: table) else { return [] }
        let hasNoteInFront = workspace.noteInFront != nil
        let commands = WorkspaceCommandList.commands(for: workspace, window: actions.window)
            + NotePDFPaletteCommands<EmptyView>.commands(hasNoteInFront: hasNoteInFront, export: notePDFExport, shortcuts: shortcuts)
            + NotePresentationPaletteCommand.commands(hasNoteInFront: hasNoteInFront, action: notePresentation, shortcuts: shortcuts)
            + menuBarOnlyCommands(for: actions)
        return FurtherShortcut.all(of: commands, in: table)
    }

    /// The menu bar's commands the command palette does not list.
    private func menuBarOnlyCommands(for actions: WorkspaceMenuActions) -> [PaletteCommand] {
        let workspace = actions.workspace
        var commands = [PaletteCommand(id: "save", command: .save, systemImage: "square.and.arrow.down", run: actions.save),
                        PaletteCommand(id: "command-palette", command: .commandPalette, systemImage: "command", run: actions.showCommandPalette),
                        PaletteCommand(id: "last-tab", command: .goToLastTab, systemImage: "arrow.right.to.line") {
                            workspace.activateTab(atPosition: Int.max)
                        }]
        commands += (1...8).compactMap { number in
            GraphiteCommand.goToTab(number).map { command in
                PaletteCommand(id: command.identifier, command: command, systemImage: "number") { workspace.activateTab(atPosition: number - 1) }
            }
        }
        // As View's own items, which the iPad has while its setting is on.
        guard workspace.appearance.offersTextSizeKeys else { return commands }
        return commands + [
            PaletteCommand(id: "increase-font-size", command: .increaseFontSize, systemImage: "plus") { workspace.appearance.adjustBaseFontSize(bySteps: 1) },
            PaletteCommand(id: "decrease-font-size", command: .decreaseFontSize, systemImage: "minus") { workspace.appearance.adjustBaseFontSize(bySteps: -1) },
            PaletteCommand(id: "reset-font-size", command: .resetFontSize, systemImage: "textformat.size") { workspace.appearance.resetBaseFontSize() },
        ]
    }
}
#endif
