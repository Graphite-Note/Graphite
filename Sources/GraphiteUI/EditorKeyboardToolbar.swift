/**
 * File: EditorKeyboardToolbar.swift
 * ---------------------------------
 * Layer: UI
 * Description: The row of formatting, insert and editing buttons above the keyboard while a note is written, and
 *              the camera used to photograph a page or the board into a note.
 *
 * Authors: Bahey Shalash
 * Version: 0.19
 * Date: 01/12/2026
 */

import SwiftUI
import GraphiteCore

/// Commands the editor's toolbar, menus, and keyboard shortcuts run on the note.
enum EditorCommand {
    case undo, redo
    case heading(Int)
    /// Wraps the selection or word in the markers, or removes them.
    case wrap(opening: String, closing: String)
    case bulletList, numberedList, task
    case indent, outdent
    case moveLinesUp, moveLinesDown
    /// Shift-Return: a line break that starts no new list item (`MarkdownEditing.breakingLineWithinItem`).
    case lineBreakInItem
    case insertWikilink, insertTag, insertMarkdownLink
    /// A table of two columns on lines of its own below the selection, its first cell selected.
    case insertTable
    case attach, draw
    case find, findAndReplace
    case dismissKeyboard
    /// Follows the link at the cursor: here, in a new tab, or on the other side.
    case followLink(TabPlacement)

    static let bold = EditorCommand.wrap(opening: "**", closing: "**")
    static let italic = EditorCommand.wrap(opening: "*", closing: "*")
    static let strikethrough = EditorCommand.wrap(opening: "~~", closing: "~~")
    static let highlight = EditorCommand.wrap(opening: "==", closing: "==")
    static let code = EditorCommand.wrap(opening: "`", closing: "`")
    static let math = EditorCommand.wrap(opening: "$", closing: "$")
    /// Obsidian's comment, hidden in reading view.
    static let comment = EditorCommand.wrap(opening: "%%", closing: "%%")
}

/// Actions only the surrounding pane can take for the editor.
struct EditorActions {
    var attach: (() -> Void)?
    var choosePhoto: (() -> Void)?
    /// Nil where the device has no camera.
    var takePhoto: (() -> Void)?
    /// Scans paper pages into a PDF attachment. Nil where the device cannot scan documents.
    var scanDocument: (() -> Void)?
    /// Creates a notebook (a PDF) from the note, embedded or linked at the cursor.
    var newNotebook: (() -> Void)?
    var draw: (() -> Void)?
    /// Starts a drawing when Apple Pencil is double-tapped; nil where the note's side is not
    /// focused or the setting is off.
    var drawOnPencilDoubleTap: (() -> Void)?
    /// Changes the vault's font size by pinching (Control-scrolling on a Mac); nil when
    /// Settings › Appearance › Font › Quick Font Size Adjustment is off.
    var quickFontSize: QuickFontSizeAdjustment?
    /// Saves pasted or dropped data as an attachment and embeds it at the range.
    var insertAttachment: ((_ data: Data, _ stem: String, _ fileExtension: String, _ range: NSRange) -> Void)?
    /// Inserts a link to a vault file dragged from the sidebar.
    var insertLinkToVaultFile: ((VaultPath, NSRange) -> Void)?
    /// Called when the note starts taking typing, so its side of the split is focused.
    var beginEditing: (() -> Void)?
    /// Follows a link in a new tab (⌘-tap) or on the other side of the split (⌥⌘-tap).
    var followLinkElsewhere: ((_ target: String, _ isWiki: Bool, _ placement: TabPlacement) -> Void)?
    /// Tells community plugins the note changed or the cursor moved, as Obsidian's editor
    /// does; returns the change's revision when plugins suggest as the person types, so the
    /// suggestions list can ask for theirs. Nil while no plugin listens.
    var pluginEditorDidChange: (() -> Int?)?
    /// Offers a paste (its text and HTML) to community plugins that listen; true when one took
    /// it over. Nil while no plugin listens.
    var pluginPaste: ((_ text: String?, _ html: String?) async -> Bool)?
    /// Offers a drop (the files' names and types, or text) to plugins that listen.
    var pluginDrop: ((_ files: [(name: String, type: String)], _ text: String?) async -> Bool)?
    /// The entries a `/` lists in the note; nil while Slash Commands is off. The editor keeps
    /// it with the other actions, and the note's suggestions hold it weakly: its entries act
    /// through the pane, which holds the note.
    var slashCommands: SlashCommandSource?
    #if canImport(UIKit)
    /// Community plugins' items for the editor's menu at the cursor; nil while no plugin adds any.
    var pluginEditMenuElement: (() -> UIMenuElement)?
    #elseif canImport(AppKit)
    /// Community plugins' items for the editor's context menu at the cursor, which the Mac
    /// asks for before it opens the menu; nil while no plugin adds any.
    var pluginContextMenuItems: (() async -> [NSMenuItem])?
    #endif
}

