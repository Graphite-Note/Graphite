/**
 * File: NotePresentation.swift
 * ----------------------------
 * Layer: UI
 * Description: One note presented as slides: its slides, each built by the reading view's builder off the main
 *              actor, the slide shown and the part of it shown when it is taller than the screen, the time since
 *              the presentation started, and the Pencil's tool on it.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// What a slide shows while its blocks are built, once they are, or why they could not be.
enum PresentedSlideContent {
    case building
    case built([RenderedBlock])
    /// The slide's blocks could not be built; the slide says so.
    case failed
}

/// The note's text, read once when the presentation starts, and the vault its slides are built in.
struct NotePresentationSource {
    let text: String
    let path: VaultPath
    /// The vault the slides are built in, as the reading view builds from it, so the presentation need not know the index.
    let vault: ReadingVault
    /// The reading view's settings that change how a slide is built (line breaks, colours, property types).
    let configuration: ReadingConfiguration
}

/// One note presented as slides (Docs/Present-a-note-todo.md). It reads the note's text once, when it starts,
/// and writes nothing: ink the person asks to keep is handed over when it ends (`keptInk`). Its slides are built in
/// order, the first at once, by the task it owns; `end()` cancels that task and releases the slides.
@MainActor @Observable
final class NotePresentation: Identifiable {
    /// The fixed shape every slide is laid out at, scaled to each screen, so the device and an external display
    /// show the same layout and the Pencil's marks land on the same words (decision 3).
    nonisolated static let canvasSize = CGSize(width: 1280, height: 720)
    /// The text size slides are built and laid out at, on `canvasSize`.
    nonisolated static let slideTextSize: Double = 32

    let id = UUID()
    /// The note's name, shown in the presenter's view.
    let title: String
    let root: URL
    /// Whether the note's vault is set to "Right-to-left".
    private(set) var runsFromRightToLeft = false
    private(set) var slides: [PresentedSlideContent]
    private(set) var position: SlidePosition
    /// The part of the slide shown when it is taller than its canvas, from its top (`SlideParts`). `Int.max`
    /// after a move back: the slide shows its last part, whatever its screen finds that to be.
    private(set) var requestedPart = 0
    /// How the shown slide fits its canvas, as its screen last laid it out, and which slide that was.
    private var recordedParts: (slideIndex: Int, parts: SlideParts)?
    /// When the presentation started, on `clock`.
    let startedAt: Duration
    let clock: any ApplicationClock
    /// Counts the moves between slides, so the slide number shows for a moment after each one.
    private(set) var moveCount = 0
    /// Counts the moves between the parts of one tall slide, which glide.
    private(set) var partMoveCount = 0
    /// The speed a drag let the slide go at, relative to the way left (`GestureMotion.relativeVelocity`); nil when the last
    /// move was a key, a tap or a click.
    private(set) var releaseVelocity: Double?
    /// How far a finger has dragged the slide.
    let slideDrag = SlideDrag()
    /// True once `end()` has run: the views that show the presentation close.
    private(set) var hasEnded = false
    /// Whether the slide is also shown on another display, which makes the device's screen the presenter's view.
    private(set) var hasAudienceDisplay = false
    private var buildTask: Task<Void, Never>?
    #if canImport(UIKit)
    /// The Pencil's marks on the slide, shown on every screen that shows it, cleared when the slide changes.
    let marks: PresentationMarks
    #endif
    /// The ink written on the slides so far, held until the presentation ends.
    private(set) var ink = PresentationInk()
    /// Whether the ink is kept in the note when the presentation ends; off for each talk until the person asks.
    var keepsInk = false
    /// The note presented and its slides, for the place of the ink kept.
    @ObservationIgnored private var presentedNote: (path: VaultPath, text: String, slides: [NoteSlide])?

    init(title: String, root: URL, slideCount: Int, clock: any ApplicationClock, pencil: PresentationPencilChoices) {
        self.title = title
        self.root = root
        slides = Array(repeating: .building, count: slideCount)
        position = SlidePosition(slideCount: slideCount)
        self.clock = clock
        startedAt = clock.now
        #if canImport(UIKit)
        marks = PresentationMarks(choices: pencil)
        #endif
    }

    /// A presentation of `source`'s slides, which start building at once.
    static func started(from source: NotePresentationSource, clock: any ApplicationClock, pencil: PresentationPencilChoices) -> NotePresentation {
        let slides = NoteSlides.slides(in: source.text)
        let presentation = NotePresentation(title: source.path.stem, root: source.vault.root, slideCount: slides.count, clock: clock, pencil: pencil)
        presentation.runsFromRightToLeft = source.configuration.runsFromRightToLeft
        presentation.presentedNote = (source.path, source.text, slides)
        presentation.startBuilding(slides, of: source)
        return presentation
    }

    var currentSlide: PresentedSlideContent? { slides.indices.contains(position.index) ? slides[position.index] : nil }
    var nextSlide: PresentedSlideContent? { position.nextIndex.map { index in slides[index] } }

    /// How many parts the shown slide is shown in: 1 until its screen has laid it out.
    var partCount: Int {
        guard let recordedParts, recordedParts.slideIndex == position.index else { return 1 }
        return recordedParts.parts.count
    }

    /// The part of the shown slide that is shown.
    var shownPart: Int { min(requestedPart, partCount - 1) }

    /// The part the shown slide's screens draw: what was asked for until a screen has laid the slide out, so a move back
    /// does not show the top of a tall slide first.
    var drawnPart: Int { recordedParts?.slideIndex == position.index ? shownPart : requestedPart }

    /// How the slide that is shown comes in: after a drag with the finger's speed, else the surface spring (none on the Mac).
    var turnAnimation: Animation? {
        releaseVelocity.map { velocity in GraphiteMotion.thrown(relativeVelocity: velocity) } ?? GraphiteMotion.commandAnimation(for: .surface)
    }

    /// Whether `move` leaves the shown slide rather than going to another part of it.
    func turnsSlide(_ move: SlideMove) -> Bool {
        switch move {
        case .next: shownPart + 1 >= partCount && position.nextIndex != nil
        case .previous: shownPart == 0 && position.index > 0
        case .first: position.index > 0
        case .last: position.nextIndex != nil
        }
    }

    /// Whether a move forward shows something new: the slide's next part or the next slide.
    var canMoveForward: Bool { shownPart + 1 < partCount || position.nextIndex != nil }

    /// Whether a move back shows something new: the slide's part before or the slide before.
    var canMoveBack: Bool { shownPart > 0 || position.index > 0 }

    /// Moves forward or back by a part of a slide taller than its canvas, then by a slide; the first and the
    /// last slide are shown from their top.
    func move(_ move: SlideMove, releaseVelocity: Double? = nil) {
        guard !hasEnded else { return }
        self.releaseVelocity = releaseVelocity
        let shownPart = shownPart
        switch move {
        case .next where shownPart + 1 < partCount:
            requestedPart = shownPart + 1
            partMoveCount += 1
        case .previous where shownPart > 0:
            requestedPart = shownPart - 1
            partMoveCount += 1
        case .next, .previous, .first, .last:
            let returnsToTop = (move == .first || move == .last) && shownPart > 0
            guard position.apply(move) || returnsToTop else { return }
            requestedPart = move == .previous ? Int.max : 0
        }
        moveCount += 1
        #if canImport(UIKit)
        marks.clear()
        #endif
    }

    #if canImport(UIKit)
    /// Draws a mark of the Pencil on every screen, and holds the ink of it. `slideWidth` is the slide's in the mark's points.
    func draw(_ mark: PresentationMark, slideWidth: CGFloat) {
        marks.draw(mark)
        guard !hasEnded, marks.tool == .fadingInk else { return }
        // A slide taller than its canvas is shown in parts: its ink is held at its place on the whole slide.
        let partTop = recordedParts?.slideIndex == position.index ? recordedParts?.parts.offset(ofPart: shownPart) ?? 0 : 0
        switch mark {
        case .begin(let point, let width):
            ink.beginStroke(at: CGPoint(x: point.x, y: point.y + partTop), width: width, color: marks.inkColor, onSlideAt: position.index,
                            slideWidth: slideWidth)
        case .extend(let point, let width):
            ink.extendStroke(to: CGPoint(x: point.x, y: point.y + partTop), width: width)
        case .end:
            ink.endStroke()
        case .dot:
            break
        }
    }
    #endif

    /// The ink to keep in the note, read before `end()`; nil when the person did not ask or wrote none.
    var keptInk: KeptPresentationInk? {
        guard keepsInk, !ink.isEmpty, let presentedNote else { return nil }
        let slides = presentedNote.slides.enumerated().compactMap { slideIndex, slide in
            ink.inkBySlide[slideIndex].map { slideInk in KeptPresentationInk.Slide(number: slideIndex + 1, noteRange: slide.noteRange, ink: slideInk) }
        }
        return KeptPresentationInk(notePath: presentedNote.path, noteText: presentedNote.text, slides: slides)
    }

    /// Records how the slide at `slideIndex` fits its canvas, as a screen showing the slide laid it out.
    func record(_ parts: SlideParts, ofSlideAt slideIndex: Int) {
        guard slideIndex == position.index, recordedParts?.slideIndex != slideIndex || recordedParts?.parts != parts else { return }
        recordedParts = (slideIndex, parts)
    }

    /// Records whether another display shows the slide, as displays connect and disconnect.
    func setAudienceDisplay(isShown: Bool) {
        guard hasAudienceDisplay != isShown else { return }
        hasAudienceDisplay = isShown
    }

    /// Ends the presentation: its building stops and its slides are released. The note is as it was.
    func end() {
        guard !hasEnded else { return }
        hasEnded = true
        buildTask?.cancel()
        buildTask = nil
        slides = []
        position = SlidePosition(slideCount: 0)
        requestedPart = 0
        recordedParts = nil
        ink = PresentationInk()
        #if canImport(UIKit)
        marks.clear()
        #endif
    }

    /// Builds each slide as the reading view builds a note, in order, off the main actor (`ReadingViewBuilder`).
    private func startBuilding(_ noteSlides: [NoteSlide], of source: NotePresentationSource) {
        let noteConfiguration = Self.slideConfiguration(from: source.configuration)
        buildTask = Task { [weak self] in
            for (slideIndex, noteSlide) in noteSlides.enumerated() {
                var configuration = noteConfiguration
                configuration.formulaMacros = noteSlide.formulaMacros
                let content: PresentedSlideContent
                do {
                    let build = try await source.vault.build(noteSlide.markdown, note: source.path, configuration: configuration)
                    content = .built(build.blocks)
                } catch is CancellationError {
                    return
                } catch {
                    content = .failed
                }
                guard let self, !Task.isCancelled else { return }
                self.slides[slideIndex] = content
            }
        }
    }

    /// The reading configuration a slide is built with: the note's own, at the slide's text size, without the
    /// properties panel and the inline title, which a slide does not show, and with its text in sections, so that only a
    /// table too wide for the slide is drawn smaller and not the paragraphs beside it (`NoteSlideCanvas`).
    static func slideConfiguration(from noteConfiguration: ReadingConfiguration) -> ReadingConfiguration {
        var configuration = noteConfiguration
        configuration.showsProperties = false
        configuration.inlineTitle = nil
        configuration.textSize = slideTextSize
        configuration.runsPluginPostProcessors = false
        configuration.usesReadableLineLength = false
        configuration.dividesMarkdownIntoSections = true
        return configuration
    }
}
