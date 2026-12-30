/**
 * File: ReadingCodeCopyButton.swift
 * ---------------------------------
 * Layer: UI
 * Description: The corner of a code block: the language's name, and in the reading view a button that copies the code
 *              without its fences, as Obsidian's reading view has one. On the Mac it takes the name's place while the
 *              pointer is over the block; on the iPhone and the iPad it is always there, beside the name.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// Where the reading view's Copy button puts the code, and the clock its checkmark goes by. One object that stays, so giving it again changes no code block.
@MainActor
final class ReadingCodeCopying {
    static let toPasteboard = ReadingCodeCopying(copy: Pasteboard.copy, clock: LiveApplicationClock())
    let copy: (String) -> Void
    let clock: any ApplicationClock

    init(copy: @escaping (String) -> Void, clock: any ApplicationClock) {
        self.copy = copy
        self.clock = clock
    }
}

extension EnvironmentValues {
    /// Nil gives code blocks no Copy button: on paper, on a slide or a card, and in Live Preview, where the code is in the
    /// editor.
    @Entry var readingCodeCopying: ReadingCodeCopying? = nil
}

/// The room after the code. On the iPhone and the iPad, where the Copy button always shows, a first line beside it scrolls
/// clear of it; the line of a block with a language starts below the button.
struct CodeBlockTrailingRoom: ViewModifier {
    let hasLanguage: Bool
    @Environment(\.readingCodeCopying) private var copying

    static func points(hasLanguage: Bool, showsButtonAlways: Bool) -> CGFloat {
        showsButtonAlways && !hasLanguage ? CodeBlockCorner.buttonInset + ReadingCodeCopyButton.drawnSide + 6 : 14
    }

    func body(content: Content) -> some View {
        #if os(macOS)
        content.padding(.trailing, Self.points(hasLanguage: hasLanguage, showsButtonAlways: false))
        #else
        content.padding(.trailing, Self.points(hasLanguage: hasLanguage, showsButtonAlways: copying != nil))
        #endif
    }
}

/// Lays the corner over the block, so the code is laid out the same with and without it.
struct CodeBlockCorner: ViewModifier {
    let language: String
    let code: () -> String
    let quietText: Color
    /// The block's own background, under the button where it covers a long first line.
    let background: Color
    @Environment(\.readingCodeCopying) private var copying
    /// With VoiceOver on the button always shows: it has no pointer to bring over the block.
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverEnabled
    @State private var isPointerInside = false
    static let buttonInset: CGFloat = 6

    private var showsCopyButton: Bool {
        #if os(macOS)
        copying != nil && (isPointerInside || isVoiceOverEnabled)
        #else
        copying != nil
        #endif
    }

    private var showsLanguage: Bool {
        #if os(macOS)
        !language.isEmpty && !showsCopyButton
        #else
        !language.isEmpty
        #endif
    }

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 6) {
                    if showsLanguage {
                        Text(language)
                            .font(.caption)
                            .lineLimit(1) // A long one in a narrow block would run down over the code.
                            .foregroundStyle(quietText)
                            .accessibilityLabel("\(language) code")
                    }
                    if showsCopyButton, let copying {
                        ReadingCodeCopyButton(code: code, copying: copying, quietText: quietText, background: background)
                    }
                }
                .padding(.top, showsCopyButton ? 3 : 5)
                .padding(.leading, 6)
                .padding(.trailing, showsCopyButton ? Self.buttonInset : 14)
            }
            #if os(macOS)
            .background { if copying != nil { CodeBlockPointerReader { isInside in isPointerInside = isInside } } }
            #endif
    }
}

/// Copies the code, and shows for a moment that it did.
struct ReadingCodeCopyButton: View {
    let code: () -> String
    let copying: ReadingCodeCopying
    let quietText: Color
    let background: Color
    @State private var copyCount = 0
    @State private var didCopy = false

    var body: some View {
        Button {
            copying.copy(code())
            didCopy = true
            copyCount += 1
        } label: {
            Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                .font(.caption)
                .foregroundStyle(quietText)
                // The copy symbol turns into the tick and back.
                .contentTransition(.symbolEffect(.replace))
                .animation(GraphiteMotion.animation(for: .control), value: didCopy)
                .frame(width: Self.drawnSide, height: Self.drawnSide)
                .background(background.opacity(0.9), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                // Small, so the code reads first; a finger's room reaches past it.
                .contentShape(Rectangle().inset(by: -max(0, (GraphiteChrome.minimumTarget - Self.drawnSide) / 2)))
        }
        .buttonStyle(.plain)
        .help("Copy Code")
        .accessibilityLabel(didCopy ? "Copied" : "Copy Code")
        .sensoryFeedback(HapticMoment.commit.sensoryFeedback, trigger: copyCount)
        .task(id: copyCount) {
            guard copyCount > 0 else { return }
            do { try await copying.clock.sleep(for: Self.copiedDuration) } catch { return } // Copied again: it stays.
            didCopy = false
        }
    }

    static let drawnSide: CGFloat = 22
    private static let copiedDuration: Duration = .seconds(1.5)
}

#if os(macOS)
import AppKit

/// Tells whether the pointer is over a code block. SwiftUI's `onHover` is not told of it: the view that selects the text
/// lies over the block (HUNT-389). AppKit tells a tracking area wherever it lies, and only as the pointer comes and goes.
struct CodeBlockPointerReader: NSViewRepresentable {
    let changed: (Bool) -> Void

    func makeNSView(context: Context) -> CodeBlockPointerView { CodeBlockPointerView() }

    func updateNSView(_ view: CodeBlockPointerView, context: Context) { view.changed = changed }
}

final class CodeBlockPointerView: NSView {
    var changed: ((Bool) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        // Follows the part of the view that shows by itself.
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func mouseEntered(with event: NSEvent) { changed?(true) }

    override func mouseExited(with event: NSEvent) { changed?(false) }
}
#endif