extension MarkdownEditing {
    /// The edit a text command makes, or nil for commands that do not change text by themselves.
    /// A menu command uses the cursor the note last had, which can lie past the end after
    /// the text shrank with no editor on screen (a property removed in reading view), so it
    /// is kept inside the text first. `tabSize` is how many spaces one level is when the vault
    /// indents with tabs, for lines indented with spaces.
    static func edit(for command: EditorCommand, in text: NSString, selection unclampedSelection: NSRange, indentUnit: String, tabSize: Int = 4) -> MarkdownTextEdit? {
        let location = min(max(unclampedSelection.location, 0), text.length)
        let selection = NSRange(location: location, length: min(max(unclampedSelection.length, 0), text.length - location))
        switch command {
        case .heading(let level): return settingHeading(level: level, in: text, selection: selection)
        case .wrap(let opening, let closing): return togglingWrap(opening, closingMarker: closing, in: text, selection: selection)
        case .bulletList: return togglingList(numbered: false, in: text, selection: selection)
        case .numberedList: return togglingList(numbered: true, in: text, selection: selection)
        case .task: return togglingTask(in: text, selection: selection)
        case .indent: return indenting(in: text, selection: selection, indentUnit: indentUnit, tabSize: tabSize)
        case .outdent: return outdenting(in: text, selection: selection, indentUnit: indentUnit, tabSize: tabSize)
        case .moveLinesUp: return movingLines(up: true, in: text, selection: selection)
        case .moveLinesDown: return movingLines(up: false, in: text, selection: selection)
        case .lineBreakInItem: return breakingLineWithinItem(in: text, selection: selection)
        case .insertWikilink:
            // Typed `[[`, so link suggestions open for the text that follows.
            let selected = text.substring(with: selection)
            return MarkdownTextEdit(range: selection, replacement: "[[" + selected + "]]",
                                    selectionAfter: NSRange(location: selection.location + 2 + selected.utf16.count, length: 0))
        case .insertTag:
            // The whole character before the cursor decides: an emoji is two UTF-16 units,
            // and `🙂#tag` is not a tag. Selected words become the tag's name.
            let previousCharacter = selection.location > 0 ? text.substring(with: text.rangeOfComposedCharacterSequence(at: selection.location - 1)) : ""
            let needsSpace = previousCharacter.unicodeScalars.first.map { scalar in !CharacterSet.whitespacesAndNewlines.contains(scalar) } ?? false
            let insertion = (needsSpace ? " " : "") + "#" + text.substring(with: selection)
            return MarkdownTextEdit(range: selection, replacement: insertion, selectionAfter: NSRange(location: selection.location + insertion.utf16.count, length: 0))
        case .insertMarkdownLink:
            let selected = text.substring(with: selection)
            let link = "[" + selected + "]()"
            // The cursor goes where the next thing to type is: the label, or the address.
            let cursor = selected.isEmpty ? selection.location + 1 : selection.location + link.utf16.count - 1
            return MarkdownTextEdit(range: selection, replacement: link, selectionAfter: NSRange(location: cursor, length: 0))
        case .insertTable:
            return MarkdownSession.menuBlockEdit(EditorContextMenuContent.tableBlock, in: text, after: NSMaxRange(selection))
        case .undo, .redo, .attach, .draw, .find, .findAndReplace, .dismissKeyboard, .followLink:
            return nil
        }
    }
}

