/**
 * File: AudioPositionBar.swift
 * ----------------------------
 * Layer: UI
 * Description: The thin position bar of a recording's inline player: it thickens while it is held, a sideways drag
 *              moves on from where it was taken and ticks at either end, a tap goes to the point tapped, and a swipe
 *              up or down scrolls the note.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// The arithmetic of scrubbing a recording.
enum AudioScrub {
    /// An end of the recording the position can reach.
    enum End: Equatable {
        case start, finish
    }

    /// Where a drag of `travel` points along a bar `width` points long puts a position that was at `startSeconds`.
    static func seconds(from startSeconds: Double, travel: Double, width: Double, duration: Double) -> Double {
        guard width > 0, duration > 0 else { return 0 }
        return min(max(startSeconds + travel / width * duration, 0), duration)
    }

    /// The end a position stands on; nil between the two.
    static func end(at seconds: Double, duration: Double) -> End? {
        guard duration > 0 else { return nil }
        if seconds <= 0 { return .start }
        return seconds >= duration ? .finish : nil
    }
}

/// The bar, drawn by SwiftUI and filling the space it is offered.
struct AudioPositionBar: View {
    let elapsedSeconds: Double
    let durationSeconds: Double
    let seek: (Double) -> Void
    /// A finger is on the bar, holding or dragging it.
    @State private var isHeld = false
    /// The position a drag took hold of, and the finger's travel at that moment.
    @State private var dragStart: (seconds: Double, travel: Double)?
    @State private var endFeel = AlignmentSnapFeel<AudioScrub.End>()
    @State private var endTickCount = 0

    private static let thickness: CGFloat = 4
    private static let heldThickness: CGFloat = 8

    var body: some View {
        GeometryReader { geometry in
            let playedFraction = durationSeconds > 0 ? min(max(elapsedSeconds / durationSeconds, 0), 1) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(.secondary.opacity(0.3))
                Capsule().fill(.tint).frame(width: geometry.size.width * playedFraction)
            }
            .frame(height: isHeld ? Self.heldThickness : Self.thickness)
            .animation(GraphiteMotion.animation(for: .control), value: isHeld)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .modifier(AudioScrubGestures(held: { isHeld = $0 }, moved: { travel in
                drag(by: travel, width: geometry.size.width)
            }, ended: {
                dragStart = nil
                isHeld = false
            }, tapped: { horizontalPosition in
                seek(AudioScrub.seconds(from: 0, travel: horizontalPosition, width: geometry.size.width, duration: durationSeconds))
            }))
        }
        .sensoryFeedback(HapticMoment.snap.sensoryFeedback, trigger: endTickCount)
    }

    private func drag(by travel: Double, width: Double) {
        let start = dragStart ?? (seconds: elapsedSeconds, travel: travel)
        if dragStart == nil {
            dragStart = start
            endFeel = AlignmentSnapFeel(startingAt: AudioScrub.end(at: elapsedSeconds, duration: durationSeconds))
        }
        let seconds = AudioScrub.seconds(from: start.seconds, travel: travel - start.travel, width: width, duration: durationSeconds)
        if endFeel.reach(AudioScrub.end(at: seconds, duration: durationSeconds)) { endTickCount += 1 }
        seek(seconds)
    }
}

/// On the iPhone and the iPad a drag starts only when it goes more across than up or down, so a scroll of the note that
/// begins on the bar scrolls it; the Mac's note scrolls by the wheel, so there a press goes to the pointer at once.
private struct AudioScrubGestures: ViewModifier {
    let held: (Bool) -> Void
    let moved: (_ travel: Double) -> Void
    let ended: () -> Void
    let tapped: (_ horizontalPosition: Double) -> Void

    func body(content: Content) -> some View {
        #if canImport(UIKit)
        content
            .gesture(AudioScrubPan(moved: { travel in held(true); moved(travel) }, ended: ended))
            // Both recognizers run together (`AudioScrubHold`'s delegate).
            .gesture(AudioScrubHold(held: held))
            .onTapGesture { location in tapped(location.x) }
        #else
        content.gesture(DragGesture(minimumDistance: 0)
            .onChanged { drag in
                held(true)
                tapped(drag.location.x)
            }
            .onEnded { _ in ended() })
        #endif
    }
}

#if canImport(UIKit)
/// A drag along the bar, which leaves an up or down swipe to the note.
private struct AudioScrubPan: UIGestureRecognizerRepresentable {
    let moved: (Double) -> Void
    let ended: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: moved(Double(recognizer.translation(in: recognizer.view).x))
        case .ended, .cancelled, .failed: ended()
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }
    }
}

/// A finger resting on the bar, told at once so the bar answers it; the note may still scroll from it.
private struct AudioScrubHold: UIGestureRecognizerRepresentable {
    let held: (Bool) -> Void
    private static let holdSeconds = 0.1

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = Self.holdSeconds
        recognizer.cancelsTouchesInView = false
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began: held(true)
        case .ended, .cancelled, .failed: held(false)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }
    }
}
#endif
