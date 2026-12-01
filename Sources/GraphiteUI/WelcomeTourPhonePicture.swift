/**
 * File: WelcomeTourPhonePicture.swift
 * -----------------------------------
 * Layer: UI
 * Description: The pictures of the iPhone's welcome tour, drawn by the app as small copies of the phone's own screens
 *              (a note, the file list, the view buttons and the keyboard bar, Find), so they need no download, follow
 *              light and dark, and read sharp at any size.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import SwiftUI

/// What one picture of the iPhone's tour shows.
enum WelcomeTourPhonePicture {
    case note
    case vault
    case writing
    case finding

    /// What the picture shows, read by VoiceOver.
    var accessibilityDescription: String {
        switch self {
        case .note: "A note with a checklist and a link, and below it Find and the round New Note button."
        case .vault: "The list of files of a vault, its name at the top as a button."
        case .writing: "The Reading, Live Preview and Source buttons, and the bar above the keyboard with Add first."
        case .finding: "Find, with today's note and recent notes listed before anything is typed."
        }
    }
}

/// One picture of the iPhone's tour: a card the size of a small phone screen, its words at a fixed size, as the words of a
/// screenshot are. VoiceOver reads its description instead of its parts.
struct WelcomeTourPhonePictureView: View {
    let picture: WelcomeTourPhonePicture

    static let size = CGSize(width: 300, height: 180)

    var body: some View {
        content
            .font(.system(size: 13))
            .padding(14)
            .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.separator, lineWidth: 1) }
            .shadow(color: .black.opacity(0.12), radius: 14, y: 6)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(picture.accessibilityDescription)
            .accessibilityAddTraits(.isImage)
    }

    @ViewBuilder private var content: some View {
        switch picture {
        case .note: WelcomeTourPhoneNoteDrawing()
        case .vault: WelcomeTourPhoneVaultDrawing()
        case .writing: WelcomeTourPhoneWritingDrawing()
        case .finding: WelcomeTourPhoneFindingDrawing()
        }
    }
}

/// A note in Live Preview: Back, its title and the view buttons, a checklist and a link, and the bottom bar.
private struct WelcomeTourPhoneNoteDrawing: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.backward").fontWeight(.semibold).foregroundStyle(.tint)
                Text("Weekend trip").fontWeight(.semibold)
                Spacer(minLength: 0)
                WelcomeTourViewButtonsDrawing(symbolSize: 11, buttonSize: CGSize(width: 26, height: 22))
            }
            Text("Packing list").font(.system(size: 15, weight: .bold)).padding(.top, 2)
            checklistRow("Train tickets", isDone: true)
            checklistRow("Rain jacket", isDone: false)
            Text("Times are in \(Text("Train times").underline().foregroundStyle(.tint))").foregroundStyle(.secondary)
            Spacer(minLength: 0)
            WelcomeTourBottomBarDrawing()
        }
    }

    private func checklistRow(_ words: String, isDone: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: isDone ? "checkmark.square.fill" : "square").foregroundStyle(isDone ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            Text(words).strikethrough(isDone).foregroundStyle(isDone ? .secondary : .primary)
        }
    }
}

/// The file list: the vault's name as a button at the top, folders and notes under it.
private struct WelcomeTourPhoneVaultDrawing: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    Text("My Notes").fontWeight(.semibold)
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(.fill.tertiary, in: Capsule())
                .overlay { Capsule().strokeBorder(.tint, lineWidth: 1.5) }
                Spacer(minLength: 0)
            }
            row("folder", "Recipes", isFolder: true)
            row("folder", "Trips", isFolder: true)
            row("doc.text", "Shopping list", isFolder: false)
            row("doc.text", "Ideas", isFolder: false)
            Spacer(minLength: 0)
            Label("In iCloud Drive", systemImage: "icloud").font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    private func row(_ symbol: String, _ name: String, isFolder: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(isFolder ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)).frame(width: 18)
            Text(name)
        }
    }
}

/// The three view buttons with their names, and the bar above the keyboard with Add first.
private struct WelcomeTourPhoneWritingDrawing: View {
    var body: some View {
        VStack(spacing: 10) {
            WelcomeTourViewButtonsDrawing(symbolSize: 16, buttonSize: CGSize(width: 82, height: 32))
            HStack(spacing: 0) {
                ForEach(["Reading", "Live Preview", "Source"], id: \.self) { name in
                    Text(name).font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 82)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 14) {
                Label("Add", systemImage: "plus.circle.fill").fontWeight(.semibold).foregroundStyle(.tint)
                Text("H").fontWeight(.semibold)
                Image(systemName: "bold")
                Image(systemName: "italic")
                Image(systemName: "checklist")
                Spacer(minLength: 0)
                Image(systemName: "keyboard.chevron.compact.down").foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14).frame(height: 38)
            .background(.background, in: Capsule())
            .overlay { Capsule().strokeBorder(.separator, lineWidth: 1) }
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.fill.tertiary).frame(height: 22)
        }
    }
}

/// Find before anything is typed: today's note and the recent notes, the field at the bottom.
private struct WelcomeTourPhoneFindingDrawing: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Quick").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            Label("Today's Note", systemImage: "calendar")
            Text("Pinned and Recent").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 2)
            Label("Shopping list", systemImage: "clock")
            Label("Weekend trip", systemImage: "clock")
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                Text("Find").foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).frame(height: 34)
            .background(.background, in: Capsule())
            .overlay { Capsule().strokeBorder(.tint, lineWidth: 1.5) }
        }
        .labelStyle(WelcomeTourDrawingLabelStyle())
    }
}

/// The book, the eye and `</>` as the note's navigation bar draws them, the eye chosen.
private struct WelcomeTourViewButtonsDrawing: View {
    let symbolSize: CGFloat
    let buttonSize: CGSize

    var body: some View {
        HStack(spacing: 0) {
            ForEach(["book", "eye", "chevron.left.forwardslash.chevron.right"], id: \.self) { symbol in
                Image(systemName: symbol)
                    .font(.system(size: symbolSize, weight: .medium))
                    .foregroundStyle(symbol == "eye" ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                    .frame(width: buttonSize.width, height: buttonSize.height)
                    .background { if symbol == "eye" { Capsule().fill(.tint) } }
            }
        }
        .padding(2)
        .background(.fill.tertiary, in: Capsule())
    }
}

/// Find and the round New Note button, as the bottom of the phone's screen draws them.
private struct WelcomeTourBottomBarDrawing: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "link").frame(width: 30, height: 30).background(.background, in: Circle())
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                Text("Find")
                Spacer(minLength: 0)
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12).frame(height: 30)
            .background(.background, in: Capsule())
            Image(systemName: "square.and.pencil").foregroundStyle(.white).frame(width: 30, height: 30).background(.tint, in: Circle())
        }
    }
}

/// An icon and its words, the icon in the secondary color, as the lists of the phone draw them.
private struct WelcomeTourDrawingLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon.foregroundStyle(.secondary).frame(width: 18)
            configuration.title
        }
    }
}