#if canImport(UIKit)
import UIKit

/// The row of buttons above the keyboard, like Obsidian mobile's editing toolbar. It
/// scrolls sideways when it is wider than the screen, except for Find and Hide Keyboard,
/// which stand at its trailing end outside the scrolling row: the buttons a person reaches
/// for to leave the keyboard are never off the screen.
final class EditorKeyboardToolbar: UIInputView, UIScrollViewDelegate {
    private let run: (EditorCommand) -> Void
    private let scrollView = UIScrollView()
    /// Holds the scrolling row, so a fade can mask its trailing edge: a mask on the scroll view
    /// itself would scroll away with the buttons.
    private let scrollContainer = UIView()
    private let trailingFade = CAGradientLayer()
    /// The hairline along the top's height: one pixel of the screen the row is shown on, set
    /// once the row is in a window.
    private var topSeparatorHeight: NSLayoutConstraint?
    /// How wide the trailing fade is, the hint that more buttons wait beyond the edge.
    private static let trailingFadeWidth: CGFloat = 28
    private let stackView = UIStackView()
    /// Find and Hide Keyboard, kept in view beside the scrolling row.
    private let pinnedStackView = UIStackView()
    /// The phone's Add menu, kept in view before the scrolling row (`NoteAddMenu`); nil on an iPad,
    /// which keeps its paperclip menu in the row.
    private var addButton: UIButton?
    /// The light tap of a table inserted from the Add menu.
    private lazy var hapticPlayer = HapticPlayer(view: self, currentSeconds: { MarkdownTextView.currentUptime })
    static let height: CGFloat = 48
    /// Which of the pane's actions the buttons were built for.
    private var builtActions: AvailableActions
    /// Undo, Redo and the separator after them, on a phone; empty on an iPad.
    private var undoAndRedoViews: [UIView] = []
    /// The kind of device the row is laid out for, the one it runs on outside tests.
    private let idiom: UIUserInterfaceIdiom
    /// A phone's row is set closer, so Undo, Redo, Heading, Bold, Italic and the link fit its first screen beside Find and
    /// Hide Keyboard (393 points upright): at the iPad's spacing the link was cut off by the edge (HUNT-144). The buttons
    /// stay 44 points high and at least 42 wide.
    private var rowSpacing: (betweenButtons: CGFloat, aroundSeparator: CGFloat, buttonInset: CGFloat) {
        idiom == .phone ? (0, 4, 8) : (2, 8, 10)
    }

    /// The pane's optional actions that add buttons; a change rebuilds the row, so no
    /// button stays for a feature that was turned off.
    private struct AvailableActions: Equatable {
        let canAttach: Bool
        let canChoosePhoto: Bool
        let canTakePhoto: Bool
        let canScanDocument: Bool
        let canDraw: Bool

        init(_ actions: EditorActions) {
            canAttach = actions.attach != nil
            canChoosePhoto = actions.choosePhoto != nil
            canTakePhoto = actions.takePhoto != nil
            canScanDocument = actions.scanDocument != nil
            canDraw = actions.draw != nil
        }
    }

