/**
 * File: FurtherMenuShortcuts.swift
 * --------------------------------
 * Layer: UI
 * Description: A menu item answers one shortcut, and `hotkeys.json` may give a command several, as Obsidian does. On the
 *              Mac a press of a further one is handed on as a press of the shortcut the command's menu item holds. The iPad
 *              has a menu item for each (`FurtherShortcutCommands`).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore

/// A press of a further shortcut of a command, as a press of the shortcut its menu item or button holds.
struct FurtherShortcutPress {
    let keyPress: NSEvent
    /// Whether the menu bar holds the command. The canvas's own commands are buttons of its window, and the menu bar gives
    /// their shortcuts another meaning (⌘A is Edit › Select All).
    let isInMenuBar: Bool
}

extension VaultKeyboardShortcuts {
    /// The press that stands for `event` when it is a further shortcut of a command. Nil for the shortcut the command's menu
    /// item holds, for one that several commands use, and for the editor's commands, whose text view answers every shortcut
    /// itself. Nil too where the menu item's shortcut is also another command's, which could run in its place.
    func furtherShortcutPress(for event: NSEvent, pluginCommands: [CommunityPluginCommand]) -> FurtherShortcutPress? {
        // Typing never gets further than this.
        guard recordingCommandIdentifier == nil,
              !event.heldModifierKeys.isDisjoint(with: [.command, .control, .option]) || event.modifierFlags.contains(.function) else { return nil }
        let table = table(pluginCommands: pluginCommands)
        // The character typed with ⇧ counts only when the press itself is no shortcut, as in the editor.
        let combinations = [KeyCombination(event: event), KeyCombination(characterTypedWithShift: event)].compactMap { combination in combination }
        guard let combination = combinations.first(where: { combination in !table.commandIdentifiers(using: combination).isEmpty }),
              combination.isRecordable, let commandIdentifier = Self.onlyCommand(using: combination, in: table) else { return nil }
        let command = GraphiteCommand(rawValue: commandIdentifier)
        guard command?.editorCommand == nil,
              let menuCombination = table.combinations(for: commandIdentifier).first(where: { candidate in candidate.keyboardShortcut != nil }),
              menuCombination != combination, menuCombination.isRecordable, Self.onlyCommand(using: menuCombination, in: table) != nil,
              let keyPress = menuCombination.keyPress(inPlaceOf: event) else { return nil }
        var isInMenuBar = true
        if case .canvas? = command?.binding { isInMenuBar = false }
        return FurtherShortcutPress(keyPress: keyPress, isInMenuBar: isInMenuBar)
    }

    private static func onlyCommand(using combination: KeyCombination, in table: KeyboardShortcutTable) -> String? {
        let commandIdentifiers = table.commandIdentifiers(using: combination)
        return commandIdentifiers.count == 1 ? commandIdentifiers.first : nil
    }
}

extension KeyCombination {
    /// A code no key has: the text view reads the key from its code, and would run what the key really pressed means to it.
    private static let codeOfNoKey: UInt16 = 0xFF

    /// This combination as a key press at the time and in the window of `event`.
    fileprivate func keyPress(inPlaceOf event: NSEvent) -> NSEvent? {
        guard let character = key.keyEquivalent?.character else { return nil }
        var flags: NSEvent.ModifierFlags = []
        if modifiers.contains(.command) { flags.insert(.command) }
        if modifiers.contains(.option) { flags.insert(.option) }
        if modifiers.contains(.control) { flags.insert(.control) }
        if modifiers.contains(.shift) { flags.insert(.shift) }
        // The character as a menu item holds it, in small letters also with ⇧: AppKit finds no item for a capital.
        return NSEvent.keyEvent(with: .keyDown, location: event.locationInWindow, modifierFlags: flags, timestamp: event.timestamp,
                                windowNumber: event.windowNumber, context: nil, characters: String(character),
                                charactersIgnoringModifiers: String(character), isARepeat: event.isARepeat, keyCode: Self.codeOfNoKey)
    }
}

/// Watches the application's key presses for further shortcuts of the front window's vault.
@MainActor
final class FurtherMenuShortcutMonitor {
    private var monitor: Any?

    /// Starts watching, once; `workspace` is asked at each press, as another window may be in front.
    func start(workspace: @escaping @MainActor () -> WorkspaceModel?) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard let workspace = workspace() else { return event }
            let isTaken = Self.runsFurtherShortcut(event, shortcuts: workspace.keyboardShortcuts, pluginCommands: workspace.communityPlugins.commands,
                                                   window: event.window ?? NSApplication.shared.keyWindow, menuBar: NSApplication.shared.mainMenu)
            return isTaken ? nil : event
        }
    }

    /// Runs the command `event` is a further shortcut of; false when it is none or nothing holds the command now, and the key
    /// then means what it always does. The press that stands for it never goes to the text: ⌥U would type a letter there, and
    /// ⌥⌫ delete a word. A sheet, an alert and an input method that is composing keep all their keys.
    static func runsFurtherShortcut(_ event: NSEvent, shortcuts: VaultKeyboardShortcuts, pluginCommands: [CommunityPluginCommand],
                                    window: NSWindow?, menuBar: NSMenu?) -> Bool {
        guard let press = shortcuts.furtherShortcutPress(for: event, pluginCommands: pluginCommands),
              NSApplication.shared.modalWindow == nil, window?.sheetParent == nil, window?.attachedSheet == nil,
              !InputMethodComposition.isUnderWay(in: window) else { return false }
        // As AppKit asks for any key: the window's own shortcuts come before the menu bar's.
        if window?.performKeyEquivalent(with: event) == true || window?.performKeyEquivalent(with: press.keyPress) == true { return true }
        return press.isInMenuBar && menuBar?.performKeyEquivalent(with: press.keyPress) == true
    }

    isolated deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
    }
}
#endif
