/**
 * File: PictureNameTitle.swift
 * ----------------------------
 * Layer: UI
 * Description: The picture's name at the top of the picture viewer: a menu that copies the name or a link, makes the picture the
 *              cover and turns the name into a field to rename it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import SwiftUI
import GraphiteCore

/// The title of the picture viewer on every device, as a document's title is on iOS: a tap opens the menu of the name, and
/// Rename… puts a field in the name's place.
struct PictureNameTitle: View {
    let name: String
    /// "3 of 7", nil for a picture alone.
    let positionText: String?
    /// Nil shows the name alone.
    let naming: PictureViewerNaming?

    var body: some View {
        if let naming, naming.model.isUnderWay {
            PictureNameField(naming: naming)
        } else if let naming {
            Menu {
                // The whole name, which the title shortens. It also takes the second tap of a double tap, as More's title does.
                Section(name) {
                    ForEach(naming.commands, id: \.self) { command in
                        Button(command.title, systemImage: command.systemImage) { naming.perform(command) }
                    }
                }
            } label: {
                title(showsMenuArrow: true)
            }
            .plainMenuLabel()
            .menuOrder(.fixed)
            .accessibilityHint("Shows what can be done with the name")
        } else {
            title(showsMenuArrow: false).accessibilityElement(children: .combine)
        }
    }

    private func title(showsMenuArrow: Bool) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Text(name).font(.headline).lineLimit(1).truncationMode(.middle)
                if showsMenuArrow {
                    Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(.white.opacity(0.75)).accessibilityHidden(true)
                }
            }
            if let positionText {
                Text(positionText).font(.subheadline).foregroundStyle(.white.opacity(0.75)).monospacedDigit()
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 2)
        .frame(minHeight: GraphiteChrome.minimumTarget)
        .background { PictureViewerBacking(shape: RoundedRectangle(cornerRadius: 12)) }
        .contentShape(Rectangle())
    }
}

/// The name as a field, its extension after it where it cannot be edited, and under it why the name cannot be used.
private struct PictureNameField: View {
    let naming: PictureViewerNaming
    #if os(macOS)
    @State private var textSelection: TextSelection?
    @FocusState private var isFocused: Bool
    #endif

    /// The widest the field gets, on the iPad and the Mac.
    private static let maximumWidth: CGFloat = 420

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 1) {
                field
                if let suffix = keptExtensionSuffix {
                    Text(suffix).foregroundStyle(.white.opacity(0.6)).fixedSize().accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: GraphiteChrome.minimumTarget)
            .background { PictureViewerBacking(shape: RoundedRectangle(cornerRadius: 12), whiteOpacity: 0.16) }
            if let problem = naming.model.problem {
                Text(problem)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    // Behind the words is the picture, of any color.
                    .background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .frame(maxWidth: Self.maximumWidth)
    }

    private var keptExtensionSuffix: String? {
        let fileExtension = (naming.path.name as NSString).pathExtension
        return fileExtension.isEmpty ? nil : "." + fileExtension
    }

    private var typedName: Binding<String> {
        Binding { naming.model.typedName } set: { name in naming.model.type(name) }
    }

    #if canImport(UIKit)
    private var field: some View {
        PictureNameTextInput(name: typedName, takesTyping: naming.model.stage != .renaming, finish: naming.finishRenaming, cancel: naming.model.cancel)
    }
    #else
    private var field: some View {
        TextField("Name", text: typedName, selection: $textSelection)
            .textFieldStyle(.plain)
            .font(.headline)
            .foregroundStyle(.white)
            .literalTextEntry()
            .focused($isFocused)
            .onSubmit {
                naming.finishRenaming()
                isFocused = true // The field stays when the name cannot be used.
            }
            .onFieldKeyPress(.escape) {
                naming.model.cancel()
                return .handled
            }
            .accessibilityLabel("Picture Name")
            .task {
                // Focused once the field is in the window: asked for as it appears, the zoom keeps the keyboard.
                await Task.yield()
                isFocused = true
                let name = naming.model.typedName
                textSelection = TextSelection(range: name.startIndex..<name.endIndex)
            }
    }
    #endif
}

/// Lies over the picture while its name is typed: a tap beside the field ends the typing, and no swipe, zoom or tap reaches
/// the picture under it, which would turn away from the one being named.
struct PictureNamingCatcher: View {
    let naming: PictureViewerNaming?

    var body: some View {
        if let naming, naming.model.isUnderWay {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(perform: naming.finishRenaming)
                .gesture(DragGesture())
                .ignoresSafeArea()
                .accessibilityHidden(true)
        }
    }
}

/// Undo of a rename, over the picture renamed; the note behind the viewer offers it once the viewer has closed.
struct PictureRenameUndoBar: View {
    let naming: PictureViewerNaming?

    var body: some View {
        if let naming, !naming.model.isUnderWay {
            FileUndoBar(model: naming.fileUndo, shows: naming.isOfferForPictureShown, isOverNote: true, undo: naming.undo)
        }
    }
}

#if canImport(UIKit)
import UIKit

/// The field of the name on the iPhone and the iPad: a native one, as SwiftUI's gives up the keyboard at Return, also when the
/// name entered cannot be used (`PropertyListItemField`).
private struct PictureNameTextInput: UIViewRepresentable {
    @Binding var name: String
    /// False while the file is being renamed: the keyboard stays, in case the name is refused, and the name as it was entered.
    let takesTyping: Bool
    let finish: () -> Void
    let cancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> PictureNameTextField {
        let field = PictureNameTextField()
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.textChanged), for: .editingChanged)
        field.cancel = { [coordinator = context.coordinator] in coordinator.parent.cancel() }
        field.font = UIFont.preferredFont(forTextStyle: .headline)
        field.adjustsFontForContentSizeCategory = true
        field.maximumContentSizeCategory = .accessibilityLarge
        field.textColor = .white
        field.tintColor = .white
        field.keyboardAppearance = .dark
        field.returnKeyType = .done
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.spellCheckingType = .no
        field.smartDashesType = .no
        field.smartQuotesType = .no
        field.clearButtonMode = .whileEditing
        field.accessibilityLabel = "Picture Name"
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.text = name
        return field
    }

    func updateUIView(_ field: PictureNameTextField, context: Context) {
        context.coordinator.parent = self
        if field.text != name, field.markedTextRange == nil { field.text = name }
    }

    /// One line high: a text field takes every height it is offered, which here is that of the screen.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView field: PictureNameTextField, context: Context) -> CGSize? {
        let ownSize = field.intrinsicContentSize
        return CGSize(width: proposal.replacingUnspecifiedDimensions(by: ownSize).width, height: ownSize.height)
    }

    @MainActor
    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: PictureNameTextInput

        init(parent: PictureNameTextInput) { self.parent = parent }

        @objc func textChanged(_ field: UITextField) { parent.name = field.text ?? "" }

        func textField(_ field: UITextField, shouldChangeCharactersIn range: NSRange, replacementString: String) -> Bool { parent.takesTyping }

        func textFieldShouldClear(_ field: UITextField) -> Bool { parent.takesTyping }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            parent.finish()
            return false
        }
    }
}

/// The native field. Its typing has an undo history of its own, so the note's Undo never reaches it.
final class PictureNameTextField: UITextField {
    var cancel: (() -> Void)?
    private let ownUndoManager = UndoManager()
    /// Without a view of its own the field would show the note's bar above the keyboard, whose buttons act on the note's text.
    private let emptyAccessoryView = UIView(frame: .zero)

    override var undoManager: UndoManager? { ownUndoManager }

    override var inputAccessoryView: UIView? {
        get { emptyAccessoryView }
        set {} // The field never takes another bar.
    }

    /// Takes the keyboard with the whole name selected, so typing replaces it and an arrow key goes into it.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, !isFirstResponder else { return }
        // Once SwiftUI has finished placing the field, and the menu it was asked for from has given the keyboard back.
        Task { [weak self] in
            guard let self, window != nil, becomeFirstResponder() else { return }
            selectedTextRange = textRange(from: beginningOfDocument, to: endOfDocument)
        }
    }

    override var keyCommands: [UIKeyCommand]? {
        guard markedTextRange == nil else { return super.keyCommands }
        let escape = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(pressEscape))
        escape.wantsPriorityOverSystemBehavior = true
        return [escape] + (super.keyCommands ?? [])
    }

    @objc private func pressEscape(_ command: UIKeyCommand) { cancel?() }
}
#endif