    init(actions: EditorActions, idiom: UIUserInterfaceIdiom = UIDevice.current.userInterfaceIdiom, run: @escaping (EditorCommand) -> Void) {
        self.run = run
        self.idiom = idiom
        builtActions = AvailableActions(actions)
        super.init(frame: CGRect(x: 0, y: 0, width: 0, height: Self.height), inputViewStyle: .keyboard)
        allowsSelfSizing = true
        autoresizingMask = .flexibleWidth
        addBackground()
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        stackView.axis = .horizontal
        stackView.spacing = rowSpacing.betweenButtons
        stackView.alignment = .center
        stackView.translatesAutoresizingMaskIntoConstraints = false
        pinnedStackView.axis = .horizontal
        pinnedStackView.spacing = rowSpacing.betweenButtons
        pinnedStackView.alignment = .center
        pinnedStackView.translatesAutoresizingMaskIntoConstraints = false
        scrollContainer.translatesAutoresizingMaskIntoConstraints = false
        scrollContainer.addSubview(scrollView)
        addSubview(scrollContainer)
        addSubview(pinnedStackView)
        scrollView.addSubview(stackView)
        if idiom == .phone {
            let addButton = makeAddButton(actions: actions, run: run) { [weak self] in self?.playInsertionHaptic() }
            addSubview(addButton)
            self.addButton = addButton
        }
        configureTrailingFade()
        activateLayout()
        buildButtons(actions: actions)
        buildPinnedButtons()
        registerForTraitChanges([UITraitHorizontalSizeClass.self]) { (toolbar: EditorKeyboardToolbar, _) in
            toolbar.updateUndoAndRedoVisibility()
        }
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        // The row's width is known once the scroll view has laid out its content, which can
        // otherwise come after this pass and leave the row without its fade until it scrolls.
        scrollView.layoutIfNeeded()
        updateTrailingFade()
    }

