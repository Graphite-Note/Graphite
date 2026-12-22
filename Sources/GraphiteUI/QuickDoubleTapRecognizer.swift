/**
 * File: QuickDoubleTapRecognizer.swift
 * ------------------------------------
 * Layer: UI
 * Description: A double tap that gives up soon after its first tap, so a single tap that waits for it acts without a
 *              noticeable delay.
 *
 * Authors: Bahey Shalash
 * Version: 0.01
 * Date: 21/12/2026
 */

#if canImport(UIKit)
import UIKit
import GraphiteCore

/// The system's double tap waits about 350 ms for its second tap, and a tap that means something else once no second one
/// comes waits with it. This one waits `secondTapWait`, the pace of a deliberate double tap.
final class QuickDoubleTapRecognizer: UITapGestureRecognizer {
    static let secondTapWait = Duration.milliseconds(220)
    /// Where a double tap means something, in the recognizer's view; a touch elsewhere is never its first tap.
    var isInReach: ((CGPoint) -> Bool)?
    var clock: any ApplicationClock = LiveApplicationClock()
    private var givingUp: Task<Void, Never>?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        numberOfTapsRequired = 2
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        givingUp?.cancel()
        guard let touch = touches.first, isInReach?(touch.location(in: view)) ?? true else { return state = .failed }
        super.touchesBegan(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        guard state == .possible else { return }
        givingUp = Task { [weak self, clock] in
            do { try await clock.sleep(for: Self.secondTapWait) } catch { return } // The second tap came.
            guard let self, state == .possible else { return }
            state = .failed
        }
    }

    override func reset() {
        super.reset()
        givingUp?.cancel()
        givingUp = nil
    }
}
#endif
