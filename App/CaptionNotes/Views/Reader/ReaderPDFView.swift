//  ReaderPDFView.swift
//  The page in the middle of the reader: PDFKit's view plus the tools.
//  Annotations are drawn as PDFKit annotations tagged "cn:<id>"; they're rebuilt from the store, never saved into the file.

import SwiftUI
import PDFKit
import CaptionNotesUI

/// What the drawn annotations depend on. Typing a comment doesn't change it, so the page isn't redrawn per keystroke.
private struct RenderItem: Equatable {
    let id: UUID, kind: ReaderAnnotation.Kind, color: String, page: Int
    let rects: [PageRect], strokes: [[PagePoint]], ink: InkColor, width: Double, text: String
    init(_ a: ReaderAnnotation) {
        id = a.id; kind = a.kind; color = a.colorName; page = a.page; rects = a.rects; strokes = a.strokes
        ink = a.inkColor; width = a.inkWidth; text = a.kind == .text ? a.quote : ""
    }
}

#if os(macOS)
typealias PDFBezierPath = NSBezierPath
#else
typealias PDFBezierPath = UIBezierPath
#endif

final class ReaderPDFView: PDFView {
    weak var model: ReaderModel?
    var tool: ReaderTool = .select { didSet { if tool != oldValue { toolChanged() } } }

    private var rendered: [RenderItem] = []
    private var renderedFocus: UUID?
    private var observers: [NSObjectProtocol] = []
    private var selectionWork: DispatchWorkItem?

    // Area / ink drag in progress.
    private var dragPage: PDFPage?
    private var dragPoints: [CGPoint] = []
    private var preview: PDFAnnotation?

    static let prefix = "cn:"