    private func activateLayout() {
        if let addButton {
            NSLayoutConstraint.activate([
                addButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
                addButton.centerYAnchor.constraint(equalTo: centerYAnchor),
                scrollContainer.leadingAnchor.constraint(equalTo: addButton.trailingAnchor),
            ])
        } else {
            scrollContainer.leadingAnchor.constraint(equalTo: leadingAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            scrollContainer.trailingAnchor.constraint(equalTo: pinnedStackView.leadingAnchor, constant: -8),
            pinnedStackView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            pinnedStackView.centerYAnchor.constraint(equalTo: centerYAnchor),
            scrollContainer.topAnchor.constraint(equalTo: topAnchor),
            scrollContainer.bottomAnchor.constraint(equalTo: bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: scrollContainer.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: scrollContainer.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: scrollContainer.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: scrollContainer.bottomAnchor),
            stackView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 8),
            stackView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -8),
            stackView.centerYAnchor.constraint(equalTo: scrollView.frameLayoutGuide.centerYAnchor),
            heightAnchor.constraint(equalToConstant: Self.height),
        ])
    }

    private func configureTrailingFade() {
        scrollView.delegate = self
        trailingFade.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        trailingFade.startPoint = CGPoint(x: 0, y: 0.5)
        trailingFade.endPoint = CGPoint(x: 1, y: 0.5)
    }

    /// Fades the row's trailing edge while buttons wait beyond it, so a row that scrolls shows that it does.
    private func updateTrailingFade() {
        let hiddenWidth = scrollView.contentSize.width - scrollView.bounds.width - scrollView.contentOffset.x
        guard hiddenWidth > 1, scrollContainer.bounds.width > Self.trailingFadeWidth else { scrollContainer.layer.mask = nil; return }
        trailingFade.frame = scrollContainer.bounds
        let fadeStart = 1 - Self.trailingFadeWidth / scrollContainer.bounds.width
        trailingFade.locations = [0, NSNumber(value: fadeStart), 1]
        scrollContainer.layer.mask = trailingFade
    }

    /// A bar material behind the buttons, with a hairline along its top.
    private func addBackground() {
        // The keyboard style draws no background of its own here, so the sidebar would
        // show through; a bar material sits behind the buttons.
        let background = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
        background.translatesAutoresizingMaskIntoConstraints = false
        addSubview(background)
        let topSeparator = UIView()
        topSeparator.backgroundColor = .separator
        topSeparator.translatesAutoresizingMaskIntoConstraints = false
        addSubview(topSeparator)
        let topSeparatorHeight = topSeparator.heightAnchor.constraint(equalToConstant: 1)
        self.topSeparatorHeight = topSeparatorHeight
        NSLayoutConstraint.activate([
            background.leadingAnchor.constraint(equalTo: leadingAnchor), background.trailingAnchor.constraint(equalTo: trailingAnchor),
            background.topAnchor.constraint(equalTo: topAnchor), background.bottomAnchor.constraint(equalTo: bottomAnchor),
            topSeparator.leadingAnchor.constraint(equalTo: leadingAnchor), topSeparator.trailingAnchor.constraint(equalTo: trailingAnchor),
            topSeparator.topAnchor.constraint(equalTo: topAnchor), topSeparatorHeight,
        ])
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let screen = window?.windowScene?.screen { topSeparatorHeight?.constant = 1 / screen.scale }
    }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: Self.height) }

    /// Shows the buttons the pane's current actions allow, as when Drawings is turned off
    /// or on in Settings while the note stays open.
    func update(actions: EditorActions) {
        let availableActions = AvailableActions(actions)
        guard availableActions != builtActions else { return }
        builtActions = availableActions
        addButton?.menu = Self.addMenu(actions: actions, run: run) { [weak self] in self?.playInsertionHaptic() }
        for arrangedView in stackView.arrangedSubviews {
            stackView.removeArrangedSubview(arrangedView)
            arrangedView.removeFromSuperview()
        }
        buildButtons(actions: actions)
    }

    private func buildButtons(actions: EditorActions) {
        // The iPad keyboard's shortcut bar and the note's toolbar already offer Undo and
        // Redo; a third pair would crowd the formatting buttons. The iPhone keyboard has none,
        // and the note's toolbar shows them only in a regular width, as on iPhone Duo's inner
        // display (`updateUndoAndRedoVisibility`).
        undoAndRedoViews = []
        if idiom != .pad {
            let firstIndex = stackView.arrangedSubviews.count
            add("Undo", "arrow.uturn.backward", .undo)
            add("Redo", "arrow.uturn.forward", .redo)
            addSeparator()
            undoAndRedoViews = Array(stackView.arrangedSubviews[firstIndex...])
            updateUndoAndRedoVisibility()
        }
        addHeadingMenu()
        add("Bold", "bold", .bold)
        add("Italic", "italic", .italic)
        // A phone shows six buttons before the row scrolls, the link the last of them: the links
        // and lists a note is written with come before the rarer marks.
        let putsLinksAndListsFirst = idiom == .phone
        if putsLinksAndListsFirst { addLinksAndLists() }
        add("Strikethrough", "strikethrough", .strikethrough)
        add("Highlight", "highlighter", .highlight)
        add("Code", "chevron.left.forwardslash.chevron.right", .code)
        add("Inline math", "function", .math)
        addSeparator()
        if !putsLinksAndListsFirst { addLinksAndLists() }
        add("Outdent", "decrease.indent", .outdent)
        add("Indent", "increase.indent", .indent)
        add("Move line up", "arrow.up", .moveLinesUp)
        add("Move line down", "arrow.down", .moveLinesDown)
        // A phone attaches and draws from its Add menu, at the row's leading end.
        guard idiom != .phone else { return }
        if actions.attach != nil || actions.draw != nil { addSeparator() }
        if actions.attach != nil { addAttachMenu(actions: actions) }
        if actions.draw != nil { add("Draw", "pencil.tip.crop.circle.badge.plus", .draw) }
    }

    private func playInsertionHaptic() {
        guard let addButton else { return }
        hapticPlayer.play(.commit, at: CGPoint(x: addButton.frame.midX, y: addButton.frame.midY))
    }

    /// Links, the tag button and the lists, each group after a separator.
    private func addLinksAndLists() {
        add("Link to note", "link", .insertWikilink)
        add("Tag", "number", .insertTag)
        addSeparator()
        add("Bulleted list", "list.bullet", .bulletList)
        add("Numbered list", "list.number", .numberedList)
        add("Task", "checklist", .task)
        addSeparator()
    }

    /// Find and Hide Keyboard, after a separator, at the trailing end.
    private func buildPinnedButtons() {
        let separator = UIView()
        separator.backgroundColor = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([separator.widthAnchor.constraint(equalToConstant: 1), separator.heightAnchor.constraint(equalToConstant: 22)])
        pinnedStackView.addArrangedSubview(separator)
        pinnedStackView.setCustomSpacing(rowSpacing.aroundSeparator, after: separator)
        add("Find in note", "magnifyingglass", .find, to: pinnedStackView)
        add("Hide keyboard", "keyboard.chevron.compact.down", .dismissKeyboard, to: pinnedStackView)
    }

    /// A phone's Undo and Redo show while the note's toolbar has none: in a compact width.
    private func updateUndoAndRedoVisibility() {
        let isShown = traitCollection.horizontalSizeClass != .regular
        for view in undoAndRedoViews { view.isHidden = !isShown }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { updateTrailingFade() }

    private func makeButton(_ title: String, _ systemImage: String) -> UIButton {
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: systemImage, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .regular))
        // Muted, as Obsidian mobile's editing toolbar: the text being written stays the
        // strongest thing on screen.
        configuration.baseForegroundColor = .secondaryLabel
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: rowSpacing.buttonInset, bottom: 8, trailing: rowSpacing.buttonInset)
        let button = UIButton(configuration: configuration)
        button.accessibilityLabel = title
        button.toolTip = title
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 42).isActive = true
        // 44 points to touch, as the rest of the interface.
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        return button
    }

    private func add(_ title: String, _ systemImage: String, _ command: EditorCommand, to row: UIStackView? = nil) {
        let button = makeButton(title, systemImage)
        button.addAction(UIAction { [weak self] _ in self?.run(command) }, for: .touchUpInside)
        (row ?? stackView).addArrangedSubview(button)
    }

    /// Files, Photos, and the camera, as Obsidian mobile's attach button offers them.
    private func addAttachMenu(actions: EditorActions) {
        let button = makeButton("Attach", "paperclip")
        var items: [UIMenuElement] = []
        if let takePhoto = actions.takePhoto { items.append(UIAction(title: "Take Photo", image: UIImage(systemName: "camera")) { _ in takePhoto() }) }
        if let scanDocument = actions.scanDocument {
            items.append(UIAction(title: "Scan Document", image: UIImage(systemName: "doc.viewfinder")) { _ in scanDocument() })
        }
        if let choosePhoto = actions.choosePhoto { items.append(UIAction(title: "Photo Library", image: UIImage(systemName: "photo.on.rectangle")) { _ in choosePhoto() }) }
        if let attach = actions.attach { items.append(UIAction(title: "Choose File", image: UIImage(systemName: "folder")) { _ in attach() }) }
        if let newNotebook = actions.newNotebook {
            items.append(UIAction(title: "New Notebook", image: UIImage(systemName: "book.closed")) { _ in newNotebook() })
        }
        button.menu = UIMenu(title: "Attach", children: items)
        button.showsMenuAsPrimaryAction = true
        stackView.addArrangedSubview(button)
    }

    private func addHeadingMenu() {
        let button = makeButton("Heading", "textformat.size")
        button.menu = UIMenu(title: "Heading", children: (1...6).map { level in
            UIAction(title: "Heading \(level)") { [weak self] _ in self?.run(.heading(level)) }
        })
        button.showsMenuAsPrimaryAction = true
        stackView.addArrangedSubview(button)
    }

    private func addSeparator() {
        let separator = UIView()
        separator.backgroundColor = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([separator.widthAnchor.constraint(equalToConstant: 1), separator.heightAnchor.constraint(equalToConstant: 22)])
        stackView.addArrangedSubview(separator)
        stackView.setCustomSpacing(rowSpacing.aroundSeparator, after: stackView.arrangedSubviews[max(stackView.arrangedSubviews.count - 2, 0)])
        stackView.setCustomSpacing(rowSpacing.aroundSeparator, after: separator)
    }
}
#endif

#if canImport(UIKit)
/// The system camera, for a photo of the board or a page, saved as a JPEG attachment.
struct CameraCapture: UIViewControllerRepresentable {
    let capture: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    /// "Photo 2026-09-23 22.18.05", like Graphite's drawing names.
    static func photoStem(at date: Date = .now) -> String {
        "Photo" + AttachmentResolver().drawingFileStem(createdAt: date).dropFirst("Drawing".count)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraCapture
        init(parent: CameraCapture) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.capture(image) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
#endif
