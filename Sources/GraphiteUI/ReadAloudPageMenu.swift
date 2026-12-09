/**
 * File: ReadAloudPageMenu.swift
 * -----------------------------
 * Layer: UI
 * Description: The floating Read Aloud player's menu of reading destinations and options: the
 *              note's sections or the PDF's pages, the transcript, starting over, a passage from
 *              one point to another, repeating, and what is up next.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 09/12/2026
 */

import SwiftUI

/// The page button: sections or pages, the transcript and voice, and the queue.
struct ReadAloudPageMenu: View {
    @Bindable var reader: ReadAloudController
    @Bindable var navigator: ReadAloudNavigator
    /// Following is paused because the person scrolled away from what is read.
    let hasScrolledAway: Bool
    /// The player's text scale, which the menu's symbol follows up to a limit.
    let textScale: CGFloat

    var body: some View {
        Menu {
            if hasScrolledAway {
                Button("Read from Here", systemImage: "text.line.first.and.arrowtriangle.forward") { navigator.readFromVisiblePosition() }
            }
            if reader.readingPDF == nil {
                Section("Sections") {
                    ForEach(navigator.sections, id: \.passageIndex) { section in
                        Button {
                            navigator.jump(toSection: section.passageIndex)
                        } label: {
                            if section.passageIndex == navigator.currentSectionIndex {
                                Label(section.title, systemImage: "checkmark")
                            } else {
                                Text(section.title)
                            }
                        }
                    }
                }
            } else {
                Button("Previous Page", systemImage: "backward.fill") { navigator.skipSection(forward: false) }
                    .disabled(!navigator.canSkipSection.backward)
                Button("Next Page", systemImage: "forward.fill") { navigator.skipSection(forward: true) }
                    .disabled(!navigator.canSkipSection.forward)
            }
            Section {
                Button("Transcript and Voice", systemImage: "text.alignleft") { reader.showsReader = true }
                Button("Start Over", systemImage: "backward.end.alt") { navigator.startOver() }
                if reader.readingPDF == nil {
                    Button("Read from One Point to Another", systemImage: "text.line.first.and.arrowtriangle.forward") {
                        navigator.beginRangeSelection()
                    }
                }
                Toggle("Repeat", systemImage: "repeat", isOn: $navigator.repeatsPassage)
            }
            if !navigator.queue.isEmpty || navigator.canGoToPreviousItem {
                Section("Up Next") {
                    ForEach(navigator.queue) { item in
                        Button(item.title, systemImage: "text.document") {
                            navigator.removeFromQueue(item)
                            navigator.playNext(item.path)
                            navigator.advance()
                        }
                    }
                    if navigator.canGoToPreviousItem {
                        Button("Previous Item", systemImage: "backward.end") { navigator.goToPreviousItem() }
                    }
                }
            }
        } label: {
            Image(systemName: "doc.plaintext")
                .font(.system(size: min(20 * textScale, 26), weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        // Sections in reading order, top to bottom, wherever the player sits.
        .menuOrder(.fixed)
        .readAloudPlayerMenuStyle()
        .help("Sections and Transcript")
        .accessibilityLabel("Sections and Transcript")
        .accessibilityShowsLargeContentViewer { Label("Sections and Transcript", systemImage: "doc.plaintext") }
    }
}
