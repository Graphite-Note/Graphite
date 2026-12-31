/**
 * File: NotePageHeader.swift
 * --------------------------
 * Layer: UI
 * Description: The cover and icon above a note's title in Live Preview, drawn as the reading view draws them (the cover
 *              across the page, the icon large over its lower edge). A tap on either opens Change and Remove on the
 *              iPhone and the iPad, the Mac shows Change Banner and Reposition while the pointer is over the cover and
 *              offers them on a right click. Reposition moves the picture up and down, by a drag, the Mac's arrow keys
 *              or VoiceOver, written where the cover plugins read it.
 *
 * Authors: Bahey Shalash
 * Version: 0.8
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// The cover and the icon the note's frontmatter names, read again only when the frontmatter changes.
@MainActor
final class NotePageLookCache {
    struct Look: Equatable {
        var banner: NoteBanner?
        var icon: NoteIcon?

        init(banner: NoteBanner? = nil, icon: NoteIcon? = nil) {
            self.banner = banner
            self.icon = icon
        }

        init(properties: [NoteProperty]) {
            self.init(banner: NoteBanner(properties: properties), icon: NoteIconEditing.icon(in: properties))
        }
        /// The properties drawn here rather than in the Properties panel, lowercased.
        var drawnKeys: Set<String> {
            (banner == nil ? [] : NoteBanner.coverPropertyKeys).union(icon == nil ? [] : [NoteIcon.propertyKey])
        }
    }

    private var frontmatter: String?
    private var cachedLook = Look()

    func look(inNoteText noteText: String) -> Look {
        let source = noteText as NSString
        let currentFrontmatter = source.substring(to: FrontmatterLocator.length(in: source))
        guard currentFrontmatter != frontmatter else { return cachedLook }
        frontmatter = currentFrontmatter
        cachedLook = Self.look(inFrontmatter: currentFrontmatter)
        return cachedLook
    }

    /// The look a frontmatter names; nothing for none, or for YAML that does not parse.
    static func look(inFrontmatter frontmatter: String) -> Look {
        guard !frontmatter.isEmpty, let yaml = try? MarkdownSemantics.parse(frontmatter).frontmatter, // Unreadable: nothing drawn.
              let properties = NoteProperties.parse(yaml) else { return Look() }
        return Look(properties: properties)
    }
}

/// What the header needs of the text view it sits in: where the note's column starts and how tall the view is.
struct NotePageHeaderLayout: Equatable {
    var columnLeading: CGFloat
    var viewHeight: CGFloat
}

/// The cover, then the icon, at the top of the note's text view in Live Preview; nothing in Source mode or for a note
/// with neither.
struct NotePageHeader: View {
    let session: MarkdownSession
    let actions: NoteAdditionActions
    let layout: NotePageHeaderLayout
    /// Tells the text view how much room the header takes above the title, zero while it draws nothing.
    let reportHeight: (CGFloat) -> Void
    @State private var lookCache = NotePageLookCache()

    /// The icon's size and the part of it over the cover, as the reading view draws it beside 16-point text.
    static let iconPoints: CGFloat = 16 * ReadingPageHeader.iconSizeInEms
    /// The room above an icon without a cover.
    static let iconTopPoints: CGFloat = 20

    var body: some View {
        let look = session.viewMode == .livePreview ? lookCache.look(inNoteText: session.text) : NotePageLookCache.Look()
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 0)
            if let banner = look.banner {
                NotePageCover(banner: banner, actions: actions, height: ReadingCoverView.expandedHeight(forViewHeight: layout.viewHeight))
            }
            if let icon = look.icon {
                iconMenu(icon)
                    .padding(.leading, layout.columnLeading)
                    .padding(.top, ReadingPageHeader.iconTopPadding(for: icon, hasCover: look.banner != nil, iconSize: Self.iconPoints,
                                                                    withoutCover: Self.iconTopPoints))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { proxy in proxy.size.height } action: { height in reportHeight(height) }
        // At the host's top while the host still has the height reported before: centred in it, the icon lay over the text.
        .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
    }

    private func iconMenu(_ icon: NoteIcon) -> some View {
        Menu {
            Button("Change Emoji", systemImage: "face.smiling", action: actions.addEmoji)
            Section("Picture") {
                ForEach(NoteCoverSource.allCases) { source in
                    Button(source.title, systemImage: source.systemImage) { actions.chooseIconPicture(source) }
                }
            }
            Button("Remove Icon", systemImage: "trash", role: .destructive, action: actions.removeIcon)
        } label: {
            NotePageIcon(icon: icon, findPicture: actions.findPicture)
                .frame(width: Self.iconPoints, height: Self.iconPoints)
                .contentShape(Rectangle())
        }
        .plainMenuLabel()
        .accessibilityLabel("Icon")
        .accessibilityHint("Shows Change and Remove")
    }
}

/// The icon: an emoji or a symbol as the reading view draws it, a picture found from the note's folder.
private struct NotePageIcon: View {
    let icon: NoteIcon
    let findPicture: (NoteBanner.Source) async -> ReadingCover.Picture?
    @State private var picture: CGImage?

    var body: some View {
        switch icon {
        case .emoji, .symbol:
            NoteIconImage(icon: icon, pointSize: NotePageHeader.iconPoints)
        case .picture(let source):
            ZStack {
                if let picture {
                    Image(decorative: picture, scale: 1).resizable().scaledToFill().clipShape(RoundedRectangle(cornerRadius: 8))
                        .transition(.opacity)
                } else {
                    RoundedRectangle(cornerRadius: 8).fill(.quaternary).appearsAfterDelay().transition(.opacity)
                }
            }
            .animation(GraphiteMotion.spring(for: .control), value: picture != nil)
            .task(id: source) {
                guard let found = await findPicture(source) else { return }
                picture = try? await ReadingCoverView.loadImage(of: found, maximumPixelWidth: 400) // Unreadable: the grey square stays.
            }
        }
    }
}

/// The cover across the text view. A tap opens Change Banner, Reposition and Remove; while repositioning, a vertical drag
/// moves the picture and Save writes where it stops.
struct NotePageCover: View {
    let banner: NoteBanner
    let actions: NoteAdditionActions
    let height: CGFloat
    @State private var image: CGImage?
    @State private var didFail = false
    /// The focus shown while repositioning; nil otherwise.
    @State private var repositionedFocus: Double?
    @State private var focusAtDragStart = DragStartValue<Double>()
    /// How far a finger holds the picture past its top or bottom while repositioning.
    @State private var pullPoints: Double = 0
    @GestureState private var isDraggingCover = false
    @State private var savedCount = 0
    /// The Mac's Change Banner and Reposition, shown while the pointer is over the cover.
    @State private var showsCoverButtons = false
    /// With VoiceOver on, the Mac's buttons always show: it has no pointer to bring over the cover.
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverEnabled

    var body: some View {
        let focus = repositionedFocus ?? banner.verticalFocus
        GeometryReader { proxy in
            ZStack(alignment: .top) { picture(focus: focus, size: proxy.size) }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                .animation(GraphiteMotion.spring(for: .control), value: image != nil)
                .gesture(repositionDrag(hiddenHeight: hiddenHeight(for: proxy.size)), isEnabled: repositionedFocus != nil)
                #if os(macOS)
                .background { repositionKeys(hiddenHeight: hiddenHeight(for: proxy.size)) }
                #endif
        }
        .frame(height: height)
        .clipped()
        .overlay {
            if repositionedFocus == nil { coverMenu } else {
                GeometryReader { proxy in repositionControls(hiddenHeight: hiddenHeight(for: proxy.size)) }
            }
        }
        #if os(macOS)
        .onHover { isHovered in withAnimation(GraphiteMotion.animation(for: .control)) { showsCoverButtons = isHovered } }
        .contextMenu { if repositionedFocus == nil { coverMenuItems } }
        #endif
        .sensoryFeedback(HapticMoment.commit.sensoryFeedback, trigger: savedCount)
        .onChange(of: isDraggingCover) {
            guard !isDraggingCover, pullPoints != 0 else { return }
            focusAtDragStart.end()
            withAnimation(GraphiteMotion.thrown(relativeVelocity: 0)) { pullPoints = 0 }
        }
        .sensoryFeedback(HapticMoment.snap.sensoryFeedback, trigger: pullPoints != 0) { _, isPast in isPast }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Banner")
        .task(id: banner.source) { await load() }
    }

    @ViewBuilder private func picture(focus: Double, size: CGSize) -> some View {
        if let image {
            let aspectRatio = CGFloat(image.width) / CGFloat(max(image.height, 1))
            let drawnHeight = max(size.width / aspectRatio, size.height)
            Image(decorative: image, scale: 1)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: drawnHeight)
                .offset(y: -(drawnHeight - size.height) * focus + pullPoints)
                .transition(.opacity)
        } else {
            Rectangle().fill(.quaternary)
                .transition(.opacity)
                .overlay { if didFail { Label("Banner not found", systemImage: "photo").font(.footnote).foregroundStyle(.secondary) } }
        }
    }

    private func hiddenHeight(for size: CGSize) -> CGFloat {
        guard let image else { return 0 }
        let aspectRatio = CGFloat(image.width) / CGFloat(max(image.height, 1))
        return max(size.width / aspectRatio, size.height) - size.height
    }

    /// Dragging down shows more of the picture's top, as the finger pulls the picture.
    private func repositionDrag(hiddenHeight: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .updating($isDraggingCover) { _, isDraggingCover, _ in isDraggingCover = true }
            .onChanged { drag in
                let start = focusAtDragStart.value(ofDragFrom: drag.startLocation, shownValue: repositionedFocus ?? banner.verticalFocus)
                guard hiddenHeight > 0 else { return }
                repositionedFocus = CoverPosition.position(start, movedDownBy: drag.translation.height, hiddenHeight: hiddenHeight)
                #if !os(macOS)
                pullPoints = CoverPosition.pullPoints(start, movedDownBy: drag.translation.height, hiddenHeight: hiddenHeight)
                #endif
            }
            .onEnded { _ in
                focusAtDragStart.end()
                withAnimation(GraphiteMotion.thrown(relativeVelocity: 0)) { pullPoints = 0 }
            }
    }

    #if os(macOS)
    private func repositionKeys(hiddenHeight: CGFloat) -> some View {
        CoverRepositionKeys(isRepositioning: repositionedFocus != nil, moveDown: { points in
            guard let repositionedFocus else { return }
            self.repositionedFocus = CoverPosition.position(repositionedFocus, movedDownBy: points, hiddenHeight: hiddenHeight)
        }, save: { finishRepositioning(saving: true) }, cancel: { finishRepositioning(saving: false) })
        .allowsHitTesting(false)
    }
    #endif

    @ViewBuilder private var coverMenuItems: some View {
        Section("Change Banner") {
            ForEach(NoteCoverSource.allCases) { source in
                Button(source.title, systemImage: source.systemImage) { actions.addCover(source) }
            }
        }
        Button("Reposition", systemImage: "arrow.up.and.down", action: beginRepositioning)
            .disabled(image == nil)
        Button("Remove Banner", systemImage: "trash", role: .destructive, action: actions.removeCover)
    }

    private func beginRepositioning() {
        withAnimation(GraphiteMotion.animation(for: .control)) { repositionedFocus = banner.verticalFocus }
    }

    #if os(macOS)
    /// The Mac's cover takes no click: Change Banner and Reposition show at its lower right while the pointer is over it,
    /// as Notion shows them, and a right click offers them with Remove.
    @ViewBuilder private var coverMenu: some View {
        if showsCoverButtons || isVoiceOverEnabled {
            HStack(spacing: 6) {
                Menu { coverMenuItems } label: { Text("Change Banner") }
                    .plainMenuLabel()
                    .modifier(CoverButtonLook())
                    .fixedSize()
                Button("Reposition", action: beginRepositioning)
                    .buttonStyle(.plain)
                    .modifier(CoverButtonLook())
                    .disabled(image == nil)
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .transition(.opacity)
        }
    }
    #else
    private var coverMenu: some View {
        Menu { coverMenuItems } label: {
            Color.clear.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Banner")
        .accessibilityHint("Shows Change Banner, Reposition and Remove")
    }
    #endif

    private func repositionControls(hiddenHeight: CGFloat) -> some View {
        VStack {
            Text(Self.repositionInstruction).font(.footnote.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 6)
                .background(.regularMaterial, in: Capsule())
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityLabel("Banner Position")
                .accessibilityValue((repositionedFocus ?? banner.verticalFocus).formatted(.percent.precision(.fractionLength(0))))
                .accessibilityHint("Moves the picture up and down")
                .accessibilityAdjustableAction { direction in
                    guard let repositionedFocus else { return }
                    self.repositionedFocus = CoverPosition.position(repositionedFocus, adjusted: direction, hiddenHeight: hiddenHeight)
                }
            Spacer()
            HStack(spacing: 8) {
                Spacer()
                repositionButton("Cancel") { finishRepositioning(saving: false) }
                repositionButton("Save Position") { finishRepositioning(saving: true) }.fontWeight(.semibold)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    #if os(macOS)
    private static let repositionInstruction = "Drag or Press ↑ and ↓ to Reposition"
    #else
    private static let repositionInstruction = "Drag to Reposition"
    #endif

    /// The capsule is the button's own, so a finger anywhere on it presses it.
    private func repositionButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).padding(.horizontal, 14).frame(minHeight: GraphiteChrome.minimumTarget)
                .background(.regularMaterial, in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.pressedFeedback)
    }

    private func finishRepositioning(saving: Bool) {
        pullPoints = 0
        // The controls take a key or a click until they have faded out.
        guard repositionedFocus != nil else { return }
        if saving, let repositionedFocus, abs(repositionedFocus - banner.verticalFocus) > 0.005 {
            actions.setCoverPosition(repositionedFocus)
            savedCount += 1
        }
        withAnimation(GraphiteMotion.animation(for: .control)) { repositionedFocus = nil }
    }

    private func load() async {
        guard let found = await actions.findPicture(banner.source) else { didFail = true; return }
        do {
            let loaded = try await ReadingCoverView.loadImage(of: found)
            guard !Task.isCancelled else { return }
            image = loaded
            didFail = false
        } catch {
            if !Task.isCancelled { didFail = true } // A cancelled wait for a decoding slot is no failure of the picture.
        }
    }
}

#if canImport(UIKit)
import UIKit

/// The header's host, a subview of the note's text view laid across its top (`MarkdownTextView.pageHeader`).
final class NotePageHeaderHost: UIHostingController<NotePageHeader> {
    static func make(session: MarkdownSession, actions: NoteAdditionActions, textView: MarkdownTextView) -> NotePageHeaderHost {
        let host = NotePageHeaderHost(rootView: header(session: session, actions: actions, textView: textView))
        host.view.backgroundColor = .clear
        host.sizingOptions = []
        host.safeAreaRegions = []
        return host
    }

    func update(session: MarkdownSession, actions: NoteAdditionActions, textView: MarkdownTextView) {
        rootView = Self.header(session: session, actions: actions, textView: textView)
    }

    private static func header(session: MarkdownSession, actions: NoteAdditionActions, textView: MarkdownTextView) -> NotePageHeader {
        NotePageHeader(session: session, actions: actions, layout: textView.pageHeaderLayout) { [weak textView] height in
            textView?.pageHeaderHeight = height
        }
    }
}
#endif

/// The small buttons over the Mac's cover: text on a material capsule, readable over any picture.
private struct CoverButtonLook: ViewModifier {
    func body(content: Content) -> some View {
        content.font(.callout.weight(.medium)).padding(.horizontal, 10).padding(.vertical, 4)
            .background(.regularMaterial, in: Capsule())
    }
}

extension View {
    /// A menu drawn as its label alone, without the Mac's button frame and arrow.
    func plainMenuLabel() -> some View {
        #if os(macOS)
        menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        #else
        buttonStyle(.plain)
        #endif
    }
}

#if os(macOS)
import AppKit

/// The header's host on the Mac, a subview of the note's text view laid across its top (`MarkdownMacTextView.pageLookHeader`).
final class NotePageHeaderMacHost: NSHostingView<NotePageHeader> {
    static func make(session: MarkdownSession, actions: NoteAdditionActions, textView: MarkdownMacTextView) -> NotePageHeaderMacHost {
        let host = NotePageHeaderMacHost(rootView: header(session: session, actions: actions, textView: textView))
        host.sizingOptions = []
        return host
    }

    func update(session: MarkdownSession, actions: NoteAdditionActions, textView: MarkdownMacTextView) {
        rootView = Self.header(session: session, actions: actions, textView: textView)
    }

    /// The column moved or the editor changed height, which happens without a SwiftUI update: the icon and the cover follow.
    func follow(_ layout: NotePageHeaderLayout) {
        guard rootView.layout != layout else { return }
        rootView = NotePageHeader(session: rootView.session, actions: rootView.actions, layout: layout, reportHeight: rootView.reportHeight)
    }

    /// The arrow over the cover and the icon, not the text's I-beam.
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .arrow)
    }

    private static func header(session: MarkdownSession, actions: NoteAdditionActions, textView: MarkdownMacTextView) -> NotePageHeader {
        NotePageHeader(session: session, actions: actions, layout: textView.pageHeaderLayout) { [weak textView] height in
            textView?.pageLookHeaderHeight = height
        }
    }
}
#endif
