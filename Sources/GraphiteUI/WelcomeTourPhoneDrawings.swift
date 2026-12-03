/**
 * File: WelcomeTourPhoneDrawings.swift
 * ------------------------------------
 * Layer: UI
 * Description: The six drawings of the iPhone's welcome tour, each a copy of a phone screen as the app draws it now: a
 *              note, a note being written with Add open, a note's properties, a base, Find and the vault menu.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 03/12/2026
 */

import SwiftUI

/// A note in Live Preview: Back and Files, the view buttons, an icon, the title, a ticked task and a link, and the bottom
/// bar with Links, Find and New Note.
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

/// A note being written: the top bar, a line with the cursor, and the Add menu open above the bar over the keyboard
/// (Attach, Commands, Link to Note, Undo, Redo, Aa and the block button, with Hide Keyboard apart).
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
            Label("Photos", systemImage: "photo.on.rectangle")
            Label("Scan Document", systemImage: "doc.viewfinder")
            Label("Files", systemImage: "folder")
            Label("Table", systemImage: "tablecells")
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
                Group {
                    Image(systemName: "paperclip")
                    Image(systemName: "command")
                    Image(systemName: "link.badge.plus")
                    Image(systemName: "arrow.uturn.backward")
                    Image(systemName: "arrow.uturn.forward")
                    Image(systemName: "textformat")
                    Image(systemName: "paragraphsign")
                }
                .frame(maxWidth: .infinity)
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

/// A note's properties: the icon above the title, then tags, status and date, and Add Property.
struct WelcomeTourPhoneOrganizingDrawing: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("🚋").font(.system(size: 22))
            Text("Lisbon weekend").font(.system(size: 16, weight: .bold))
            HStack(spacing: 4) {
                Text("Properties").fontWeight(.semibold)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
            }
            property("tag", "tags") {
                Text("trip").foregroundStyle(.tint).padding(.horizontal, 8).padding(.vertical, 2).background(.tint.opacity(0.16), in: Capsule())
                Text("food").foregroundStyle(.tint).padding(.horizontal, 8).padding(.vertical, 2).background(.tint.opacity(0.16), in: Capsule())
            }
            property("line.3.horizontal", "status") { Text("Planning") }
            property("calendar", "date") {
                Text("12 Dec 2026").padding(.horizontal, 8).padding(.vertical, 2).background(.fill.tertiary, in: Capsule())
            }
            Label("Add Property", systemImage: "plus").labelStyle(WelcomeTourDrawingLabelStyle()).foregroundStyle(.secondary)
        }
    }

    private func property(_ symbol: String, _ name: String, @ViewBuilder value: () -> some View) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 18)
            Text(name).foregroundStyle(.secondary).frame(width: 52, alignment: .leading)
            HStack(spacing: 4) { value() }
            Spacer(minLength: 0)
        }
        .frame(height: 20)
    }
}

/// A base as a table: its view and count, Filter, Sort, Group and Columns, and three notes with their status.
struct WelcomeTourPhoneBasesDrawing: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Label("Table", systemImage: "tablecells").foregroundStyle(.tint).fontWeight(.medium)
                Text("4 notes").foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Label("New", systemImage: "plus").foregroundStyle(.tint)
                Image(systemName: "ellipsis.circle").foregroundStyle(.tint)
            }
            HStack(spacing: 5) {
                chip("Filter 1", isSet: true)
                chip("Sort", isSet: false)
                chip("Group", isSet: false)
                chip("Columns", isSet: false)
            }
            VStack(spacing: 0) {
                row("file name", "status", isHeader: true)
                row("Lisbon weekend", "Planning", isHeader: false)
                row("Pancakes", "Tried", isHeader: false)
                row("Restaurants", "Ideas", isHeader: false)
            }
            .overlay { Rectangle().strokeBorder(.separator, lineWidth: 0.5) }
        }
    }

    private func chip(_ title: String, isSet: Bool) -> some View {
        Text(title).font(.system(size: 11))
            .foregroundStyle(isSet ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(isSet ? AnyShapeStyle(.tint.opacity(0.16)) : AnyShapeStyle(.fill.tertiary), in: Capsule())
    }

    private func row(_ name: String, _ status: String, isHeader: Bool) -> some View {
        HStack(spacing: 0) {
            Text(name).foregroundStyle(isHeader ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 6)
            Rectangle().fill(.separator).frame(width: 0.5)
            Text(status).foregroundStyle(isHeader ? .secondary : .primary)
                .frame(width: 96, alignment: .leading).padding(.leading, 6)
        }
        .font(.system(size: isHeader ? 11 : 13))
        .frame(height: isHeader ? 20 : 24)
        .background(isHeader ? AnyShapeStyle(.fill.quaternary) : AnyShapeStyle(.clear))
        .overlay(alignment: .bottom) { Rectangle().fill(.separator).frame(height: 0.5) }
    }
}

/// Find before anything is typed: recent notes, Today's Note chosen, and the field asking for a name or `>`.
struct WelcomeTourPhoneFindingDrawing: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Pinned and Recent").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            Label("Lisbon weekend", systemImage: "clock")
            Label("Shopping list", systemImage: "clock")
            Text("Quick").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 2)
            Label("Today's Note", systemImage: "calendar")
                .padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                .background(.tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .padding(.horizontal, -6)
            Spacer(minLength: 0)
            WelcomeTourFindPillDrawing(words: "Find or type > for commands", isFocused: true)
        }
        .labelStyle(WelcomeTourDrawingLabelStyle())
    }
}

/// The file list's top: the vault's name as a button, its menu open with the vaults and Manage Vaults, and the search
/// field for names and words inside notes at the bottom beside New Note.
struct WelcomeTourPhoneVaultsDrawing: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "gearshape").frame(width: 26, height: 26).background(.fill.tertiary, in: Circle())
                HStack(spacing: 4) {
                    Text("My Notes").fontWeight(.semibold)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                }
                .padding(.horizontal, 10).frame(height: 26)
                .background(.fill.tertiary, in: Capsule())
                Spacer(minLength: 0)
            }
            .font(.system(size: 12))
            vaultMenu
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                WelcomeTourFindPillDrawing(words: "Search")
                Image(systemName: "square.and.pencil").font(.system(size: 12)).foregroundStyle(.white)
                    .frame(width: 28, height: 28).background(.tint, in: Circle())
            }
        }
    }

    private var vaultMenu: some View {
        VStack(alignment: .leading, spacing: 6) {
            vault("My Notes", isOpen: true)
            vault("Obsidian Vault", isOpen: false)
            Divider()
            HStack(spacing: 8) {
                Image(systemName: "folder.badge.gearshape").foregroundStyle(.tint).frame(width: 18)
                Text("Manage Vaults…")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .frame(width: 190, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.separator, lineWidth: 0.5) }
        .padding(.leading, 26)
    }

    /// A vault in the menu, as the inline picker draws it: a check mark before the open one.
    private func vault(_ name: String, isOpen: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark").fontWeight(.semibold).opacity(isOpen ? 1 : 0).frame(width: 18)
            Text(name)
        }
    }
}
