# Button help and the getting-started tour: TODO

Created: 2026-12-18.

Status: built 2026-12-19 and checked in the iPhone and iPad simulators. The Mac has the tooltips; its tour is off until it is checked there. Issues: [#439](https://github.com/Graphite-Note/Graphite/issues/439) and [#440](https://github.com/Graphite-Note/Graphite/issues/440), one per section.

## Request

Request of 2026-12-18: "when a user holds for a long time on a button we show it what the button means", and "when they first install the app we should have a mini tutorial like how apple does it with the arrows and text like here when u click here that is reading you can edit here live preview etc etc like just a mini getting started thing".

## What is there today

- The welcome tour (`WelcomeTour`, `WelcomeTourCopy`, `WelcomeTourPhoneCopy`) is pages that swipe sideways, with drawings or screenshots of the app. It shows what Graphite is and, on the iPhone, chooses a vault. It never points at the real buttons.
- The iPad's one-time hints (`InteractionHint`, Docs/iPad-interaction-todo.md section 5) teach a gesture at the moment it helps: a Pencil hovering, a PDF, a pointer on a link, a hardware keyboard. They are not about buttons.
- A long press on a button shows nothing, except at the accessibility text sizes, where some bar buttons show the system's large content viewer (their name, large, with no explanation). Buttons have VoiceOver labels and a few have hints. The Mac and an iPad with a pointer show `.help` text where it was given, mostly just the button's name.

## Decisions

1. **One sentence per button, written once** (`ControlExplanation`). The same words are the bubble that a long press shows, the hover tooltip (`.help`) on the Mac and on an iPad with a pointer, and the VoiceOver hint. (default, 2026-12-18)
2. **A long press shows the bubble; letting go does not press the button.** This is how the system's large content viewer behaves. Sliding the finger to another button while holding explains that one instead. The bubble stays for a moment after the finger lifts so it can be read, and the next touch anywhere takes it away. (default, 2026-12-18)
3. **A button whose long press already does something keeps it**: Back's history, menus that open on a press, context menus. Those buttons get only the hover tooltip and the VoiceOver hint. (default, 2026-12-18)
4. **At the accessibility text sizes the system's large content viewer stays**, and Graphite's bubble steps aside, so a long press never shows both. (default, 2026-12-18)
5. **The tour uses Apple's TipKit**: popovers with an arrow, attached to the real controls, in the system's look, with VoiceOver and Dynamic Type, on the iPhone, the iPad and the Mac alike. TipKit is part of the system and adds nothing to the app’s size (Docs/iPad-interaction-todo.md item 15). (default, 2026-12-18)
6. **The tour starts the first time a note is on the screen**, after the welcome tour, once per device. It names the three views first (Reading, Live Preview, Source), then the bar's main buttons, and ends by saying that holding any button explains it. Each step has Next; Skip Tour, or the popover's close button, ends the whole tour. A step whose control is not on the screen waits for it. (default, 2026-12-18)
7. **Settings › General shows the tour again**, beside Welcome Tour. The iPad's hints wait while the tour runs. Settings closes first and the tour starts a moment later, so its first popover points at the note and not at the sheet over it. (default, 2026-12-18; the closing added 2026-12-19)
8. **No Inspector step on the iPad and the Mac.** The Inspector and Draw buttons are drawn by the system as bar buttons: a TipKit popover cannot attach to them, so the tour stalled at that step, and a long press on them already opens what they open. They keep the hover tooltip and the VoiceOver hint only; the tour goes from Source to the last step. A tour left at a step the device does not have moves on to the device's next step. (2026-12-19, found in the iPad simulator)

## 1. Hold a button to see what it does

Issue: [#439](https://github.com/Graphite-Note/Graphite/issues/439)

- [x] `ControlExplanation`: a title and one sentence for each of the main controls: the three views, Add, Links and Outline, Back's neighbour Files, Draw, Undo, Redo, the phone's bottom bar (Links, Find Note, tabs, New Note) and the phone's keyboard bar (Attach, Commands, Link to Note, Undo, Redo, Format, Blocks). Done 2026-12-19: `ControlExplanation.swift` (17 entries, `View.explained`); the keyboard bar's Text Style button is titled Format, as VoiceOver names it. Tests: `ControlExplanationTests` (every entry has a title and one sentence, the three views' titles).
- [x] A long press of half a second on one of them shows a bubble with an arrow beside the button, with a light haptic, and does not press it; sliding to another explained button explains that one; the bubble leaves a moment after the lift or at the next touch. SwiftUI buttons and UIKit buttons (the keyboard bar) both. Done 2026-12-19: `ControlExplanations` (one recognizer per window, receiving only touches on explained buttons; when the bubble shows it cancels the touch's other recognizers, which is what keeps SwiftUI's button from firing on the lift), `ControlExplanationBubble`, `ControlExplanationPlacement`. A button covered by something else, or whose UIKit menu opens on a press, is skipped. Checked by finger in the simulators: holding Source in Reading, Reading in Live Preview, New Note and the keyboard bar's Format showed the bubble and changed nothing; a tap still switched the view.
- [x] The same sentence is the VoiceOver hint and, on the Mac and with an iPad pointer, the hover tooltip. Done 2026-12-19: `explained` sets `.help` and `.accessibilityHint`; the keyboard bar's UIKit buttons get `accessibilityHint` and `toolTip`; the Inspector button keeps its own tooltip with its shortcut and gets the hint.
- [x] Tests of the catalogue and of the bubble's placement (never off the screen, never over the button). Done 2026-12-19: `ControlExplanationTests` (a top-bar button gets the bubble below it, a bottom-bar button above it, a button at the screen's edge keeps the bubble inside the margins and the arrow on the bubble, a narrow screen narrows it).
- [ ] ~~A hosted test that a long press shows the bubble and runs no action while a tap still runs it.~~ Dropped 2026-12-19: synthesized touches in hosted tests do not reach SwiftUI buttons (they need `accessibilityActivate`), so such a test would not see the bug it is for; the press was checked by finger in the simulators instead (item above).
- [x] Checked in the iPhone and iPad simulators: the view control, the bottom bar and the keyboard bar, light and dark. Done 2026-12-19: iPhone 27.2 simulator (view control, New Note, keyboard bar's Format), iPad 27.2 simulator (view control in light and dark). The bubble got a hairline edge and a stronger shadow after the first look, where it was faint on a white page.

## 2. The getting-started tour

Issue: [#440](https://github.com/Graphite-Note/Graphite/issues/440)

- [x] TipKit configured at launch (not in a launch that hosts tests). One tip per step, shown in order: Reading, Live Preview, Source, then Find Note and New Note (iPhone), and a last step saying that holding any button explains it (on the Mac: resting the pointer on it). Done 2026-12-19: `GettingStartedTour.configure()` in `GraphiteApp.init` for normal launches, `GettingStartedSteps.swift`, `GettingStartedTip` (one TipKit parameter holds the step). Links and Outline dropped from the iPad and the Mac (decision 8). Tests: `ControlExplanationTests` (the steps per device, Next's order, a stored step the device lacks moving on, Mac and touch wording).
- [x] It starts the first time a note shows, after the welcome tour; Next moves on, Skip Tour and the close button end it; it never shows again on that device. Done 2026-12-19: checked in the iPhone simulator (all six steps with Next, Done, not shown again after relaunching) and the iPad simulator (Reading to the last step, the close button ending the tour).
- [x] Settings › General › Getting Started Tour shows it again from the first step. The iPad's hints do not show while it runs. Done 2026-12-19: `GettingStartedTourButton` in About, `showAgainOnceSettingsClose`; `InteractionHintPresenter` waits while `GettingStartedTour.isRunning`. Checked in the iPad simulator: Settings closed and the Reading step showed on the note.
- [x] Tests of the steps' order and of Skip; screenshots of each step in the iPhone and iPad simulators. Done 2026-12-19: `ControlExplanationTests` (order, Next, Skip and Done ending the tour, `finished` naming no step); screenshots of the six iPhone steps and the iPad's first and last steps.
- [ ] The tour on the Mac: turned off there for now (`GettingStartedTour.configure` returns on macOS) until the view control's popovers in the window's toolbar and the last step's wording are looked at; then turned on. The Mac's tooltips are on.
