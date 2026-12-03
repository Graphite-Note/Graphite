/**
 * File: WelcomeTourPhoneDrawings.swift
 * ------------------------------------
 * Layer: UI
 * Description: The three drawings of the iPhone's welcome tour, each a copy of a phone screen as the app draws it now: a
 *              note, a note being written with the Attach menu open, and Find Note. Their names and symbols come from the
 *              app's own tables (`NoteAddMenuEntry`, `PhoneKeyboardBarButton`), so they cannot drift from the screens.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 03/12/2026
 */

import SwiftUI

/// A note in Live Preview: Back and Files, the view buttons, an icon, the title, a ticked task and a link, and the bottom
/// bar with Links, Find Note and New Note.
struct WelcomeTourPhoneNoteDrawing: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WelcomeTourNoteTopBarDrawing()
            Text("🚋").font(.system(size: 20)).padding(.top, 2)
            Text("Lisbon weekend").font(.system(size: 16, weight: .bold))
            WelcomeTourChecklistRowDrawing(words: "Train tickets", isDone: true)
            Text("Times are in \(Text("Train times").foregroundStyle(.tint)).").foregroundStyle(.primary)
            Spacer(minLength: 0)
            WelcomeTourBottomBarDrawing()
        }
    }
}

/// A checklist line: its box, ticked and struck through when done.
struct WelcomeTourChecklistRowDrawing: View {
    let words: String
    let isDone: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: isDone ? "checkmark.square.fill" : "square")
                .foregroundStyle(isDone ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            Text(words).strikethrough(isDone).foregroundStyle(isDone ? .secondary : .primary)
        }
    }
}

/// A note being written: the top bar, a line with the cursor, and the menu of Attach open above the bar over the keyboard,
/// the bar's seven buttons as the phone draws them (`PhoneKeyboardBarButton`, Redo faded while there is nothing to redo) and
/// Hide Keyboard apart.
struct WelcomeTourPhoneWritingDrawing: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            WelcomeTourNoteTopBarDrawing()
            HStack(spacing: 0) {
                Text("A note about \(Text("Pancakes").foregroundStyle(.tint)) and")
                Rectangle().fill(.tint).frame(width: 1.5, height: 15).padding(.leading, 2)
            }
            addMenu
            Spacer(minLength: 0)
            keyboardBar
        }
    }

    private var addMenu: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach([NoteAddMenuEntry.photos, .scanDocument, .files, .table], id: \.title) { entry in
                Label(entry.title, systemImage: entry.systemImage)
            }
        }
        .labelStyle(WelcomeTourDrawingLabelStyle())
        .font(.system(size: 12))
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.separator, lineWidth: 0.5) }
    }

    private var keyboardBar: some View {
        HStack(spacing: 6) {
            HStack(spacing: 0) {
                ForEach(PhoneKeyboardBarButton.allCases, id: \.self) { button in
                    Image(systemName: button.systemImage)
                        .foregroundStyle(button == .redo ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary))
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 4)
            .frame(height: 30)
            .background(.fill.tertiary, in: Capsule())
            Image(systemName: "keyboard.chevron.compact.down").foregroundStyle(.secondary)
                .frame(width: 30, height: 30)
                .background(.fill.tertiary, in: Circle())
        }
        .font(.system(size: 13))
    }
}

/// Find Note before anything is typed: Today's Note under Quick, then the notes opened last under Pinned and Recent, and
/// the field asking for a name or `>`, as `QuickFindStartRows` lists them.
struct WelcomeTourPhoneFindingDrawing: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(QuickFindStartGroup.quick.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            Label("Today's Note", systemImage: "calendar")
                .padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                .background(.tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .padding(.horizontal, -6)
            Text(QuickFindStartGroup.pinnedAndRecent.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 2)
            Label("Lisbon weekend", systemImage: "clock")
            Label("Shopping list", systemImage: "clock")
            Spacer(minLength: 0)
            WelcomeTourFindPillDrawing(words: QuickSwitcherPhone.prompt, isFocused: true)
        }
        .labelStyle(WelcomeTourDrawingLabelStyle())
    }
}
