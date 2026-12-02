/**
 * File: WelcomeTourPhonePicture.swift
 * -----------------------------------
 * Layer: UI
 * Description: The pictures of the iPhone's welcome tour, drawn by the app as small copies of the phone's own screens,
 *              so they need no download, follow light and dark, and read sharp at any size; and the bars those screens
 *              share (the note's top bar, the bottom bar, the view buttons).
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 02/12/2026
 */

import SwiftUI

/// What one picture of the iPhone's tour shows: each is a screen of the phone as it is, with made-up notes.
enum WelcomeTourPhonePicture: CaseIterable {
    case note
    case writing
    case organizing
    case bases
    case finding
    case vaults

    /// What the picture shows, read by VoiceOver.
    var accessibilityDescription: String {
        switch self {
        case .note: "A note with a checklist and links, Back and Files at the top left, and Find and New Note at the bottom."
        case .writing: "A note being written, the Add menu open above the bar over the keyboard."
        case .organizing: "A note with an icon above its title and its properties: tags, a status and a date."
        case .bases: "A base of notes shown as a table, with Filter, Sort, Group and Columns above it."
        case .finding: "Find, with recent notes and Today's Note listed before anything is typed."
        case .vaults: "The vault's name at the top of the files, its menu open with the vaults and Manage Vaults."
        }
    }
}

/// One picture of the iPhone's tour: a card the shape of a part of the phone's screen, drawn at one size with its words
/// at a fixed size, as a screenshot is, and scaled down as a whole where the page is narrower than that (an iPhone with
/// Display Zoom is 320 points wide). VoiceOver reads its description instead of its parts.
struct WelcomeTourPhonePictureView: View {
    let picture: WelcomeTourPhonePicture

    /// The size the picture is drawn at, and its largest size on the page.
    static let size = CGSize(width: 300, height: 200)
    /// The room between the card's edge and its drawing.
    static let inset: CGFloat = 12

    var body: some View {
        Color.clear
            .aspectRatio(Self.size.width / Self.size.height, contentMode: .fit)
            .frame(maxWidth: Self.size.width)
            .overlay(alignment: .topLeading) {
                GeometryReader { geometry in
                    card.scaleEffect(geometry.size.width / Self.size.width, anchor: .topLeading)
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(picture.accessibilityDescription)
            .accessibilityAddTraits(.isImage)
    }

    private var card: some View {
        Self.drawing(of: picture)
            .padding(Self.inset)
            .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.separator, lineWidth: 1) }
            .shadow(color: .black.opacity(0.12), radius: 14, y: 6)
            // The words stay at the size the picture was drawn for, whatever the reader's text size.
            .dynamicTypeSize(.large)
    }

    /// The drawing of a picture, its words at the size it is drawn for, without its card.
    @ViewBuilder static func drawing(of picture: WelcomeTourPhonePicture) -> some View {
        Group {
            switch picture {
            case .note: WelcomeTourPhoneNoteDrawing()
            case .writing: WelcomeTourPhoneWritingDrawing()
            case .organizing: WelcomeTourPhoneOrganizingDrawing()
            case .bases: WelcomeTourPhoneBasesDrawing()
            case .finding: WelcomeTourPhoneFindingDrawing()
            case .vaults: WelcomeTourPhoneVaultsDrawing()
            }
        }
        .font(.system(size: 13))
        .lineLimit(1)
    }
}

/// A rounded bar of glass, as the phone's top and bottom bars draw their groups of buttons.
struct WelcomeTourGlassGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 2) { content }
            .padding(.horizontal, 4)
            .frame(height: 26)
            .background(.fill.tertiary, in: Capsule())
    }
}

/// The note's top bar: Back and Files on the left, the book, the eye and `</>` with ••• on the right.
struct WelcomeTourNoteTopBarDrawing: View {
    var body: some View {
        HStack(spacing: 0) {
            WelcomeTourGlassGroup {
                Image(systemName: "chevron.backward").fontWeight(.semibold).frame(width: 22)
                Image(systemName: "folder").frame(width: 22)
            }
            Spacer(minLength: 8)
            WelcomeTourGlassGroup {
                WelcomeTourViewButtonsDrawing()
                Image(systemName: "ellipsis").frame(width: 22)
            }
        }
        .font(.system(size: 12, weight: .medium))
    }
}

/// The book, the eye and `</>` as the note's top bar draws them, the eye chosen.
struct WelcomeTourViewButtonsDrawing: View {
    var body: some View {
        HStack(spacing: 0) {
            ForEach(["book", "eye", "chevron.left.forwardslash.chevron.right"], id: \.self) { symbol in
                Image(systemName: symbol)
                    .foregroundStyle(symbol == "eye" ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .frame(width: 26, height: 20)
                    .background { if symbol == "eye" { Capsule().fill(.tint.opacity(0.18)) } }
            }
        }
    }
}

/// The bottom of a note's screen: Links, the Find pill and New Note, tinted with the accent.
struct WelcomeTourBottomBarDrawing: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "link").frame(width: 28, height: 28).background(.fill.tertiary, in: Circle())
            WelcomeTourFindPillDrawing(words: "Find")
            Image(systemName: "square.and.pencil").foregroundStyle(.white).frame(width: 28, height: 28).background(.tint, in: Circle())
        }
        .font(.system(size: 12))
    }
}

/// A search field as a pill: the magnifying glass and its placeholder.
struct WelcomeTourFindPillDrawing: View {
    let words: String
    var isFocused = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
            Text(words)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(.fill.tertiary, in: Capsule())
        .overlay { if isFocused { Capsule().strokeBorder(.tint, lineWidth: 1.5) } }
    }
}

/// An icon and its words, the icon in the secondary color, as the lists and menus of the phone draw them.
struct WelcomeTourDrawingLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon.foregroundStyle(.secondary).frame(width: 18)
            configuration.title
        }
    }
}
