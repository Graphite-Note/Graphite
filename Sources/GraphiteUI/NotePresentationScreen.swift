/**
 * File: NotePresentationScreen.swift
 * ----------------------------------
 * Layer: UI
 * Description: The device's screen while a note is presented: the slide alone, or, while another display shows
 *              the slide, the presenter's view (this slide, the next one, the slide number and the time), with the
 *              keys and the corner controls that move, choose the Pencil's tool and end.
 *
 * Authors: Bahey Shalash
 * Version: 0.11
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// The device's screen during a presentation (decision 8): the slide full screen, or the presenter's view while
/// the slide is also on another display.
struct NotePresentationScreen: View {
    let presentation: NotePresentation
    /// Ends the presentation and closes what shows it.
    let end: () -> Void
    #if os(macOS)
    @FocusState private var hasKeyboardFocus: Bool
    #endif

    var body: some View {
        Group {
            if presentation.hasAudienceDisplay {
                PresenterView(presentation: presentation, end: end)
            } else {
                SlideAloneView(presentation: presentation, end: end)
            }
        }
        #if os(macOS)
        .focusable()
        .focusEffectDisabled()
        .focused($hasKeyboardFocus)
        .onKeyPress(phases: .down) { keyPress in
            guard let request = PresentationKeys.request(for: keyPress.key, modifiers: keyPress.modifiers) else { return .ignored }
            perform(request)
            return .handled
        }
        .onAppear { hasKeyboardFocus = true }
        #else
        // A UIKit responder takes the keys: SwiftUI's key focus made iOS raise the software keyboard over the slide.
        .background { PresentationKeyResponder(perform: perform).frame(width: 0, height: 0).accessibilityHidden(true) }
        #endif
        .persistentSystemOverlays(.hidden)
        #if canImport(UIKit)
        .statusBarHidden()
        #endif
        #if os(iOS)
        .background { PresentationSceneAccessory().frame(width: 0, height: 0).accessibilityHidden(true) }
        .background { ScreenAwakeWhileShown().frame(width: 0, height: 0).accessibilityHidden(true) }
        #endif
    }

    private func perform(_ request: PresentationRequest) {
        switch request {
        case .move(let move): presentation.move(move)
        case .end: end()
        }
    }
}

/// The slide shown on the device, with what touches it: the Pencil's marks and a finger's moves on the iPad and
/// the iPhone, a click forward on the Mac.
struct PresentedSlide: View {
    let presentation: NotePresentation
    var canvasShape = SlideCanvasShape.widescreen
    /// Where controls are drawn over the slide, in global coordinates: their touches are not the slide's.
    var controlRegions: [CGRect] = []
    #if canImport(UIKit)
    @AppStorage(PDFAnnotationPreferenceKey.drawsWithFinger) private var drawsWithFinger = PageWritingInput.current.drawsWithFingerByDefault
    #endif

    var body: some View {
        SlidePager(presentation: presentation, canvasShape: canvasShape)
            #if canImport(UIKit)
            .overlay {
                PresentationTouchSurface(presentation: presentation, drawsWithFinger: drawsWithFinger, idleClock: presentation.clock,
                                         canvasShape: canvasShape, controlRegions: controlRegions)
            }
            #else
            .contentShape(Rectangle())
            .onTapGesture { presentation.move(.next) }
            #endif
    }
}

/// The slide full screen, with the slide number shown for a moment after each move and a corner of controls
/// that stays faint. With no other display to match, the slide takes an upright screen's shape.
private struct SlideAloneView: View {
    let presentation: NotePresentation
    let end: () -> Void
    /// Where the corner controls are, so the slide's touches leave them their taps.
    @State private var cornerControlsFrame = CGRect.null

    var body: some View {
        PresentedSlide(presentation: presentation, canvasShape: .fitsUprightScreen,
                       controlRegions: cornerControlsFrame.isNull ? [] : [cornerControlsFrame.insetBy(dx: -8, dy: -8)])
            .ignoresSafeArea()
            .overlay(alignment: .topTrailing) {
                PresentationCornerControls(presentation: presentation, end: end)
                    .onGeometryChange(for: CGRect.self) { proxy in proxy.frame(in: .global) } action: { frame in cornerControlsFrame = frame }
                    .padding(12)
            }
            .overlay(alignment: .bottom) {
                SlideNumberFlash(presentation: presentation)
                    .padding(.bottom, 20)
            }
    }
}

/// The slide number, "3 of 12", shown for a moment after each move.
private struct SlideNumberFlash: View {
    let presentation: NotePresentation
    @State private var isShown = false
    /// How long the number stays after a move.
    static let shownDuration = Duration.milliseconds(1500)

    var body: some View {
        Text(PresentationSlideNumber.text(for: presentation.position))
            .font(.callout.monospacedDigit())
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.regularMaterial, in: Capsule())
            .opacity(isShown ? 1 : 0)
            .animation(GraphiteMotion.animation(for: .surface), value: isShown)
            .accessibilityHidden(!isShown)
            .task(id: presentation.moveCount) {
                guard presentation.moveCount > 0 else { return }
                isShown = true
                do { try await presentation.clock.sleep(for: Self.shownDuration) } catch { return } // A newer move shows it again.
                isShown = false
            }
    }
}

/// "3 of 12", the slide shown and how many there are.
enum PresentationSlideNumber {
    static func text(for position: SlidePosition) -> String {
        position.slideCount == 0 ? "No slides" : "\(position.index + 1) of \(position.slideCount)"
    }
}

/// The controls in the corner of the slide: the Pencil's tool on the iPad, and End. Faint until a pointer, the Pencil or
/// a finger is on them, so the audience sees the slide, and faint again a moment after.
private struct PresentationCornerControls: View {
    let presentation: NotePresentation
    let end: () -> Void
    /// Whether a pointer or a hovering Pencil is over the controls.
    @State private var isHovered = false
    /// Whether a finger is down on them.
    @GestureState private var isTouched = false
    /// Full strength, held for a moment after the hover or the touch ends.
    @State private var isBright = false
    private static let brightDuration = Duration.milliseconds(1500)

    var body: some View {
        HStack(spacing: 8) {
            #if os(iOS)
            PresentationPencilMenu(presentation: presentation)
            #endif
            Button("End Presentation", systemImage: "xmark", action: end)
                .help("End Presentation")
                .labelStyle(.iconOnly)
                .keyboardShortcut(.cancelAction)
        }
        .buttonStyle(.bordered)
        .opacity(isBright ? 1 : 0.55)
        .animation(GraphiteMotion.spring(for: .control), value: isBright)
        .onHover { isOver in isHovered = isOver }
        .simultaneousGesture(DragGesture(minimumDistance: 0).updating($isTouched) { _, isDown, _ in isDown = true })
        .task(id: isHovered || isTouched) {
            guard !isHovered, !isTouched else {
                isBright = true
                return
            }
            guard isBright else { return }
            do { try await presentation.clock.sleep(for: Self.brightDuration) } catch { return } // Hovered or touched again.
            isBright = false
        }
    }
}

/// The presenter's view while another display shows the slide: this slide large, where the Pencil draws, with
/// the next slide, the slide number, the time since the presentation started and the controls. Beside the slide
/// on a wide screen, under it on a tall one (an iPad or an iPhone held upright).
private struct PresenterView: View {
    let presentation: NotePresentation
    let end: () -> Void
    /// The width of the column beside the slide on a wide screen.
    static let sideColumnWidth: CGFloat = 320

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.height > proxy.size.width {
                VStack(alignment: .leading, spacing: 20) {
                    PresenterSlideFrame(presentation: presentation, content: presentation.currentSlide, isTouched: true)
                    HStack(alignment: .top, spacing: 20) {
                        NextSlidePreview(presentation: presentation)
                        PresenterStatus(presentation: presentation)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Spacer(minLength: 0)
                    PresenterButtons(presentation: presentation, end: end)
                }
            } else {
                HStack(alignment: .top, spacing: 20) {
                    PresenterSlideFrame(presentation: presentation, content: presentation.currentSlide, isTouched: true)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    VStack(alignment: .leading, spacing: 14) {
                        NextSlidePreview(presentation: presentation)
                        PresenterStatus(presentation: presentation)
                        Spacer(minLength: 0)
                        PresenterButtons(presentation: presentation, end: end)
                    }
                    .frame(width: Self.sideColumnWidth)
                }
            }
        }
        .padding(20)
        .background(.background.secondary)
    }
}

/// A slide in the presenter's view at the slide's own proportions, edged so a white slide shows on the view's
/// ground. The current slide takes the Pencil and the moves (`isTouched`); the next one is only shown.
private struct PresenterSlideFrame: View {
    let presentation: NotePresentation
    let content: PresentedSlideContent?
    let isTouched: Bool

    var body: some View {
        Group {
            if isTouched {
                PresentedSlide(presentation: presentation)
            } else {
                NoteSlideView(content: content, root: presentation.root, runsFromRightToLeft: presentation.runsFromRightToLeft,
                              slideIndex: presentation.position.index + 1)
            }
        }
        .aspectRatio(NotePresentation.canvasSize.width / NotePresentation.canvasSize.height, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.separator) }
    }
}

/// The next slide, smaller, or the end of the presentation after the last one.
private struct NextSlidePreview: View {
    let presentation: NotePresentation

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Next").font(.headline).foregroundStyle(.secondary)
            if let nextSlide = presentation.nextSlide {
                PresenterSlideFrame(presentation: presentation, content: nextSlide, isTouched: false)
            } else {
                Text("End of the presentation").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .aspectRatio(NotePresentation.canvasSize.width / NotePresentation.canvasSize.height, contentMode: .fit)
            }
        }
    }
}

/// The slide number and the time since the presentation started.
private struct PresenterStatus: View {
    let presentation: NotePresentation

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(PresentationSlideNumber.text(for: presentation.position))
                .font(.title2.monospacedDigit())
            PresentationElapsedTimeText(presentation: presentation)
                .font(.system(size: 44, weight: .medium).monospacedDigit())
        }
    }
}

/// The time since the presentation started, every second.
private struct PresentationElapsedTimeText: View {
    let presentation: NotePresentation

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            Text(PresentationElapsedTime.text(for: presentation.clock.now - presentation.startedAt))
                .accessibilityLabel("Time since the start")
        }
    }
}

/// Back, Forward, the Pencil's tool and End in the presenter's view.
private struct PresenterButtons: View {
    let presentation: NotePresentation
    let end: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button("Previous Slide", systemImage: "chevron.left") { presentation.move(.previous) }
                .help("Previous Slide")
                .disabled(!presentation.canMoveBack)
            Button("Next Slide", systemImage: "chevron.right") { presentation.move(.next) }
                .help("Next Slide")
                .disabled(!presentation.canMoveForward)
            #if os(iOS)
            PresentationPencilMenu(presentation: presentation)
            #endif
            Spacer(minLength: 0)
            Button("End", systemImage: "xmark", role: .cancel, action: end)
                .help("End Presentation")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.bordered)
        .controlSize(.large)
    }
}

#if os(iOS)
/// The Pencil's tool on a slide, the laser or fading ink, and the ink's colour; a choice is kept on the device for
/// the next presentation. Keeping the ink in the note is asked for in each talk, also after the ink was written.
private struct PresentationPencilMenu: View {
    let presentation: NotePresentation
    @AppStorage(PresentationPencilTool.preferenceKey) private var storedTool = PresentationPencilTool.laser
    @AppStorage(PresentationInkColor.preferenceKey) private var storedInkColor = PresentationInkColor.red
    /// The view the colour picker of Other Color… points at.
    @State private var otherColorAnchor = OtherColorPickerAnchor.Holder()

    var body: some View {
        let marks = presentation.marks
        Menu {
            Picker("Apple Pencil", selection: Binding(get: { marks.tool }, set: { tool in marks.choose(tool); storedTool = tool })) {
                ForEach(PresentationPencilTool.allCases) { tool in
                    Label { Text(tool.title) } icon: { tool.image }.tag(tool)
                }
            }
            if marks.tool == .fadingInk {
                Picker("Ink Colour", selection: Binding(get: { marks.inkColor }, set: { color in marks.choose(color); storedInkColor = color })) {
                    ForEach(PresentationInkColor.presets.contains(marks.inkColor) ? PresentationInkColor.presets
                            : PresentationInkColor.presets + [marks.inkColor]) { color in
                        Label(color.title, systemImage: "circle.fill").tint(color.color).tag(color)
                    }
                }
                Button("Other Color…", systemImage: "paintpalette") { pickOtherInkColor(startingHex: marks.inkColor.hex) }
            }
            if marks.tool == .fadingInk || !presentation.ink.isEmpty {
                Toggle(isOn: Binding(get: { presentation.keepsInk }, set: { keepsInk in presentation.keepsInk = keepsInk })) {
                    Text("Keep Ink in Note")
                    Text("Saved under each slide at the end")
                    Image(systemName: "square.and.arrow.down")
                }
            }
        } label: {
            Label { Text("Apple Pencil: \(marks.tool.title)") } icon: { marks.tool.image }
                .labelStyle(.iconOnly)
        }
        .background { OtherColorPickerAnchor(holder: otherColorAnchor) }
    }

    /// Any colour for the fading ink, through the system colour picker pointing at the menu's button; kept on the device
    /// as the menu's other colours are.
    private func pickOtherInkColor(startingHex: String) {
        guard let view = otherColorAnchor.view else { return }
        let marks = presentation.marks
        OtherColorPicker.present(from: view, pointingAt: view.bounds, title: "Ink Colour", startingHex: startingHex) { [storedInkColor = $storedInkColor] hex in
            guard let picked = PresentationInkColor(rawValue: hex) else { return }
            marks.choose(picked)
            storedInkColor.wrappedValue = picked
        }
    }
}
#endif
