/**
 * File: MacPDFObjectAccessibility.swift
 * -------------------------------------
 * Layer: UI
 * Description: The objects of a PDF's visible pages for VoiceOver on the Mac, while a page tool is in hand: an element for
 *              each text box, note, shape, picture and signature, which is chosen, opened, moved and deleted through it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore
import PDFKit

/// Gives the tool surface its accessibility elements (`MacPDFToolSurface.accessibilityChildren`). Nothing is listed until
/// they are asked for, which only an assistive technology does.
@MainActor
final class MacPDFObjectAccessibility {
    private weak var tools: MacPDFPageTools?
    private weak var view: PDFView?
    private weak var surface: NSView?
    private let reader: MacPDFPageObjectReader
    /// The elements last given out. An object keeps its element while it is on the page, which VoiceOver's cursor is on.
    private var elements: [MacPDFObjectElement] = []
    private var hasBeenAsked = false

    init(tools: MacPDFPageTools, view: PDFView, surface: NSView, reader: MacPDFPageObjectReader) {
        self.tools = tools
        self.view = view
        self.surface = surface
        self.reader = reader
    }

    /// An element for each object of the visible pages, page by page in reading order.
    func currentElements() -> [MacPDFObjectElement] {
        hasBeenAsked = true
        guard let view, let surface else { return [] }
        var former = elements
        elements = view.visiblePages.flatMap(reader.objects(on:)).map { object in
            guard let position = former.firstIndex(where: { element in element.object.isSame(as: object) }) else {
                let element = MacPDFObjectElement(object: object, owner: self)
                surface.addSubview(element)
                return element
            }
            let element = former.remove(at: position)
            element.object = object
            return element
        }
        for element in elements { element.frame = surface.convert(view.convert(element.object.bounds, from: element.object.page), from: view) }
        for element in former { element.removeFromSuperview() }
        return elements
    }

    /// Objects may have come, gone, moved or been chosen: whoever asked for the elements asks again.
    func objectsMayHaveChanged() {
        guard hasBeenAsked, let surface else { return }
        NSAccessibility.post(element: surface, notification: .layoutChanged)
    }

    /// Says what the keyboard or VoiceOver chose, which the frame drawn around it shows.
    func announceChoice(of object: MacPDFPageObject) {
        guard NSWorkspace.shared.isVoiceOverEnabled, let window = view?.window else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [
            .announcement: "\(object.spokenName), selected", .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    // MARK: What an element asks

    func frameOnScreen(of object: MacPDFPageObject) -> NSRect {
        guard let view else { return .zero }
        return NSAccessibility.screenRect(fromView: view, rect: view.convert(object.bounds, from: object.page))
    }

    func isChosen(_ object: MacPDFPageObject) -> Bool {
        tools?.objectTool?.chosenObject?.isSame(as: object) == true
    }

    func choose(_ object: MacPDFPageObject) {
        tools?.takeKeyboard()
        tools?.objectKeyboard?.choose(object)
    }

    func open(_ object: MacPDFPageObject) {
        choose(object)
        tools?.textObjectTool?.openChosenObject()
        tools?.selectionDidChange()
    }

    func delete(_ object: MacPDFPageObject) {
        choose(object)
        tools?.objectTool?.deleteChosenObject()
        tools?.selectionDidChange()
    }

    func move(_ element: MacPDFObjectElement, _ arrow: PDFObjectArrow) {
        // Moved again, it is chosen already, and its moves stay one step.
        if !isChosen(element.object) { choose(element.object) }
        // As far as Shift with an arrow key: a point at a time would take many actions.
        tools?.objectKeyboard?.move(arrow, isLargeStep: true)
        // Moved, another application's object has a name and is another annotation, by which its element finds it from now on.
        if let moved = tools?.objectTool?.chosenObject { element.object = moved }
    }
}

/// One object of a page as VoiceOver finds it: a view of the tool surface that draws nothing and takes no press. A view, not
/// an `NSAccessibilityElement`: AppKit asks a view on the main actor, where the PDF is.
final class MacPDFObjectElement: NSView {
    fileprivate(set) var object: MacPDFPageObject
    private weak var owner: MacPDFObjectAccessibility?

    fileprivate init(object: MacPDFPageObject, owner: MacPDFObjectAccessibility) {
        self.object = object
        self.owner = owner
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityRoleDescription(object.kind.title.lowercased())
        setAccessibilityCustomActions(customActions)
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func accessibilityLabel() -> String? { object.spokenName }
    /// Asked of the page each time, which may have scrolled or been zoomed since.
    override func accessibilityFrame() -> NSRect { owner?.frameOnScreen(of: object) ?? .zero }
    override func isAccessibilitySelected() -> Bool { owner?.isChosen(object) == true }
    override func accessibilityPerformPress() -> Bool { ask { owner in owner.choose(object) } }

    /// Edit for what holds text, a move each way, and Delete.
    private var customActions: [NSAccessibilityCustomAction] {
        let edit = switch object.kind {
        case .textBox, .note: [action(named: "Edit") { owner, element in owner.open(element.object) }]
        case .shape, .picture, .signature: [NSAccessibilityCustomAction]()
        }
        return edit + [
            action(named: "Move Left") { owner, element in owner.move(element, .left) },
            action(named: "Move Right") { owner, element in owner.move(element, .right) },
            action(named: "Move Up") { owner, element in owner.move(element, .up) },
            action(named: "Move Down") { owner, element in owner.move(element, .down) },
            action(named: "Delete") { owner, element in owner.delete(element.object) },
        ]
    }

    private func action(named name: String, _ perform: @escaping (MacPDFObjectAccessibility, MacPDFObjectElement) -> Void) -> NSAccessibilityCustomAction {
        NSAccessibilityCustomAction(name: name) { [weak self] in
            guard let self else { return false }
            return ask { owner in perform(owner, self) }
        }
    }

    /// False once the PDF view is gone.
    private func ask(_ perform: (MacPDFObjectAccessibility) -> Void) -> Bool {
        guard let owner else { return false }
        perform(owner)
        return true
    }
}
#endif
