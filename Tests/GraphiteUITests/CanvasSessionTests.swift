import XCTest
import CoreGraphics
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// An open canvas driven the way its gestures drive it, in view coordinates: what each
/// touch changes on the board, what is saved to the file, and what Undo gives back.
@MainActor
final class CanvasSessionTests: XCTestCase {
    private var vault: URL!
    private var store: VaultStore!
    private var canvasPath: VaultPath!
    /// The device's preferences as the sessions of this test see them: a suite of its own, so
    /// snapping changed by another test process never reaches this one.
    private var deviceDefaults: UserDefaults!
    private let viewSize = CGSize(width: 1000, height: 800)

    /// Two text cards side by side, a file card below them, a group around the first two,
    /// and a connection, in Obsidian's layout, with a key Graphite does not know.
    private let board = "{\n\t\"nodes\":[\n"
        + "\t\t{\"id\":\"9000000000000001\",\"type\":\"group\",\"x\":-40,\"y\":-60,\"width\":760,\"height\":320,\"label\":\"Topic\"},\n"
        + "\t\t{\"id\":\"1000000000000001\",\"type\":\"text\",\"text\":\"First\",\"x\":0,\"y\":0,\"width\":250,\"height\":200},\n"
        + "\t\t{\"id\":\"1000000000000002\",\"type\":\"text\",\"text\":\"Second\",\"x\":400,\"y\":0,\"width\":250,\"height\":200,\"color\":\"2\",\"plugin\":{\"keep\":1}},\n"
        + "\t\t{\"id\":\"1000000000000003\",\"type\":\"file\",\"file\":\"Notes/Note.md\",\"x\":0,\"y\":400,\"width\":400,\"height\":300}\n"
        + "\t],\n\t\"edges\":[\n"
        + "\t\t{\"id\":\"2000000000000001\",\"fromNode\":\"1000000000000001\",\"fromSide\":\"right\",\"toNode\":\"1000000000000002\",\"toSide\":\"left\"}\n"
        + "\t]\n}"

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "CanvasSession", for: self).root
        canvasPath = try VaultPath("Boards/Board.canvas")
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("Boards"), withIntermediateDirectories: true)
        try Data(board.utf8).write(to: vault.appendingPathComponent(canvasPath.rawValue))
        store = VaultStore(root: vault)
        deviceDefaults = try IsolatedDeviceState.make(prefix: "CanvasSessionTests", for: self).preferences
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: vault)
    }

    private func openSession(isWriting: Bool = true) async throws -> CanvasSession {
        let session = try CanvasSession(path: canvasPath, snapshot: try await store.read(canvasPath), store: store, clock: ManualClock(),
                                        deviceDefaults: deviceDefaults) { _ in }
        session.viewSize = viewSize
        session.isWriting = isWriting
        return session
    }

    private func fileText() throws -> String {
        try String(contentsOf: vault.appendingPathComponent(canvasPath.rawValue), encoding: .utf8)
    }

    private func viewCenter(of identifier: String, in session: CanvasSession) throws -> CGPoint {
        let node = try XCTUnwrap(session.file.node(withIdentifier: identifier))
        let frame = session.viewport.viewFrame(forBoardFrame: node.frame)
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    /// A one-finger drag from `start` by `translation`, in view points, in a few steps.
    private func drag(_ session: CanvasSession, from start: CGPoint, by translation: CGSize) {
        session.beginDrag(atViewPoint: start)
        for step in 1...4 {
            let fraction = CGFloat(step) / 4
            let partial = CGSize(width: translation.width * fraction, height: translation.height * fraction)
            session.continueDrag(translation: partial, atViewPoint: CGPoint(x: start.x + partial.width, y: start.y + partial.height))
        }
        session.endDrag()
    }

    // MARK: Viewing

    func testACanvasOpensShowingAllOfItAndLookingNeverWritesTheFile() async throws {
        let modificationDate = try FileManager.default.attributesOfItem(atPath: vault.appendingPathComponent(canvasPath.rawValue).path)[.modificationDate] as? Date
        let session = try await openSession(isWriting: false)
        let viewBounds = CGRect(origin: .zero, size: viewSize)
        for node in session.file.nodes {
            XCTAssertTrue(viewBounds.contains(session.viewport.viewFrame(forBoardFrame: node.frame)), "\(node.id) is in view after opening")
        }
        // Looking around: panning, zooming, tapping, double tapping, zooming to fit.
        var viewport = session.viewport
        viewport.pan(byViewTranslation: CGSize(width: 120, height: -40))
        viewport.zoom(by: 1.7, around: CGPoint(x: 300, y: 300))
        session.viewport = viewport
        session.tap(atViewPoint: try viewCenter(of: "1000000000000001", in: session))
        XCTAssertEqual(session.focusedNodeIdentifier, "1000000000000001", "A tap in Read lets that card's content scroll.")
        session.doubleTap(atViewPoint: try viewCenter(of: "1000000000000002", in: session))
        session.drag(from: CGPoint(x: 500, y: 500), by: CGSize(width: -200, height: 50))
        session.zoomToFit(animated: false)
        XCTAssertFalse(session.hasUnsavedChanges)
        try await session.save()
        XCTAssertEqual(try fileText(), board)
        let laterModificationDate = try FileManager.default.attributesOfItem(atPath: vault.appendingPathComponent(canvasPath.rawValue).path)[.modificationDate] as? Date
        XCTAssertEqual(laterModificationDate, modificationDate, "A canvas that is only looked at is never written.")
        XCTAssertTrue(session.file.nodes.allSatisfy { node in session.file.node(withIdentifier: node.id)?.frame == node.frame })
    }

    func testDraggingInReadPansTheBoardAndMovesNoCard() async throws {
        let session = try await openSession(isWriting: false)
        let before = session.viewport
        let cardCenter = try viewCenter(of: "1000000000000001", in: session)
        session.drag(from: cardCenter, by: CGSize(width: 80, height: 30))
        XCTAssertEqual(session.viewport.viewPoint(forBoardPoint: .zero).x, before.viewPoint(forBoardPoint: .zero).x + 80, accuracy: 0.001)
        XCTAssertEqual(session.viewport.viewPoint(forBoardPoint: .zero).y, before.viewPoint(forBoardPoint: .zero).y + 30, accuracy: 0.001)
        XCTAssertEqual(session.file.data, Data(board.utf8))
    }

    func testDoubleTappingACardInReadZoomsToIt() async throws {
        let session = try await openSession(isWriting: false)
        session.zoom(toNodeWithIdentifier: "1000000000000003", animated: false)
        let frame = session.viewport.viewFrame(forBoardFrame: try XCTUnwrap(session.file.node(withIdentifier: "1000000000000003")).frame)
        XCTAssertEqual(frame.midX, viewSize.width / 2, accuracy: 0.5)
        XCTAssertEqual(frame.midY, viewSize.height / 2, accuracy: 0.5)
        XCTAssertEqual(session.viewport.scale, 1, "A card smaller than the view is shown at its own size.")
    }

    func testCardsShowTheirContentOnlyWhenLegibleAndNeverTooMany() async throws {
        let session = try await openSession(isWriting: false)
        session.viewport = CanvasViewport(scale: 1, origin: CGPoint(x: -100, y: -100))
        XCTAssertEqual(Set(session.detailedNodes.map(\.id)), ["1000000000000001", "1000000000000002", "1000000000000003"], "Groups are drawn, not shown as cards.")
        session.viewport = CanvasViewport(scale: CanvasSession.minimumDetailScale / 2, origin: CGPoint(x: -100, y: -100))
        XCTAssertTrue(session.detailedNodes.isEmpty, "Far out, cards are drawn as plain shapes.")
        session.viewport = CanvasViewport(scale: 1, origin: CGPoint(x: 5_000, y: 5_000))
        XCTAssertTrue(session.detailedNodes.isEmpty, "Cards out of view are not shown.")

        let manyCards = (0..<500).map { cardIndex in
            "{\"id\":\"\(String(format: "%016x", cardIndex))\",\"type\":\"text\",\"text\":\"\(cardIndex)\",\"x\":\(cardIndex % 25 * 40),\"y\":\(cardIndex / 25 * 40),\"width\":30,\"height\":30}"
        }
        try Data(("{\"nodes\":[" + manyCards.joined(separator: ",") + "]}").utf8).write(to: vault.appendingPathComponent(canvasPath.rawValue))
        let crowded = try await openSession(isWriting: false)
        crowded.viewport = CanvasViewport(scale: 1, origin: .zero)
        XCTAssertEqual(crowded.detailedNodes.count, CanvasSession.maximumDetailedCardCount)
        XCTAssertTrue(crowded.detailedNodes.contains { node in node.frame.contains(CGPoint(x: 505, y: 405)) }, "The cards nearest the middle of the view show their content.")
    }

    /// A pinch past `minimumDetailScale` made every card in view in one frame, half a second on an iPad (2026-12-24). A board
    /// that follows the cards that wait gets a few a frame, the nearest the middle first.
    func testCardsComingIntoViewTogetherShowTheirContentAFewAFrame() async throws {
        let cards = (0..<12).map { cardIndex in
            "{\"id\":\"\(String(format: "%016x", cardIndex))\",\"type\":\"text\",\"text\":\"\(cardIndex)\",\"x\":\(cardIndex * 60),\"y\":0,\"width\":50,\"height\":50}"
        }
        try Data(("{\"nodes\":[" + cards.joined(separator: ",") + "]}").utf8).write(to: vault.appendingPathComponent(canvasPath.rawValue))
        let session = try CanvasSession(path: canvasPath, snapshot: try await store.read(canvasPath), store: store, clock: ManualClock(),
                                        deviceDefaults: deviceDefaults) { _ in }
        var boardFollows = true, askedCount = 0
        session.cardsWait = {
            askedCount += 1
            return boardFollows
        }
        session.viewSize = viewSize
        XCTAssertEqual(session.detailedNodes.count, 12, "An opening board shows every card at once.")

        let close = session.viewport
        var far = close
        far.scale = CanvasSession.minimumDetailScale / 2
        session.viewport = far
        XCTAssertTrue(session.detailedNodes.isEmpty)
        session.viewport = close
        XCTAssertGreaterThan(askedCount, 0, "The board is asked to follow.")
        XCTAssertTrue(session.detailedNodes.isEmpty, "The frame of the pinch makes no card.")
        XCTAssertTrue(session.showWaitingCards())
        let center = close.boardPoint(forViewPoint: CGPoint(x: viewSize.width / 2, y: viewSize.height / 2))
        let nearest = session.file.nodes.sorted { firstNode, secondNode in abs(firstNode.frame.midX - center.x) < abs(secondNode.frame.midX - center.x) }
        XCTAssertEqual(Set(session.detailedNodes.map(\.id)), Set(nearest.prefix(CanvasSession.cardsShownPerFrame).map(\.id)))
        var frameCount = 1
        while session.showWaitingCards(), frameCount < 100 { frameCount += 1 }
        XCTAssertEqual(session.detailedNodes, session.file.nodes, "All of them in the end, bottom first.")
        XCTAssertFalse(session.showWaitingCards(), "None waits any more.")

        boardFollows = false
        session.viewport = far
        session.viewport = close
        XCTAssertEqual(session.detailedNodes.count, 12, "A board that is gone does not follow: every card at once.")
        session.cardsWait = nil
        session.viewport = far
        session.viewport = close
        XCTAssertEqual(session.detailedNodes.count, 12, "The Mac's board does not ask for it: every card at once.")
    }

    // MARK: Moving and resizing

    func testDraggingACardMovesItOnTheGridSavesOnlyItsPositionAndUndoes() async throws {
        let session = try await openSession()
        session.viewport = CanvasViewport(scale: 1, origin: CGPoint(x: -100, y: -100))
        session.snapsToObjects = false
        drag(session, from: try viewCenter(of: "1000000000000001", in: session), by: CGSize(width: 33, height: 208))
        XCTAssertEqual(session.file.node(withIdentifier: "1000000000000001")?.frame, CGRect(x: 40, y: 200, width: 250, height: 200), "Snapped to the 20-pixel grid")
        XCTAssertEqual(session.selectedNodeIdentifiers, ["1000000000000001"])
        XCTAssertTrue(session.previewFrames.isEmpty)
        try await session.save()
        XCTAssertEqual(try fileText(), board.replacingOccurrences(of: "\"text\":\"First\",\"x\":0,\"y\":0,", with: "\"text\":\"First\",\"x\":40,\"y\":200,"))
        XCTAssertEqual(session.undoAvailability.undoActionName, "Move Card")
        session.undoAvailability.undo()
        try await session.save()
        XCTAssertEqual(try fileText(), board, "Undo gives the file back byte for byte.")
        session.undoAvailability.redo()
        XCTAssertEqual(session.file.node(withIdentifier: "1000000000000001")?.frame.origin, CGPoint(x: 40, y: 200))
    }

    /// The snapping choices are read from and written to the preferences the session is given, and
    /// nowhere else, so a canvas opened later starts with them.
    func testSnappingChoicesAreKeptInThePreferencesTheSessionIsGiven() async throws {
        let session = try await openSession()
        XCTAssertTrue(session.snapsToGrid, "Snapping is on until the person turns it off.")
        XCTAssertTrue(session.snapsToObjects)

        session.snapsToGrid = false

        XCTAssertEqual(deviceDefaults.object(forKey: CanvasPreferenceKey.snapsToGrid) as? Bool, false)
        XCTAssertNil(deviceDefaults.object(forKey: CanvasPreferenceKey.snapsToObjects))
        let reopened = try await openSession()
        XCTAssertFalse(reopened.snapsToGrid)
        XCTAssertTrue(reopened.snapsToObjects)
    }

    func testDraggingAGroupMovesTheCardsInsideIt() async throws {
        let session = try await openSession()
        session.viewport = CanvasViewport(scale: 1, origin: CGPoint(x: -100, y: -100))
        session.snapsToGrid = false
        session.snapsToObjects = false
        // The group is taken by its border.
        let borderPoint = session.viewport.viewPoint(forBoardPoint: CGPoint(x: -40, y: 100))
        drag(session, from: borderPoint, by: CGSize(width: 10, height: 20))
        XCTAssertEqual(session.file.node(withIdentifier: "9000000000000001")?.frame.origin, CGPoint(x: -30, y: -40))
        XCTAssertEqual(session.file.node(withIdentifier: "1000000000000001")?.frame.origin, CGPoint(x: 10, y: 20))
        XCTAssertEqual(session.file.node(withIdentifier: "1000000000000002")?.frame.origin, CGPoint(x: 410, y: 20))
        XCTAssertEqual(session.file.node(withIdentifier: "1000000000000003")?.frame.origin, CGPoint(x: 0, y: 400), "A card outside the group stays.")
        session.undoAvailability.undo()
        XCTAssertEqual(session.file.data, Data(board.utf8), "One step moves the group and its cards back.")
    }

    func testDraggingNextToAnotherCardLinesItUpAndShowsTheGuide() async throws {
        let session = try await openSession()
        session.viewport = CanvasViewport(scale: 1, origin: CGPoint(x: -100, y: -100))
        let start = try viewCenter(of: "1000000000000003", in: session)
        session.beginDrag(atViewPoint: start)
        // The file card's left edge (0) to within 5 of the second card's left edge (400).
        session.continueDrag(translation: CGSize(width: 395, height: 0), atViewPoint: CGPoint(x: start.x + 395, y: start.y))
        XCTAssertEqual(session.previewFrames["1000000000000003"]?.minX, 400)
        XCTAssertEqual(session.snapGuides.vertical, 400)
        session.endDrag(isCancelled: true)
        XCTAssertEqual(session.file.data, Data(board.utf8), "A drag the system cancels changes nothing.")
        XCTAssertNil(session.snapGuides.vertical)
    }

    func testResizingByAHandleChangesOnlyTheSize() async throws {
        let session = try await openSession()
        session.viewport = CanvasViewport(scale: 1, origin: CGPoint(x: -100, y: -100))
        session.tap(atViewPoint: try viewCenter(of: "1000000000000002", in: session))
        let frame = session.viewport.viewFrame(forBoardFrame: try XCTUnwrap(session.file.node(withIdentifier: "1000000000000002")).frame)
        drag(session, from: CanvasResizeHandle.bottomRight.position(on: frame), by: CGSize(width: 52, height: -38))
        XCTAssertEqual(session.file.node(withIdentifier: "1000000000000002")?.frame, CGRect(x: 400, y: 0, width: 300, height: 160))
        try await session.save()
        XCTAssertEqual(try fileText(), board.replacingOccurrences(of: "\"x\":400,\"y\":0,\"width\":250,\"height\":200,", with: "\"x\":400,\"y\":0,\"width\":300,\"height\":160,"))
        XCTAssertEqual(session.undoAvailability.undoActionName, "Resize Card")
    }

    /// Far out, a small card's middle lay within reach of the handles on its sides, so a drag there resized it.
    func testASelectedSmallCardIsMovedByItsMiddleAndResizedByItsCorner() async throws {
        let session = try await openSession()
        session.snapsToGrid = false
        session.snapsToObjects = false
        let identifier = try XCTUnwrap(session.addTextCard(centeredAt: CGPoint(x: 1_125, y: 1_030)))
        session.endEditing()
        session.viewport = CanvasViewport(scale: 0.5, origin: CGPoint(x: 600, y: 600))
        XCTAssertEqual(session.selectedNodeIdentifiers, [identifier])
        drag(session, from: try viewCenter(of: identifier, in: session), by: CGSize(width: 50, height: 50))
        XCTAssertEqual(session.file.node(withIdentifier: identifier)?.frame, CGRect(x: 1_100, y: 1_100, width: 250, height: 60))
        drag(session, from: session.viewport.viewPoint(forBoardPoint: CGPoint(x: 1_350, y: 1_160)), by: CGSize(width: 50, height: 50))
        XCTAssertEqual(session.file.node(withIdentifier: identifier)?.frame, CGRect(x: 1_100, y: 1_100, width: 350, height: 160))
    }

    func testCardsMovedTogetherByHalfAPixelStayAsTheyWereToEachOther() async throws {
        let session = try await openSession()
        session.snapsToGrid = false
        session.snapsToObjects = false
        session.viewport = CanvasViewport(scale: 2, origin: CGPoint(x: -100, y: -100))
        // The group starts left of the board's origin, its cards at it and right of it.
        drag(session, from: session.viewport.viewPoint(forBoardPoint: CGPoint(x: -40, y: 100)), by: CGSize(width: 1, height: 0))
        XCTAssertEqual(session.file.node(withIdentifier: "9000000000000001")?.frame, CGRect(x: -39, y: -60, width: 760, height: 320))
        XCTAssertEqual(session.file.node(withIdentifier: "1000000000000001")?.frame.minX, 1)
        XCTAssertEqual(session.file.node(withIdentifier: "1000000000000002")?.frame.minX, 401)
    }

    func testResizingByTheLeftSideLeavesTheRightSideWhereItWas() async throws {
        let session = try await openSession()
        session.snapsToGrid = false
        session.snapsToObjects = false
        session.viewport = CanvasViewport(scale: 2, origin: CGPoint(x: 350, y: -50))
        session.selectedNodeIdentifiers = ["1000000000000002"]
        drag(session, from: session.viewport.viewPoint(forBoardPoint: CGPoint(x: 400, y: 100)), by: CGSize(width: 1, height: 0))
        XCTAssertEqual(session.file.node(withIdentifier: "1000000000000002")?.frame, CGRect(x: 401, y: 0, width: 249, height: 200))
    }

    // MARK: Connecting and selecting

    func testDraggingFromACardsSideToAnotherCardConnectsThem() async throws {
        let session = try await openSession()
        session.viewport = CanvasViewport(scale: 1, origin: CGPoint(x: -100, y: -100))
        session.tap(atViewPoint: try viewCenter(of: "1000000000000001", in: session))
        let frame = session.viewport.viewFrame(forBoardFrame: try XCTUnwrap(session.file.node(withIdentifier: "1000000000000001")).frame)
        let dot = session.connectionDotPosition(for: .bottom, ofViewFrame: frame)
        // Down to the top part of the file card below.
        let target = session.viewport.viewPoint(forBoardPoint: CGPoint(x: 150, y: 420))
        drag(session, from: dot, by: CGSize(width: target.x - dot.x, height: target.y - dot.y))
        let newEdge = try XCTUnwrap(session.file.edges.last)
        XCTAssertEqual(session.file.edges.count, 2)
        XCTAssertEqual(newEdge.fromNode, "1000000000000001")
        XCTAssertEqual(newEdge.toNode, "1000000000000003")
        XCTAssertEqual(newEdge.fromSide, .bottom)
        XCTAssertEqual(newEdge.toSide, .top, "It ends at the side nearest where the finger lifted.")
        XCTAssertEqual(newEdge.id.count, 16)
        XCTAssertEqual(session.selectedEdgeIdentifiers, [newEdge.id])
        try await session.save()
        XCTAssertEqual(try fileText(), board.replacingOccurrences(of: "\"toSide\":\"left\"}\n\t]", with: "\"toSide\":\"left\"},\n\t\t{\"id\":\"\(newEdge.id)\",\"fromNode\":\"1000000000000001\",\"fromSide\":\"bottom\",\"toNode\":\"1000000000000003\",\"toSide\":\"top\"}\n\t]"))
        // Dropped on empty board, a connection is not made.
        session.tap(atViewPoint: try viewCenter(of: "1000000000000001", in: session))
        drag(session, from: session.connectionDotPosition(for: .left, ofViewFrame: frame), by: CGSize(width: -300, height: 0))
        XCTAssertEqual(session.file.edges.count, 2)
    }

    /// HUNT-381: an image card tapped again once it is the selection asks for its picture's zoom, in Write and in Read;
    /// the first tap only selects it, and a note's card is never zoomed.
    func testAnImageCardTappedAgainOnceSelectedAsksToZoomItsPicture() async throws {
        let pictureBoard = board.replacingOccurrences(of: "\"height\":300}\n", with: "\"height\":300},\n"
            + "\t\t{\"id\":\"1000000000000004\",\"type\":\"file\",\"file\":\"Pictures/Badge.png\",\"x\":800,\"y\":0,\"width\":200,\"height\":200}\n")
        try Data(pictureBoard.utf8).write(to: vault.appendingPathComponent(canvasPath.rawValue))
        let session = try await openSession()
        session.viewport = CanvasViewport(scale: 1, origin: CGPoint(x: -100, y: -100))
        let pictureCard = try XCTUnwrap(session.file.node(withIdentifier: "1000000000000004"))
        let pictureCenter = try viewCenter(of: pictureCard.id, in: session)
        session.tap(atViewPoint: pictureCenter)
        XCTAssertEqual(session.selectedNodeIdentifiers, [pictureCard.id])
        XCTAssertNil(session.pictureZoomRequest, "The first tap selects the card.")
        session.tap(atViewPoint: pictureCenter)
        XCTAssertEqual(session.pictureZoomRequest, try VaultPath("Pictures/Badge.png"), "The second asks for the picture's zoom.")
        XCTAssertEqual(session.selectedNodeIdentifiers, [pictureCard.id], "and keeps the card selected.")
        session.pictureZoomRequest = nil
        session.tap(atViewPoint: try viewCenter(of: "1000000000000003", in: session))
        session.tap(atViewPoint: try viewCenter(of: "1000000000000003", in: session))
        XCTAssertNil(session.pictureZoomRequest, "A note's card is not a picture.")

        session.isWriting = false
        session.tap(atViewPoint: pictureCenter)
        XCTAssertNil(session.pictureZoomRequest, "In Read the first tap focuses the card.")
        session.tap(atViewPoint: pictureCenter)
        XCTAssertEqual(session.pictureZoomRequest, try VaultPath("Pictures/Badge.png"))
    }

    func testTapsAndSelectionRectanglesSelectCardsAndConnections() async throws {
        let session = try await openSession()
        session.viewport = CanvasViewport(scale: 1, origin: CGPoint(x: -100, y: -100))
        session.tap(atViewPoint: try viewCenter(of: "1000000000000001", in: session))
        XCTAssertEqual(session.selectedNodeIdentifiers, ["1000000000000001"])
        session.tap(atViewPoint: try viewCenter(of: "1000000000000002", in: session), extendsSelection: true)
        XCTAssertEqual(session.selectedNodeIdentifiers, ["1000000000000001", "1000000000000002"], "Shift adds to the selection")
        session.longPress(atViewPoint: try viewCenter(of: "1000000000000001", in: session))
        XCTAssertEqual(session.selectedNodeIdentifiers, ["1000000000000002"], "and a long press takes a card out of it again.")
        let edgeRoute = try XCTUnwrap(session.route(of: session.file.edges[0]))
        session.tap(atViewPoint: session.viewport.viewPoint(forBoardPoint: edgeRoute.midpoint))
        XCTAssertEqual(session.selectedEdgeIdentifiers, ["2000000000000001"])
        XCTAssertTrue(session.selectedNodeIdentifiers.isEmpty)
        session.tap(atViewPoint: session.viewport.viewPoint(forBoardPoint: CGPoint(x: 800, y: 800)))
        XCTAssertFalse(session.hasSelection, "A tap on empty board clears the selection.")
        // A rectangle from empty board, inside the group, over both text cards.
        drag(session, from: session.viewport.viewPoint(forBoardPoint: CGPoint(x: -20, y: -20)), by: CGSize(width: 500, height: 100))
        XCTAssertEqual(session.selectedNodeIdentifiers, ["1000000000000001", "1000000000000002"], "The group around them is not taken whole, so it is not selected.")
        XCTAssertNil(session.selectionRectangle)
        session.selectAll()
        XCTAssertEqual(session.selectedNodeIdentifiers.count, 4)
        XCTAssertEqual(session.selectedEdgeIdentifiers.count, 1)
        XCTAssertEqual(session.file.data, Data(board.utf8), "Selecting changes nothing in the file.")
    }

    /// The connection between two cards side by side is a straight line, whose frame has no height.
    func testZoomToSelectionShowsAConnectionDrawnStraightAcross() async throws {
        let session = try await openSession()
        session.selectedEdgeIdentifiers = ["2000000000000001"]
        session.zoomToSelection(animated: false)
        let middle = session.viewport.viewPoint(forBoardPoint: CGPoint(x: 325, y: 100))
        XCTAssertEqual(middle.x, viewSize.width / 2, accuracy: 0.001)
        XCTAssertEqual(middle.y, viewSize.height / 2, accuracy: 0.001)
    }

    /// The part of a label away from its line was empty board: a double click there added a card over the label.
    func testAConnectionsLabelSelectsItAndIsEditedByADoubleTap() async throws {
        let session = try await openSession()
        session.viewport = CanvasViewport(scale: 2, origin: CGPoint(x: 100, y: -100))
        // Set by the view that draws the labels.
        session.edgeLabelFrames = ["2000000000000001": CGRect(x: 275, y: 80, width: 100, height: 40)]
        let labelPoint = session.viewport.viewPoint(forBoardPoint: CGPoint(x: 325, y: 115))
        session.tap(atViewPoint: labelPoint)
        XCTAssertEqual(session.selectedEdgeIdentifiers, ["2000000000000001"])
        session.doubleTap(atViewPoint: labelPoint)
        XCTAssertEqual(session.nameRequest, .edgeLabel(edgeIdentifier: "2000000000000001"))
        XCTAssertEqual(session.file.data, Data(board.utf8), "No card is added.")
    }

    // MARK: Adding and editing

    func testDoubleTappingEmptyBoardAddsATextCardToTypeIn() async throws {
        let session = try await openSession()
        session.viewport = CanvasViewport(scale: 1, origin: CGPoint(x: -100, y: -100))
        let point = session.viewport.viewPoint(forBoardPoint: CGPoint(x: 900, y: 600))
        // A double tap reaches the board as a tap, a second tap, and the double tap, in any order.
        session.tap(atViewPoint: point)
        session.doubleTap(atViewPoint: point)
        session.tap(atViewPoint: point)
        let edit = try XCTUnwrap(session.textEdit, "The second tap does not end the editing the double tap began.")
        let card = try XCTUnwrap(session.file.node(withIdentifier: edit.nodeIdentifier))
        XCTAssertEqual(card.content, .text(""))
        XCTAssertEqual(card.frame, CGRect(x: 780, y: 580, width: 250, height: 60), "Centered on the tap, on the grid, at Obsidian's size")
        session.updateTextEdit("# Heading\n\nSome **bold** text")
        XCTAssertTrue(session.hasUnsavedChanges)
        session.tap(atViewPoint: session.viewport.viewPoint(forBoardPoint: CGPoint(x: 1500, y: 1500)))
        XCTAssertNil(session.textEdit, "A tap elsewhere ends the editing")
        XCTAssertEqual(session.file.node(withIdentifier: card.id)?.content, .text("# Heading\n\nSome **bold** text"), "and keeps what was typed.")
        try await session.save()
        XCTAssertTrue(try fileText().contains("{\"id\":\"\(card.id)\",\"type\":\"text\",\"text\":\"# Heading\\n\\nSome **bold** text\",\"x\":780,\"y\":580,\"width\":250,\"height\":60}\n\t],"))
        XCTAssertEqual(session.undoAvailability.undoActionName, "Edit Text")
        session.undoAvailability.undo()
        XCTAssertEqual(session.file.node(withIdentifier: card.id)?.content, .text(""))
        session.undoAvailability.undo()
        XCTAssertNil(session.file.node(withIdentifier: card.id))
        XCTAssertEqual(session.file.data, Data(board.utf8))
    }

    func testDoubleTappingATextCardEditsItAndAGroupOrConnectionAsksForItsName() async throws {
        let session = try await openSession()
        session.viewport = CanvasViewport(scale: 1, origin: CGPoint(x: -100, y: -100))
        session.doubleTap(atViewPoint: try viewCenter(of: "1000000000000002", in: session))
        XCTAssertEqual(session.textEdit, CanvasTextEdit(nodeIdentifier: "1000000000000002", text: "Second"))
        session.endEditing()
        XCTAssertFalse(session.hasUnsavedChanges, "Editing without typing changes nothing.")
        session.doubleTap(atViewPoint: session.viewport.viewPoint(forBoardPoint: CGPoint(x: -40, y: 100)))
        XCTAssertEqual(session.nameRequest, .groupLabel(nodeIdentifier: "9000000000000001"))
        session.setGroupLabel("  Week 1 ", nodeIdentifier: "9000000000000001")
        XCTAssertEqual(session.file.node(withIdentifier: "9000000000000001")?.content, .group(label: "Week 1", background: nil, backgroundStyle: .cover))
        let edgeRoute = try XCTUnwrap(session.route(of: session.file.edges[0]))
        session.doubleTap(atViewPoint: session.viewport.viewPoint(forBoardPoint: edgeRoute.midpoint))
        XCTAssertEqual(session.nameRequest, .edgeLabel(edgeIdentifier: "2000000000000001"))
        session.setEdgeLabel("leads to", edgeIdentifier: "2000000000000001")
        XCTAssertEqual(session.file.edges[0].label, "leads to")
    }

    /// HUNT-690: the field stayed over the board that is read, and Return threw the name away.
    func testANameTypedOnTheBoardIsKeptWhenWriteIsTurnedOffOrAnotherNameIsAskedFor() async throws {
        let session = try await openSession()
        session.viewport = CanvasViewport(scale: 1, origin: CGPoint(x: -100, y: -100))
        let edgeRoute = try XCTUnwrap(session.route(of: session.file.edges[0]))
        session.nameRequest = .groupLabel(nodeIdentifier: "9000000000000001")
        session.typedName = "Week 1"
        session.doubleTap(atViewPoint: session.viewport.viewPoint(forBoardPoint: edgeRoute.midpoint))
        XCTAssertEqual(session.nameRequest, .edgeLabel(edgeIdentifier: "2000000000000001"))
        XCTAssertNil(session.typedName, "Nothing is typed for the connection yet.")
        XCTAssertEqual(session.file.node(withIdentifier: "9000000000000001")?.content, .group(label: "Week 1", background: nil, backgroundStyle: .cover))

        session.typedName = "leads to"
        session.tap(atViewPoint: session.viewport.viewPoint(forBoardPoint: edgeRoute.midpoint))
        XCTAssertNotNil(session.nameRequest, "The second tap of the double tap does not end the naming it began.")
        session.isWriting = false
        XCTAssertNil(session.nameRequest)
        XCTAssertEqual(session.file.edges[0].label, "leads to")
    }

    /// Escape still brings the old name back after the board saved itself meanwhile.
    func testASaveLeavesANameBeingTypedAlone() async throws {
        let session = try await openSession()
        session.nameRequest = .groupLabel(nodeIdentifier: "9000000000000001")
        session.typedName = "Week 1"
        session.perform([.setText("Changed", nodeIdentifier: "1000000000000001")], named: "Edit Text")
        try await session.save()
        XCTAssertEqual(session.nameRequest, .groupLabel(nodeIdentifier: "9000000000000001"), "The field stays open.")
        XCTAssertEqual(session.typedName, "Week 1")
        XCTAssertTrue(try fileText().contains("\"label\":\"Topic\""))

        session.nameRequest = nil // Escape, as `CanvasLabelField` ends the field.
        session.endEditing()
        XCTAssertEqual(session.file.node(withIdentifier: "9000000000000001")?.content, .group(label: "Topic", background: nil, backgroundStyle: .cover))
    }

    func testAGroupDeletedWhileItsNameIsTypedLeavesNothingToName() async throws {
        let session = try await openSession()
        session.selectedNodeIdentifiers = ["9000000000000001"]
        session.nameRequest = .groupLabel(nodeIdentifier: "9000000000000001")
        session.deleteSelection()
        XCTAssertNil(session.file.node(withIdentifier: "9000000000000001"))
        XCTAssertNil(session.nameRequest, "The board's keys work again.")
    }

    /// The field would go with its group and then report a group that is not there.
    func testAGroupAnotherAppRemovedWhileItsNameIsTypedLeavesNothingToName() async throws {
        let session = try await openSession()
        session.nameRequest = .groupLabel(nodeIdentifier: "9000000000000001")
        session.typedName = "Week 1"
        try Data("{\"nodes\":[],\"edges\":[]}".utf8).write(to: vault.appendingPathComponent(canvasPath.rawValue))
        await session.checkExternalChange()
        XCTAssertTrue(session.file.nodes.isEmpty)
        XCTAssertNil(session.nameRequest)
        XCTAssertNil(session.errorMessage)
    }

    /// Below `minimumDetailScale` cards are plain shapes, so a card edited there had no field to type in.
    func testEditingATextCardFarOutGoesToTheCardSoItsFieldShows() async throws {
        let session = try await openSession()
        session.viewport = CanvasViewport(scale: 0.2, origin: CGPoint(x: -100, y: -100))
        XCTAssertEqual(session.detailedNodes, [])
        session.doubleTap(atViewPoint: try viewCenter(of: "1000000000000002", in: session))
        XCTAssertEqual(session.textEdit?.nodeIdentifier, "1000000000000002")
        try await waitUntil("the edited card shows its content") { session.detailedNodes.contains { node in node.id == "1000000000000002" } }
        XCTAssertGreaterThanOrEqual(session.viewport.scale, CanvasSession.minimumDetailScale)
    }

    func testUndoWhileTypingInATextCardUndoesTheTypingFirstAndRedoBringsItBack() async throws {
        let session = try await openSession()
        session.viewport = CanvasViewport(scale: 1, origin: CGPoint(x: -100, y: -100))
        session.snapsToObjects = false
        drag(session, from: try viewCenter(of: "1000000000000001", in: session), by: CGSize(width: 33, height: 208))
        let movedFrame = try XCTUnwrap(session.file.node(withIdentifier: "1000000000000001")?.frame)
        session.beginEditingText(of: "1000000000000002")
        session.updateTextEdit("Second, typed since the last pause")

        session.undoAvailability.undo()

        XCTAssertEqual(session.file.node(withIdentifier: "1000000000000002")?.content, .text("Second"), "Undo takes back the typing first.")
        XCTAssertEqual(session.file.node(withIdentifier: "1000000000000001")?.frame, movedFrame, "The step before the typing is still applied.")
        session.undoAvailability.redo()
        XCTAssertEqual(session.file.node(withIdentifier: "1000000000000002")?.content, .text("Second, typed since the last pause"), "Redo brings the typed text back.")
        XCTAssertEqual(session.file.node(withIdentifier: "1000000000000001")?.frame, movedFrame)
    }

    /// Delete pressed while the button is still down: letting go said "The card or connection is no longer in this canvas."
    func testDeletingAGroupHeldByThePointerEndsTheDrag() async throws {
        let session = try await openSession()
        session.selectedNodeIdentifiers = ["9000000000000001"]
        let group = try XCTUnwrap(session.file.node(withIdentifier: "9000000000000001"))
        let frame = session.viewport.viewFrame(forBoardFrame: group.frame)
        // On its edge, between the handles of its corner and its middle.
        let place = CGPoint(x: frame.minX + frame.width / 4, y: frame.minY), translation = CGSize(width: 60, height: 60)
        session.beginDrag(atViewPoint: place)
        session.continueDrag(translation: translation, atViewPoint: CGPoint(x: place.x + 60, y: place.y + 60))
        XCTAssertEqual(session.previewFrames.count, 3, "The group is held with the two cards inside it.")

        session.deleteSelection()
        XCTAssertTrue(session.previewFrames.isEmpty, "The cards inside are back in their places.")
        session.continueDrag(translation: translation, atViewPoint: CGPoint(x: place.x + 60, y: place.y + 60))
        session.endDrag()
        XCTAssertNil(session.errorMessage)
        XCTAssertNil(session.file.node(withIdentifier: "9000000000000001"))
        XCTAssertEqual(session.file.node(withIdentifier: "1000000000000001")?.frame.origin, .zero)
        session.undoManager.undo()
        XCTAssertEqual(session.file.data, Data(board.utf8), "One step brings the group back.")
    }

    /// A double click beside the words of a card being typed in put its older text in the field, and the next letter wrote
    /// that over what was typed.
    func testADoubleClickOnTheCardBeingTypedInKeepsWhatIsTyped() async throws {
        let session = try await openSession()
        let place = try viewCenter(of: "1000000000000001", in: session)
        session.doubleTap(atViewPoint: place)
        session.updateTextEdit("First words")
        session.doubleTap(atViewPoint: place)
        XCTAssertEqual(session.textEdit?.text, "First words")
        session.updateTextEdit("First words typed")
        session.endEditing()
        XCTAssertEqual(session.file.node(withIdentifier: "1000000000000001")?.content, .text("First words typed"))
        session.undoManager.undo()
        XCTAssertEqual(session.file.data, Data(board.utf8), "The typing is one step.")
    }

    /// The Undo took the card away that was being dragged, and letting go said it is no longer in the canvas and moved none.
    func testUndoWhileANewCardIsDraggedEndsTheDrag() async throws {
        let session = try await openSession()
        session.viewport = CanvasViewport(scale: 1, origin: CGPoint(x: -100, y: -100))
        let identifier = try XCTUnwrap(session.addTextCard(centeredAt: CGPoint(x: 300, y: 300)))
        session.endEditing()
        let place = try viewCenter(of: identifier, in: session), translation = CGSize(width: 60, height: 60)
        session.beginDrag(atViewPoint: place)
        session.continueDrag(translation: translation, atViewPoint: CGPoint(x: place.x + 60, y: place.y + 60))

        session.undoAvailability.undo()
        XCTAssertTrue(session.previewFrames.isEmpty)
        session.continueDrag(translation: translation, atViewPoint: CGPoint(x: place.x + 60, y: place.y + 60))
        session.endDrag()

        XCTAssertNil(session.errorMessage)
        XCTAssertEqual(session.file.data, Data(board.utf8))
        session.undoAvailability.redo()
        XCTAssertNotNil(session.file.node(withIdentifier: identifier), "Redo brings the card back.")
    }

    /// The card came back as it was at the last pause in the typing, and the words typed since were nowhere.
    func testACardDeletedWhileItIsTypedInComesBackWithAllItsText() async throws {
        let session = try await openSession()
        session.beginEditingText(of: "1000000000000002")
        session.updateTextEdit("Second, typed since the last pause")
        session.deleteSelection()
        XCTAssertNil(session.file.node(withIdentifier: "1000000000000002"))
        XCTAssertNil(session.textEdit)

        session.undoAvailability.undo()
        XCTAssertEqual(session.file.node(withIdentifier: "1000000000000002")?.content, .text("Second, typed since the last pause"))
        session.undoAvailability.undo()
        XCTAssertEqual(session.file.data, Data(board.utf8), "The typing is a step of its own.")

        // Another card is deleted from its menu meanwhile.
        session.beginEditingText(of: "1000000000000001")
        session.updateTextEdit("First, still typed")
        session.selectedNodeIdentifiers = ["1000000000000002"]
        session.deleteSelection()
        XCTAssertEqual(session.file.node(withIdentifier: "1000000000000001")?.content, .text("First, still typed"))
    }

    func testCommandsOnTheSelectionEachMakeOneStep() async throws {
        let session = try await openSession()
        session.viewport = CanvasViewport(scale: 1, origin: CGPoint(x: -100, y: -100))
        session.selectedNodeIdentifiers = ["1000000000000001", "1000000000000002"]
        session.setColorOfSelection(.preset(4))
        XCTAssertEqual(session.file.nodes.filter { node in session.selectedNodeIdentifiers.contains(node.id) }.map(\.color), [.preset(4), .preset(4)])
        session.duplicateSelection()
        XCTAssertEqual(session.file.nodes.count, 6)
        XCTAssertEqual(session.file.edges.count, 2, "The connection between the copied cards is copied too.")
        let copies = session.selectedNodes
        XCTAssertEqual(copies.map(\.frame.origin), [CGPoint(x: 40, y: 40), CGPoint(x: 440, y: 40)])
        XCTAssertEqual(copies.first?.content, .text("First"))
        session.sendSelectionToBack()
        XCTAssertEqual(Array(session.file.nodes.prefix(2)).map(\.id), copies.map(\.id))
        session.bringSelectionToFront()
        XCTAssertEqual(Array(session.file.nodes.suffix(2)).map(\.id), copies.map(\.id))
        session.deleteSelection()
        XCTAssertEqual(session.file.nodes.count, 4)
        XCTAssertEqual(session.file.edges.count, 1)
        session.selectedEdgeIdentifiers = ["2000000000000001"]
        session.selectedNodeIdentifiers = []
        session.setEndsOfSelectedEdges(fromEnd: .arrow, toEnd: .arrow)
        XCTAssertEqual(session.file.edges[0].fromEnd, .arrow)
        for _ in 0..<6 { session.undoAvailability.undo() }
        XCTAssertEqual(session.file.data, Data(board.utf8), "Six steps back is the file as it was.")
        XCTAssertFalse(session.undoAvailability.canUndo)
    }

    func testAddingCardsGroupsAndLinks() async throws {
        let session = try await openSession()
        session.viewport = CanvasViewport(scale: 1, origin: CGPoint(x: 2000, y: 2000))
        let noteIdentifier = try XCTUnwrap(session.addFileCard(try VaultPath("Notes/Other note.md"), size: CGSize(width: 400, height: 400)))
        XCTAssertEqual(session.file.node(withIdentifier: noteIdentifier)?.content, .file(path: "Notes/Other note.md", subpath: nil))
        XCTAssertEqual(session.file.node(withIdentifier: noteIdentifier)?.frame, CGRect(x: 2300, y: 2200, width: 400, height: 400), "In the middle of the view")
        let secondIdentifier = try XCTUnwrap(session.addFileCard(try VaultPath("Notes/Other note.md"), size: CGSize(width: 400, height: 400)))
        XCTAssertEqual(session.file.node(withIdentifier: secondIdentifier)?.frame.origin, CGPoint(x: 2320, y: 2220), "Never exactly on top of another card")
        XCTAssertNil(session.addLinkCard(address: "javascript:alert(1)"))
        XCTAssertNotNil(session.errorMessage)
        let linkIdentifier = try XCTUnwrap(session.addLinkCard(address: " obsidian.md/help "))
        XCTAssertEqual(session.file.node(withIdentifier: linkIdentifier)?.content, .link(address: "https://obsidian.md/help"))
        session.selectedNodeIdentifiers = [noteIdentifier, secondIdentifier]
        let groupIdentifier = try XCTUnwrap(session.addGroup())
        XCTAssertEqual(session.file.node(withIdentifier: groupIdentifier)?.frame, CGRect(x: 2280, y: 2180, width: 460, height: 460), "Around the selected cards, with room")
        XCTAssertEqual(session.nameRequest, .groupLabel(nodeIdentifier: groupIdentifier), "A new group is named at once.")
        session.isWriting = false
        XCTAssertNil(session.addTextCard(), "Nothing is added in Read.")
    }

    func testWebAddressesAreCheckedBeforeTheyAreKeptOrOpened() {
        XCTAssertEqual(CanvasSession.webAddress(from: "example.com/page?q=1"), "https://example.com/page?q=1")
        XCTAssertEqual(CanvasSession.webAddress(from: "http://example.com"), "http://example.com")
        for refused in ["", "   ", "javascript:alert(1)", "file:///etc/hosts", "obsidian://open?vault=x", "https://", "two words.com"] {
            XCTAssertNil(CanvasSession.webAddress(from: refused), refused)
        }
        XCTAssertNotNil(CanvasSession.browsableLocation(of: "https://en.wikipedia.org/wiki/Fourier_series"))
        XCTAssertNil(CanvasSession.browsableLocation(of: "file:///etc/hosts"), "A link card never opens a file")
        XCTAssertNil(CanvasSession.browsableLocation(of: "shortcuts://run-shortcut?name=x"), "or another app.")
    }

    // MARK: Saving safely

    func testAnEditOverAnotherAppsChangeIsKeptAsAConflictNotWrittenOverIt() async throws {
        let session = try await openSession()
        session.viewport = CanvasViewport(scale: 1, origin: CGPoint(x: -100, y: -100))
        session.selectedNodeIdentifiers = ["1000000000000003"]
        session.deleteSelection()
        let external = board.replacingOccurrences(of: "\"label\":\"Topic\"", with: "\"label\":\"Changed in Obsidian\"")
        try Data(external.utf8).write(to: vault.appendingPathComponent(canvasPath.rawValue))
        await session.checkExternalChange()
        XCTAssertTrue(session.hasExternalConflict)
        do {
            try await session.save()
            XCTFail("A save over another app's change must fail")
        } catch {
            XCTAssertEqual(error as? GraphiteError, .conflict)
        }
        XCTAssertEqual(try fileText(), external, "The other app's version is kept.")
        let copyPath = try await session.saveSeparateCopy()
        XCTAssertEqual(copyPath.rawValue, "Boards/Board Graphite edits.canvas")
        let copy = try CanvasFile(data: Data(contentsOf: vault.appendingPathComponent(copyPath.rawValue)))
        XCTAssertNil(copy.node(withIdentifier: "1000000000000003"), "The copy has the edits")
        XCTAssertFalse(session.hasExternalConflict)
        XCTAssertEqual(session.file.data, Data(external.utf8), "and the canvas shows the other app's version.")
        XCTAssertFalse(session.undoAvailability.canUndo, "Steps made for the replaced version are gone.")
    }

    /// The other version is read while the board can still be changed: what was changed then is in neither the copy nor
    /// the other app's version, so it stays, in conflict.
    func testACardAddedWhileSaveACopyReadsTheOtherVersionStays() async throws {
        let session = try await openSession()
        session.selectedNodeIdentifiers = ["1000000000000003"]
        session.deleteSelection()
        let location = vault.appendingPathComponent(canvasPath.rawValue)
        try Data(board.replacingOccurrences(of: "\"label\":\"Topic\"", with: "\"label\":\"Changed in Obsidian\"").utf8).write(to: location)
        await session.checkExternalChange()
        XCTAssertTrue(session.hasExternalConflict)
        let readStarted = expectation(description: "The copy was saved and the original is being read")
        let presenter = PausingNotePresenter(location: location, readStarted: readStarted)
        NSFileCoordinator.addFilePresenter(presenter)
        defer { presenter.resumeRead(); NSFileCoordinator.removeFilePresenter(presenter) }

        let copying = Task { try await session.saveSeparateCopy() }
        await fulfillment(of: [readStarted], timeout: 5)
        let addedCard = try XCTUnwrap(session.addTextCard())
        session.updateTextEdit("Typed meanwhile")
        presenter.resumeRead()
        let copyPath = try await copying.value

        let copy = try CanvasFile(data: Data(contentsOf: vault.appendingPathComponent(copyPath.rawValue)))
        XCTAssertNil(copy.node(withIdentifier: addedCard), "The copy was written before the card was added.")
        XCTAssertEqual(session.file.node(withIdentifier: addedCard)?.content, .text("Typed meanwhile"))
        XCTAssertTrue(session.hasUnsavedChanges)
        XCTAssertTrue(session.hasExternalConflict)
    }

    func testAnotherAppsChangeIsShownWhenNothingIsUnsaved() async throws {
        let session = try await openSession(isWriting: false)
        let external = board.replacingOccurrences(of: "\"text\":\"First\"", with: "\"text\":\"Rewritten\"")
        try Data(external.utf8).write(to: vault.appendingPathComponent(canvasPath.rawValue))
        await session.checkExternalChange()
        XCTAssertFalse(session.hasExternalConflict)
        XCTAssertEqual(session.file.node(withIdentifier: "1000000000000001")?.content, .text("Rewritten"))
    }

    /// Another device's save closed the card being typed in, and the next Backspace deleted the card (HUNT-641).
    func testACardTypedInStaysOpenWhenAnotherDeviceChangesTheCanvas() async throws {
        let session = try await openSession()
        session.beginEditingText(of: "1000000000000001")
        let location = vault.appendingPathComponent(canvasPath.rawValue)
        let relabelled = board.replacingOccurrences(of: "\"label\":\"Topic\"", with: "\"label\":\"Changed in Obsidian\"")
        try Data(relabelled.utf8).write(to: location)
        await session.checkExternalChange()
        XCTAssertEqual(session.file.data, Data(relabelled.utf8))
        XCTAssertEqual(session.textEdit, CanvasTextEdit(nodeIdentifier: "1000000000000001", text: "First"))

        let rewritten = relabelled.replacingOccurrences(of: "\"text\":\"First\"", with: "\"text\":\"Rewritten\"")
        try Data(rewritten.utf8).write(to: location)
        await session.checkExternalChange()
        XCTAssertEqual(session.textEdit?.text, "Rewritten", "The field shows the text the card has now.")
        XCTAssertFalse(session.hasUnsavedChanges)
    }

    func testADamagedCanvasDoesNotOpenAndStaysAsItWas() async throws {
        let damaged = "{\"nodes\":[{\"id\":\"1\",\"type\":\"text\""
        try Data(damaged.utf8).write(to: vault.appendingPathComponent(canvasPath.rawValue))
        let snapshot = try await store.read(canvasPath)
        XCTAssertThrowsError(try CanvasSession(path: canvasPath, snapshot: snapshot, store: store, clock: ManualClock(), deviceDefaults: deviceDefaults) { _ in }) { error in
            XCTAssertTrue(error.localizedDescription.contains("damaged"), error.localizedDescription)
            XCTAssertTrue(error.localizedDescription.contains("left the file as it is"), error.localizedDescription)
        }
        XCTAssertEqual(try fileText(), damaged)
    }

    func testCardsAreDescribedForAssistiveTechnologiesInReadingOrder() async throws {
        let session = try await openSession(isWriting: false)
        let positions = session.readingPositions
        let ordered = positions.sorted { firstEntry, secondEntry in firstEntry.value < secondEntry.value }.map(\.key)
        XCTAssertEqual(ordered, ["9000000000000001", "1000000000000001", "1000000000000002", "1000000000000003"])
        let second = try XCTUnwrap(session.file.node(withIdentifier: "1000000000000002"))
        let description = CanvasCardDescription(node: second, file: session.file)
        XCTAssertEqual(description.label, "Orange Text card", "The color is named, not only shown.")
        XCTAssertEqual(description.content, "Second")
        XCTAssertEqual(description.connections, "Connected to First")
        let fileCard = try XCTUnwrap(session.file.node(withIdentifier: "1000000000000003"))
        XCTAssertEqual(CanvasCardDescription(node: fileCard, file: session.file).label, "Note card")
        XCTAssertEqual(CanvasCardDescription(node: fileCard, file: session.file).content, "Note")
    }
}

private extension CanvasSession {
    func drag(from start: CGPoint, by translation: CGSize) {
        beginDrag(atViewPoint: start)
        continueDrag(translation: translation, atViewPoint: CGPoint(x: start.x + translation.width, y: start.y + translation.height))
        endDrag()
    }
}