    func setUp(model: ReaderModel) {
        self.model = model
        autoScales = true
        displayMode = .singlePageContinuous
        displaysPageBreaks = true
        backgroundColor = PlatformColor(CNColor.bgSunken)
        document = model.document
        model.pdfView = self
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .PDFViewSelectionChanged, object: self, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.selectionChanged() }
        })
        for name in [Notification.Name.PDFViewPageChanged, .PDFViewScaleChanged] {
            observers.append(center.addObserver(forName: name, object: self, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.model?.viewportChanged() }
            })
        }
        platformSetUp()
        DispatchQueue.main.async { [weak self] in self?.model?.viewportChanged() }
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    // MARK: Drawing annotations

    func sync(_ annotations: [ReaderAnnotation], focus: UUID?) {
        guard let doc = document else { return }
        let items = annotations.map(RenderItem.init)
        guard items != rendered || focus != renderedFocus else { return }
        rendered = items
        renderedFocus = focus
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            for a in page.annotations where (a.userName ?? "").hasPrefix("cn") { page.removeAnnotation(a) }
        }
        for a in annotations {
            guard let page = doc.page(at: a.page), !a.rects.isEmpty else { continue }
            for drawn in Self.make(a) { page.addAnnotation(drawn) }
        }
        if let focus, let a = annotations.first(where: { $0.id == focus }), !a.rects.isEmpty, let page = doc.page(at: a.page) {
            let ring = PDFAnnotation(bounds: a.bounds.insetBy(dx: -3, dy: -3), forType: .square, withProperties: nil)
            ring.color = PlatformColor(CNColor.borderFocus)
            ring.border = Self.border(width: 2)
            ring.userName = "cn-focus"
            page.addAnnotation(ring)
        }
    }

    private static func make(_ a: ReaderAnnotation) -> [PDFAnnotation] {
        let name = prefix + a.id.uuidString
        let fill = PlatformColor(a.color.fill)
        let dark = PlatformColor(white: 0.18, alpha: 1)
        func tagged(_ x: PDFAnnotation) -> PDFAnnotation { x.userName = name; return x }
        switch a.kind {
        case .highlight, .underline:
            return a.rects.map { r in
                let x = PDFAnnotation(bounds: r.cg, forType: a.kind == .highlight ? .highlight : .underline, withProperties: nil)
                x.color = a.kind == .highlight ? fill : dark
                x.quadrilateralPoints = quad(r.cg.size)
                return tagged(x)
            }
        case .note:
            let x = PDFAnnotation(bounds: a.bounds, forType: .text, withProperties: nil)
            x.iconType = .note
            x.color = fill
            x.contents = a.comment
            return [tagged(x)]
        case .text:
            let font = PlatformFont.systemFont(ofSize: 13)
            let lines = max(1, a.quote.components(separatedBy: "\n").count)
            var r = a.bounds
            r.size.height = CGFloat(lines) * 17 + 6
            r.origin.y = a.bounds.maxY - r.height
            let x = PDFAnnotation(bounds: r, forType: .freeText, withProperties: nil)
            x.contents = a.quote.isEmpty ? " " : a.quote
            x.font = font
            x.fontColor = dark
            x.color = fill.withAlphaComponent(0.5)
            x.border = border(width: 0)
            return [tagged(x)]
        case .area:
            let x = PDFAnnotation(bounds: a.bounds, forType: .square, withProperties: nil)
            x.color = PlatformColor(CNColor.accentDefault)
            x.interiorColor = fill.withAlphaComponent(0.25)
            x.border = border(width: 1.5, dashed: true)
            return [tagged(x)]
        case .ink:
            let x = PDFAnnotation(bounds: a.bounds, forType: .ink, withProperties: nil)
            let (r, g, b) = a.inkColor.rgb
            x.color = PlatformColor(red: r, green: g, blue: b, alpha: 1)
            x.border = border(width: a.inkWidth)
            for stroke in a.strokes { x.add(path(stroke.map(\.cg), origin: a.bounds.origin)) }
            return [tagged(x)]
        }
    }

    private static func quad(_ s: CGSize) -> [NSValue] {
        [CGPoint(x: 0, y: s.height), CGPoint(x: s.width, y: s.height), .zero, CGPoint(x: s.width, y: 0)].map(value)
    }

    private static func value(_ p: CGPoint) -> NSValue {
        #if os(macOS)
        NSValue(point: p)
        #else
        NSValue(cgPoint: p)
        #endif
    }

    private static func border(width: Double, dashed: Bool = false) -> PDFBorder {
        let b = PDFBorder()
        b.lineWidth = width
        if dashed { b.style = .dashed; b.dashPattern = [4, 3] }
        return b
    }

    /// Ink paths are relative to the annotation's origin.
    private static func path(_ points: [CGPoint], origin: CGPoint) -> PDFBezierPath {
        let p = PDFBezierPath()
        p.lineCapStyle = .round
        p.lineJoinStyle = .round
        for (i, pt) in points.enumerated() {
            let local = CGPoint(x: pt.x - origin.x, y: pt.y - origin.y)
            if i == 0 { p.move(to: local) } else {
                #if os(macOS)
                p.line(to: local)
                #else
                p.addLine(to: local)
                #endif
            }
        }
        return p
    }

    // MARK: Hit testing

    func hit(_ page: PDFPage, _ point: CGPoint) -> UUID? {
        for a in page.annotations.reversed() {
            guard let name = a.userName, name.hasPrefix(Self.prefix), a.bounds.insetBy(dx: -3, dy: -3).contains(point) else { continue }
            return UUID(uuidString: String(name.dropFirst(Self.prefix.count)))
        }
        return nil
    }

    private func pageIndex(_ page: PDFPage) -> Int { document?.index(for: page) ?? 0 }

    // MARK: Text selection

    /// The selection settles a moment after the mouse or finger stops, then the Selection Menu shows (or the mark is made).
    private func selectionChanged() {
        selectionWork?.cancel()
        if currentSelection == nil || (currentSelection?.string ?? "").isEmpty {
            if model?.pending != nil { model?.pending = nil }
            return
        }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                #if os(macOS)
                if NSEvent.pressedMouseButtons != 0 { self.selectionChanged(); return }
                #else
                if self.touches.isDown { return } // the finger is still on the glass: it settles when it lifts
                #endif
                self.model?.selectionEnded()
            }
        }
        selectionWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    // MARK: Area and ink

    private func beginDrag(_ page: PDFPage, _ point: CGPoint) {
        dragPage = page
        dragPoints = [point]
    }

    private func continueDrag(_ point: CGPoint, straight: Bool = false) {
        guard let page = dragPage, let first = dragPoints.first else { return }
        if tool == .ink { dragPoints = straight ? [first, point] : dragPoints + [point] } else { dragPoints = [first, point] }
        if let preview { page.removeAnnotation(preview) }
        let shape: PDFAnnotation
        if tool == .ink, let model {
            let xs = dragPoints.map(\.x), ys = dragPoints.map(\.y)
            let pad = model.inkWidth + 2
            let bounds = CGRect(x: xs.min()! - pad, y: ys.min()! - pad, width: xs.max()! - xs.min()! + 2 * pad,
                                height: ys.max()! - ys.min()! + 2 * pad)
            shape = PDFAnnotation(bounds: bounds, forType: .ink, withProperties: nil)
            let (r, g, b) = model.inkColor.rgb
            shape.color = PlatformColor(red: r, green: g, blue: b, alpha: 1)
            shape.border = Self.border(width: model.inkWidth)
            shape.add(Self.path(dragPoints, origin: bounds.origin))
        } else {
            shape = PDFAnnotation(bounds: dragRect, forType: .square, withProperties: nil)
            shape.color = PlatformColor(CNColor.accentDefault)
            shape.interiorColor = PlatformColor(CNColor.accentDefault).withAlphaComponent(0.06)
            shape.border = Self.border(width: 1.5, dashed: true)
        }
        shape.userName = "cn-preview"
        page.addAnnotation(shape)
        preview = shape
    }

    private var dragRect: CGRect {
        guard let a = dragPoints.first, let b = dragPoints.last else { return .zero }
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    private func endDrag() {
        guard let page = dragPage else { return }
        if let preview { page.removeAnnotation(preview) }
        preview = nil
        let index = pageIndex(page)
        if tool == .ink { model?.finishInk(page: index, points: dragPoints) } else { model?.finishArea(page: index, rect: dragRect) }
        dragPage = nil
        dragPoints = []
    }

    private var usesDrag: Bool { tool == .area || tool == .ink }

    // MARK: Platform

    #if os(macOS)
    private func platformSetUp() {
        guard let scroll = descendant(of: NSScrollView.self, in: self) else { return }
        scroll.contentView.postsBoundsChangedNotifications = true
        observers.append(NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification,
                                                                object: scroll.contentView, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.model?.viewportChanged() }
        })
    }

    private func toolChanged() {
        window?.invalidateCursorRects(for: self)
        if tool != .select { clearSelection() }
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        switch tool {
        case .note, .text, .area, .ink: addCursorRect(bounds, cursor: .crosshair)
        default: break
        }
    }

    private func location(_ event: NSEvent) -> (PDFPage, CGPoint)? {
        let p = convert(event.locationInWindow, from: nil)
        guard let page = page(for: p, nearest: true) else { return nil }
        return (page, convert(p, to: page))
    }

    /// A click on an annotation (or with the Note and Text tools) acts when the button comes up, so its menu
    /// or sticky note appears on release, not while it's still pressed.
    private var pendingClick: (page: Int, point: CGPoint, count: Int, hit: UUID?)?

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        pendingClick = nil
        guard let (page, point) = location(event), let model else { return super.mouseDown(with: event) }
        let hit = hit(page, point)
        let click = (page: pageIndex(page), point: point, count: event.clickCount, hit: hit)
        if usesDrag {
            // A box or drawing that's already there is selected, not drawn over.
            if hit != nil { pendingClick = click } else { beginDrag(page, point) }
            return
        }
        switch tool {
        case .select, .highlight, .underline:
            if hit != nil { pendingClick = click; return }
            if event.clickCount == 1 && model.focusedID != nil || model.stickyID != nil || model.menuID != nil {
                model.tapped(page: click.page, at: point, count: event.clickCount, hit: nil)
            }
            super.mouseDown(with: event)
        default:
            pendingClick = click
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if pendingClick != nil { return }
        guard usesDrag, dragPage != nil, let page = dragPage else { return super.mouseDragged(with: event) }
        let p = convert(convert(event.locationInWindow, from: nil), to: page)
        continueDrag(p, straight: event.modifierFlags.contains(.shift))
    }

    override func mouseUp(with event: NSEvent) {
        if let click = pendingClick {
            pendingClick = nil
            model?.tapped(page: click.page, at: click.point, count: click.count, hit: click.hit)
            return
        }
        guard usesDrag, dragPage != nil else { return super.mouseUp(with: event) }
        endDrag()
    }

    // MARK: Right-click: Garden's own short menu instead of PDFKit's (page layouts, Look Up, Services…)

    private var menuActions: [() -> Void] = []

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let model, let (page, point) = location(event) else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        menuActions = []
        func add(_ title: String, _ symbol: String? = nil, _ run: @escaping () -> Void) {
            let item = NSMenuItem(title: title, action: #selector(runMenuItem(_:)), keyEquivalent: "")
            item.target = self
            item.tag = menuActions.count
            if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
            menuActions.append(run)
            menu.addItem(item)
        }
        if let id = hit(page, point), let a = model.annotation(id) {
            if a.kind != .ink {
                for code in model.codebooks.selected.codes {
                    add(code.name) { model.recode(id, to: code) }
                    menu.items.last?.state = code.tag.caseInsensitiveCompare(model.codeTag(of: a)) == .orderedSame ? .on : .off
                }
                menu.addItem(.separator())
            }
            add("Remove", "trash") { model.delete(id) }
        } else if !(currentSelection?.string ?? "").isEmpty {
            model.holdSelectionForMenu()
            for code in model.codebooks.selected.codes { add("Highlight as \(code.name)") { model.code(code) } }
            menu.addItem(.separator())
            add("Underline", "underline") { model.code(model.currentCode, kind: .underline) }
            add("Note", "note.text") { model.noteOnSelection() }
            add("Copy with Citation", "doc.on.doc") { model.copySelection() }
            add("Add to Notes", "doc.badge.plus") { model.selectionToNotes() }
        } else {
            add("Zoom In", "plus.magnifyingglass") { [weak self] in self?.zoomIn(nil) }
            add("Zoom Out", "minus.magnifyingglass") { [weak self] in self?.zoomOut(nil) }
            add("Fit Width", "arrow.left.and.right") { [weak self] in self?.autoScales = true }
        }
        return menu
    }

    @objc private func runMenuItem(_ item: NSMenuItem) {
        guard menuActions.indices.contains(item.tag) else { return }
        menuActions[item.tag]()
    }

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .control, .option])
        if mods.isEmpty, let model {
            switch event.keyCode {
            // Return/Enter edits and Delete/Forward Delete removes the focused annotation; with
            // nothing focused they fall through so the keys keep their usual meaning.
            case 36 where model.focusedID != nil, 76 where model.focusedID != nil:
                model.editFocused(); return
            case 51 where model.focusedID != nil, 117 where model.focusedID != nil:
                model.deleteFocused(); return
            default:
                if let c = event.charactersIgnoringModifiers?.first, model.key(c) { return }
            }
        }
        super.keyDown(with: event)
    }

    private func descendant<T: NSView>(of type: T.Type, in view: NSView) -> T? {
        for sub in view.subviews {
            if let match = sub as? T { return match }
            if let match = descendant(of: type, in: sub) { return match }
        }
        return nil
    }
    #else
    private lazy var tap: UITapGestureRecognizer = {
        let g = UITapGestureRecognizer(target: self, action: #selector(onTap(_:)))
        g.cancelsTouchesInView = false
        g.delegate = SimultaneousTaps.shared
        return g
    }()
    private lazy var doubleTap: UITapGestureRecognizer = {
        let g = UITapGestureRecognizer(target: self, action: #selector(onTap(_:)))
        g.numberOfTapsRequired = 2
        g.cancelsTouchesInView = false
        g.delegate = SimultaneousTaps.shared
        return g
    }()
    /// Area and ink draw with one finger or Apple Pencil; two fingers keep scrolling.
    private lazy var pan: UIPanGestureRecognizer = {
        let g = UIPanGestureRecognizer(target: self, action: #selector(onPan(_:)))
        g.maximumNumberOfTouches = 1
        g.isEnabled = false
        return g
    }()
    private var offsetObservation: NSKeyValueObservation?
    private weak var scroller: UIScrollView?

    /// Whether a finger is on the page, so the Selection Menu waits until it lifts.
    fileprivate lazy var touches: TouchWatcher = {
        let g = TouchWatcher()
        g.onLift = { [weak self] in
            guard let self, !(self.currentSelection?.string ?? "").isEmpty else { return }
            self.selectionChanged()
        }
        return g
    }()

    private func platformSetUp() {
        addGestureRecognizer(touches)
        addGestureRecognizer(tap)
        addGestureRecognizer(doubleTap)
        addGestureRecognizer(pan)
        scroller = descendant(of: UIScrollView.self, in: self)
        offsetObservation = scroller?.observe(\.contentOffset) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.model?.viewportChanged() }
        }
    }

    private func toolChanged() {
        pan.isEnabled = usesDrag
        scroller?.panGestureRecognizer.minimumNumberOfTouches = usesDrag ? 2 : 1
        if tool != .select { clearSelection() }
    }

    override var canBecomeFirstResponder: Bool { true }

    @objc private func onTap(_ g: UITapGestureRecognizer) {
        guard g.state == .ended, let model else { return }
        if !isFirstResponder { becomeFirstResponder() }
        let p = g.location(in: self)
        guard let page = page(for: p, nearest: true) else { return }
        let point = convert(p, to: page)
        let hit = hit(page, point)
        // Area and Ink: a tap selects a box or drawing that's already there.
        if usesDrag && hit == nil { return }
        model.tapped(page: pageIndex(page), at: point, count: g.numberOfTapsRequired, hit: hit)
    }

    @objc private func onPan(_ g: UIPanGestureRecognizer) {
        let p = g.location(in: self)
        switch g.state {
        case .began:
            guard let page = page(for: p, nearest: true) else { return }
            beginDrag(page, convert(p, to: page))
        case .changed:
            guard let page = dragPage else { return }
            // Shift on a hardware keyboard draws straight lines, as on Mac.
            continueDrag(convert(p, to: page), straight: g.modifierFlags.contains(.shift))
        case .ended:
            endDrag()
        default:
            if let page = dragPage, let preview { page.removeAnnotation(preview) }
            preview = nil
            dragPage = nil
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var handled = false
        if let model {
            for press in presses {
                guard let key = press.key, key.modifierFlags.intersection([.command, .control, .alternate]).isEmpty else { continue }
                switch key.keyCode {
                case .keyboardReturnOrEnter where model.focusedID != nil, .keypadEnter where model.focusedID != nil: model.editFocused(); handled = true
                case .keyboardDeleteOrBackspace where model.focusedID != nil, .keyboardDeleteForward where model.focusedID != nil: model.deleteFocused(); handled = true
                default:
                    if let c = key.charactersIgnoringModifiers.first, model.key(c) { handled = true }
                }
            }
        }
        if !handled { super.pressesBegan(presses, with: event) }
    }

    private func descendant<T: UIView>(of type: T.Type, in view: UIView) -> T? {
        for sub in view.subviews {
            if let match = sub as? T { return match }
            if let match = descendant(of: type, in: sub) { return match }
        }
        return nil
    }
    #endif
}

#if os(iOS)
/// Watches fingers on the page without taking them from PDFKit: it never recognizes, never cancels anything.
final class TouchWatcher: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private(set) var isDown = false
    var onLift: () -> Void = {}

    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { isDown = true }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { lifted(event) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { lifted(event) }

    private func lifted(_ event: UIEvent) {
        let stillDown = (event.allTouches ?? []).contains { $0.phase != .ended && $0.phase != .cancelled }
        guard !stillDown else { return }
        isDown = false
        state = .failed
        onLift()
    }

    override func reset() { isDown = false }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

/// Lets the reader's taps run alongside PDFKit's own (text selection, links).
private final class SimultaneousTaps: NSObject, UIGestureRecognizerDelegate {
    static let shared = SimultaneousTaps()
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}
#endif

/// SwiftUI wrapper. Passing the annotations and focus in makes SwiftUI call `update` when they change.
struct ReaderPage {
    let model: ReaderModel
    let annotations: [ReaderAnnotation]
    let focusedID: UUID?
    let tool: ReaderTool
}

#if os(macOS)
extension ReaderPage: NSViewRepresentable {
    func makeNSView(context: Context) -> ReaderPDFView {
        let view = ReaderPDFView()
        view.setUp(model: model)
        return view
    }
    func updateNSView(_ view: ReaderPDFView, context: Context) {
        view.tool = tool
        view.sync(annotations, focus: focusedID)
    }
}
#else
extension ReaderPage: UIViewRepresentable {
    func makeUIView(context: Context) -> ReaderPDFView {
        let view = ReaderPDFView()
        view.setUp(model: model)
        return view
    }
    func updateUIView(_ view: ReaderPDFView, context: Context) {
        view.tool = tool
        view.sync(annotations, focus: focusedID)
    }
}
#endif
