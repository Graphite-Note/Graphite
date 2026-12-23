/**
 * File: GuideVideoScene.swift
 * ---------------------------
 * Layer: Tests
 * Description: A scene of the Guide's videos as written in Guide/Videos: what is open when it starts and the steps a hand
 *              takes in it, for the iPad and the iPhone.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

#if os(iOS)
import CoreGraphics
import Foundation

/// One of the Guide's videos (`Guide/Videos/<topic>.json`, Docs/Guide-videos-todo.md section 2). The steps are data, not
/// test code, so a scene is changed and recorded again without building the app again; `scripts/guide-videos.py` reads the
/// same file for the clip's title and for the source files its scene shows.
struct GuideVideoScene: Decodable {
    struct Performance: Decodable {
        /// The file open when the scene starts; nil for the file list alone on the iPhone.
        var opens: String?
        /// `reading`, `livePreview` or `source`, for a scene that starts in a note.
        var view: String?
        /// Folders of the file list open when the scene starts.
        var folders: [String]?
        /// Notes the scene needs beside the guide's own, by path: such as the note an earlier lesson made.
        var notes: [String: String]?
        /// Steps taken before the recording starts.
        var preparation: [GuideVideoStep]?
        var steps: [GuideVideoStep]
    }

    let topic: String
    let ipad: Performance?
    let iphone: Performance?
}

/// One thing a hand does in a scene. Each step in the file has one action; `seconds` belongs to some of them, and `say` to any.
struct GuideVideoStep: Decodable {
    var tap: GuideVideoTarget?
    var doubleTap: GuideVideoTarget?
    var hold: GuideVideoTarget?
    /// A finger from the first target through the others.
    var drag: [GuideVideoTarget]?
    /// Text typed a letter at a time where the cursor is.
    var type: String?
    /// `return` or `delete`.
    var key: String?
    var wait: Double?
    var waitFor: GuideVideoTarget?
    /// Strokes of a pen, each a line of points, in points from `origin`.
    var draw: Drawing?
    /// Opens a file as a tap in the file list would, for a preparation.
    var open: String?
    /// Puts the cursor after this text of the note, for a preparation.
    var cursorAfter: String?
    /// Writes what is on screen, for a rehearsal: every element whose label holds this text.
    var list: String?

    /// How long a hold or a drag lasts.
    var seconds: Double?
    /// The words under the picture from this step on, until the next step with words (`scripts/guide-videos.py` draws them).
    var say: String?
    /// How long a drag's finger rests where it lands before it moves.
    var restSeconds: Double?

    struct Drawing: Decodable {
        let origin: GuideVideoTarget
        let strokes: [[[Double]]]
        /// How long one stroke takes for every 100 points of its length.
        var secondsPerHundredPoints: Double?
    }
}

/// A place on the screen, found by what is there.
struct GuideVideoTarget: Decodable {
    /// The accessibility label, whole.
    var label: String?
    /// The start of the accessibility label.
    var labelStart: String?
    /// Text of the open note in Live Preview or Source: its middle, or its end with `edge` `end`.
    var text: String?
    /// A place in the window, from 0 to 1 across and down.
    var point: [Double]?
    /// Which of the elements that match, from the top left; the first when nil, the last when -1.
    var occurrence: Int?
    /// Points to the right of and below the place found.
    var offset: [Double]?
    /// Where in the element: `leading`, `trailing` or `end` (the end of a text); its middle when nil.
    var edge: String?
}

/// When each step of a scene started and where its finger landed, in seconds from the recording's start and in points of the
/// screen: `scripts/guide-videos.py` puts the scene's words and the zooms at these places of the recording.
@MainActor
final class GuideVideoTimes {
    private struct Moment: Encodable {
        let step: Int
        let seconds: Double
        var x: Double?
        var y: Double?
    }

    private struct File: Encodable {
        let width: Double
        let height: Double
        let steps: [Moment]
        let touches: [Moment]
    }

    private let start = ContinuousClock.now
    private var steps: [Moment] = []
    private var touches: [Moment] = []

    func stepStarts(_ index: Int) { steps.append(Moment(step: index, seconds: seconds)) }

    /// A finger landed at `point`, in the step started last.
    func fingerLands(at point: CGPoint) {
        guard let step = steps.last?.step else { return }
        touches.append(Moment(step: step, seconds: seconds, x: point.x, y: point.y))
    }

    func write(to path: String, screen: CGSize) throws {
        let file = File(width: screen.width, height: screen.height, steps: steps, touches: touches)
        try JSONEncoder().encode(file).write(to: URL(fileURLWithPath: path))
    }

    private var seconds: Double { (ContinuousClock.now - start) / .seconds(1) }
}

enum GuideVideoError: Error {
    case sceneNotFound(String)
    case targetNotFound(String)
    case nothingAtPoint(CGPoint)
    case nothingToTypeIn
    case stepWithoutAction
}
#endif
