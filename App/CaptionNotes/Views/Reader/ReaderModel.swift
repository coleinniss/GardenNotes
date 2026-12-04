//  ReaderModel.swift
//  State and actions for one open PDF in the reader (Figma page 17, RD1–RD7).
//  Annotations live in NoteStore; this owns the tool, panes, filters, Find and the link to the PDFView.

import SwiftUI
import PDFKit
import CaptionNotesUI
#if os(macOS)
import AppKit
typealias PlatformImage = NSImage
#else
import UIKit
typealias PlatformImage = UIImage
#endif

/// Text selected on a page, waiting for the Selection Menu (RD2).
struct PendingSelection: Equatable {
    var page: Int
    var rects: [CGRect]
    var text: String
}

struct FindMatch: Identifiable {
    let id: Int
    let page: Int
    let selection: PDFSelection
    let before: String
    let match: String
    let after: String
}

struct OutlineEntry: Identifiable {
    let id: Int
    let label: String
    let depth: Int
    let page: Int?
}

enum ReaderTab: String, CaseIterable, Identifiable {
    case pages = "Pages", outline = "Outline", annotations = "Annotations", search = "Search"
    var id: String { rawValue }
}

@MainActor @Observable
final class ReaderModel {
    let noteID: Note.ID
    let attachmentID: Attachment.ID
    @ObservationIgnored private weak var store: NoteStore?
    @ObservationIgnored private weak var router: Router?
    @ObservationIgnored weak var pdfView: ReaderPDFView?
    let document: PDFDocument?
    let outline: [OutlineEntry]

    var tool: ReaderTool = .select {
        didSet {
            pdfView?.tool = tool
            if tool != oldValue { pending = nil }
        }
    }
    /// Color for new highlights, underlines, notes and areas.
    var color: HighlightColor = .yellow
    var inkColor: InkColor = .red
    var inkWidth: Double = 2

    var tab: ReaderTab = .pages
    var showsSidebar = true
    var showsNotes = true

    /// The codebook the Selection Menu codes with (shared with live sessions), and its editor.
    var codebooks = CodebookLibrary.load() { didSet { if codebooks != oldValue { codebooks.save() } } }
    /// The code the highlighter and underline tools use (picked in the toolbar): its color and #tag.
    var codeTag: String?
    var currentCode: Code {
        let codes = codebooks.selected.codes
        return codes.first { $0.tag == codeTag } ?? codes.first { $0.color == color } ?? codes.first
            ?? Code(name: color.name, tag: color.defaultTag, color: color)
    }
    func pick(_ code: Code) {
        codeTag = code.tag
        color = code.color
    }
    var showsCodebooks = false
    /// The caret in the notes pane: coded quotes go in here, like in a live session.
    var notesSelection = NSRange(location: 0, length: 0)
    /// Bumped to put the caret back in the notes.
    var notesFocus = 0

    private(set) var pageIndex = 0
    private(set) var scale: CGFloat = 1

    /// Selected in the list and ringed on the page.
    var focusedID: UUID?
    /// Being edited in place in the list (RD3).
    var editingID: UUID?
    /// Sticky note or text box open beside the page (RD4).
    var stickyID: UUID?
    /// The small menu beside an annotation tapped on the page (codes and Remove). Opens when the click or tap is released.
    var menuID: UUID?
    /// The same menu for a quote card clicked in the notes: the card's text range, its link, and where it is in the notes.
    var cardMenu: CardMenu?

    struct CardMenu: Equatable {
        var range: NSRange
        var link: String?
        var rect: CGRect
    }

    var filter = AnnotationFilter()
    var pending: PendingSelection?

    var finding = false
    var findQuery = ""
    private(set) var matches: [FindMatch] = []
    private(set) var matchIndex = 0
    /// Bumped to put the caret in the Find field.
    private(set) var findFocusToken = 0

    /// Bumped when the page scrolls or zooms, so things placed over the page follow it.
    private(set) var viewportTick = 0

    @ObservationIgnored private var thumbnails: [Int: Image] = [:]
    @ObservationIgnored private var areaImages: [String: Image] = [:]

    init(noteID: Note.ID, attachmentID: Attachment.ID, store: NoteStore, router: Router) {
        self.noteID = noteID
        self.attachmentID = attachmentID
        self.store = store
        self.router = router
        // Until you click into the notes, coded quotes go at the end of them.
        notesSelection = NSRange(location: ((store.note(noteID)?.body ?? "") as NSString).length, length: 0)
        let attachment = store.note(noteID)?.attachments.first { $0.id == attachmentID }
        let doc = attachment?.fileURL.flatMap { PDFDocument(url: $0) }
        document = doc
        outline = Self.flatten(doc)
        resolveMissingRects()
        #if DEBUG
        // Screenshots: `-CNReaderFind "ATP"`, `-CNReaderFilter peach`, `-CNReaderEdit` (edits the last annotation).
        let args = ProcessInfo.processInfo.arguments
        func arg(_ name: String) -> String? { args.firstIndex(of: name).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in
            if let q = arg("-CNReaderFind") { findQuery = q; startFind() }
            if let c = arg("-CNReaderFilter").flatMap(HighlightColor.init(rawValue:)) { filter.colors = [c]; step(1) }
            if args.contains("-CNReaderAddToNotes") { annotations.prefix(2).forEach(addToNotes) }
            if args.contains("-CNReaderEdit"), let last = annotations.last { focus(last.id); edit(last.id) }
            // `-CNReaderSelect "words"` selects those words on the page (shows the Selection Menu);
            // `-CNReaderCode` then codes them with the codebook's first code.
            if let words = arg("-CNReaderSelect"), let doc = document,
               let sel = doc.findString(words, withOptions: .caseInsensitive).first, let page = sel.pages.first {
                let index = doc.index(for: page)
                let rects = sel.selectionsByLine().map { $0.bounds(for: page) }
                go(toPage: index)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
                    pdfView?.setCurrentSelection(sel, animate: false)
                    pending = PendingSelection(page: index, rects: rects, text: sel.string ?? words)
                    if args.contains("-CNReaderCode"), let first = codebooks.selected.codes.first { code(first) }
                if args.contains("-CNReaderNote") { noteOnSelection() }
                }
            }
        }
        #endif
        moveAnnotationsIntoNotes()
        notesSelection = NSRange(location: ((store.note(noteID)?.body ?? "") as NSString).length, length: 0)
    }

    // MARK: Reading

    var note: Note? { store?.note(noteID) }
    var attachment: Attachment? { note?.attachments.first { $0.id == attachmentID } }

    /// In reading order.
    var annotations: [ReaderAnnotation] {
        (store?.annotations(attachmentID, in: noteID) ?? []).sorted(by: ReaderAnnotation.readingOrder)
    }

    /// What the list shows and ⌘[ / ⌘] step through.
    var visibleAnnotations: [ReaderAnnotation] { annotations.filter(filter.matches) }

    func annotation(_ id: UUID?) -> ReaderAnnotation? {
        guard let id else { return nil }
        return annotations.first { $0.id == id }
    }

    var pageCount: Int { document?.pageCount ?? attachment?.pageCount ?? 0 }

    var allTags: [String] {
        var seen = Set<String>(), result: [String] = []
        for t in annotations.flatMap(\.tags) where seen.insert(t.lowercased()).inserted { result.append(t) }
        return result.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Tags to suggest while adding one to an annotation.
    func tagSuggestions(for prefix: String, excluding: [String]) -> [String] {
        let p = prefix.lowercased().trimmingCharacters(in: .whitespaces)
        let taken = Set(excluding.map { $0.lowercased() })
        var pool = HighlightColor.allCases.map(\.defaultTag) + allTags + (store?.allTags ?? [])
        var seen = Set<String>()
        pool = pool.filter { seen.insert($0.lowercased()).inserted && !taken.contains($0.lowercased()) }
        let matches = pool.filter { p.isEmpty || p == "#" || $0.lowercased().hasPrefix(p.hasPrefix("#") ? p : "#" + p) }
        return Array(matches.prefix(4))
    }

    // MARK: Writing

    private func commit(_ change: (inout [ReaderAnnotation]) -> Void) {
        store?.updateAnnotations(attachmentID, in: noteID, change)
    }

    func update(_ id: UUID, _ change: (inout ReaderAnnotation) -> Void) {
        commit { list in
            if let i = list.firstIndex(where: { $0.id == id }) { change(&list[i]) }
        }
    }

    private func add(_ a: ReaderAnnotation) {
        commit { $0.append(a) }
        focusedID = a.id
    }

    /// Removing is reversible, so it uses Undo instead of a confirm dialog. Its quote card in the notes goes too.
    func delete(_ id: UUID) {
        var removed: (ReaderAnnotation, Int)?
        commit { list in
            if let i = list.firstIndex(where: { $0.id == id }) { removed = (list.remove(at: i), i) }
        }
        if focusedID == id { focusedID = nil }
        if editingID == id { editingID = nil }
        if stickyID == id { stickyID = nil }
        if menuID == id { menuID = nil }
        guard let (a, index) = removed else { return }
        let card = cardRange(of: a).map(removeCardText)
        router?.showToast(Toast(.undo, "\(a.kind.title) removed", actionTitle: "Undo")) { [weak self] in
            self?.commit { $0.insert(a, at: min(index, $0.count)) }
            if let card { self?.putCardBack(card) }
        }
    }

    // MARK: Codes and Remove (the annotation menu, on the page and in the notes)

    /// The words a card quotes for this annotation.
    private func cardWords(_ a: ReaderAnnotation) -> String { a.kind == .note ? a.comment : a.quote }

    private func cardRange(of a: ReaderAnnotation) -> NSRange? {
        guard let attachment, let body = note?.body, !cardWords(a).isEmpty else { return nil }
        return LiveQuote.cardRange(quoting: cardWords(a), source: a.citation(in: attachment), in: body)
    }

    private func removeCardText(_ range: NSRange) -> (at: Int, text: String)? {
        guard let store, let body = note?.body, NSMaxRange(range) <= (body as NSString).length else { return nil }
        let cut = LiveQuote.removing(card: range, from: body)
        store.update(noteID) { $0.body = cut.body }
        notesSelection = NSRange(location: min(cut.at, (cut.body as NSString).length), length: 0)
        return (cut.at, cut.text)
    }

    private func putCardBack(_ card: (at: Int, text: String)?) {
        guard let card, let store, let body = note?.body else { return }
        let ns = body as NSString
        store.update(noteID) { $0.body = ns.replacingCharacters(in: NSRange(location: min(card.at, ns.length), length: 0), with: card.text) }
    }

    /// The code an annotation is filed under: its first #tag that's a code, else its color's tag.
    func codeTag(of a: ReaderAnnotation) -> String {
        a.tags.first { Codebook.code(forTag: $0) != nil } ?? a.color.defaultTag
    }

    /// Another code: the annotation takes its color, its #tag replaces the old code's, and its card in the notes says so.
    func recode(_ id: UUID, to code: Code) {
        guard let a = annotation(id) else { return }
        let old = codeTag(of: a)
        let range = cardRange(of: a)
        update(id) { x in
            x.color = code.color
            if let i = x.tags.firstIndex(where: { $0.caseInsensitiveCompare(old) == .orderedSame }) { x.tags[i] = code.tag }
            else if !x.tags.contains(code.tag) { x.tags.insert(code.tag, at: 0) }
        }
        if let range, let body = note?.body, let new = LiveQuote.retag(card: range, to: code.tag, in: body) {
            store?.update(noteID) { $0.body = new }
        }
    }

    /// The annotation a quote card in the notes stands for.
    func annotation(forQuoteLink link: String?) -> ReaderAnnotation? {
        guard let link, let place = LiveQuote.page(forLink: link) else { return nil }
        let words = place.quote.lowercased()
        guard !words.isEmpty else { return nil }
        return annotations.first(where: { $0.page == place.page && cardWords($0).lowercased() == words })
            ?? annotations.first(where: { $0.page == place.page && cardWords($0).lowercased().contains(words) })
    }

    /// A card's menu › a code: the card and its highlight both change.
    func recodeCard(_ menu: CardMenu, to code: Code) {
        if let a = annotation(forQuoteLink: menu.link) {
            recode(a.id, to: code)
        } else if let body = note?.body, let new = LiveQuote.retag(card: menu.range, to: code.tag, in: body) {
            store?.update(noteID) { $0.body = new }
        }
        cardMenu = nil
    }

    /// A card's menu › Remove: the card leaves the notes and its highlight leaves the page. Undo puts both back.
    func removeCard(_ menu: CardMenu) {
        cardMenu = nil
        if let a = annotation(forQuoteLink: menu.link) { delete(a.id); return }
        guard let card = removeCardText(menu.range) else { return }
        router?.showToast(Toast(.undo, "Quote removed", actionTitle: "Undo")) { [weak self] in self?.putCardBack(card) }
    }

    /// Quote it into the reading note with a citation.
    func addToNotes(_ a: ReaderAnnotation) {
        guard let attachment else { return }
        store?.appendToNote(a.quoteMarkdown(in: attachment), noteID: noteID)
        showsNotes = true
        router?.showToast(Toast(.success, "Added to Reading notes"))
    }

    func copy(_ a: ReaderAnnotation) {
        guard let attachment else { return }
        let text = a.kind == .note ? a.comment : a.quote
        Pasteboard.copy("“\(text)” (\(a.citation(in: attachment)))")
    }

    func addTag(_ raw: String, to id: UUID) {
        var tag = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: " ", with: "-")
        guard !tag.isEmpty, tag != "#" else { return }
        if !tag.hasPrefix("#") { tag = "#" + tag }
        update(id) { a in if !a.tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) { a.tags.append(tag) } }
    }

    func removeTag(_ tag: String, from id: UUID) { update(id) { $0.tags.removeAll { $0 == tag } } }

    /// Changing the color swaps the old color's tag for the new one's (peach = #exam).
    func setColor(_ color: HighlightColor, for id: UUID) {
        update(id) { a in
            let old = a.color.defaultTag
            a.color = color
            if let i = a.tags.firstIndex(of: old) { a.tags[i] = color.defaultTag }
        }
    }

    // MARK: Selection (RD2)

    /// Called when a text selection on the page settles.
    func selectionEnded() {
        guard let selection = currentSelection() else { pending = nil; return }
        guard selection != pending else { return }
        switch tool {
        // The tools code with the toolbar's code: highlight (or underline) in its color, tagged, into the notes.
        case .highlight: self.code(currentCode, kind: .highlight, from: selection)
        case .underline: self.code(currentCode, kind: .underline, from: selection)
        default: pending = selection
        }
    }

    /// The text selected on the page now, as the Selection Menu would use it.
    func currentSelection() -> PendingSelection? {
        guard let view = pdfView, let doc = document, let sel = view.currentSelection, let page = sel.pages.first else { return nil }
        let text = (sel.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let rects = Self.lineRects(sel, on: page)
        guard !text.isEmpty, !rects.isEmpty else { return nil }
        return PendingSelection(page: doc.index(for: page), rects: rects, text: text)
    }

    /// Right-click on selected words: the menu's items act on them, whatever tool is picked (nothing is marked yet).
    func holdSelectionForMenu() {
        menuID = nil
        if let s = currentSelection() { pending = s }
    }

    /// One tap on a color highlights and adds that color's tag.
    func mark(_ kind: ReaderAnnotation.Kind, color: HighlightColor, from selection: PendingSelection? = nil) {
        guard let s = selection ?? pending else { return }
        let a = ReaderAnnotation(kind: kind, color: color, page: s.page, rects: s.rects, quote: s.text, tags: [color.defaultTag])
        add(a)
        clearSelection()
        AccessibilityNotification.Announcement("\(color.name) \(kind.title.lowercased()) added").post()
    }

    /// Selection Menu › Note: the words are highlighted with the toolbar's code (its color, its #tag, a card in the
    /// notes, as the highlighter would), and a sticky note opens beside them for your comment.
    func noteOnSelection() {
        guard let s = pending, let doc = document, let page = doc.page(at: s.page) else { return }
        let code = currentCode
        self.code(code, kind: .highlight, from: s, focusNotes: false)
        let box = page.bounds(for: .cropBox)
        let union = s.rects.reduce(CGRect.null) { $0.union($1) }
        let x = min(union.maxX + 6, box.maxX - 22)
        var a = ReaderAnnotation(kind: .note, color: code.color, page: s.page,
                                 rects: [CGRect(x: x, y: union.maxY - 20, width: 20, height: 20)], quote: s.text)
        a.tags = []
        add(a)
        stickyID = a.id
        editingID = nil
        clearSelection()
    }

    func copySelection() {
        guard let s = pending, let attachment else { return }
        Pasteboard.copy("“\(s.text)” (\(attachment.title), p. \(s.page + 1))")
        clearSelection()
        router?.showToast(Toast(.success, "Copied with citation"))
    }

    /// Selection Menu › a code: highlight in the code's color, tagged with it, and quoted into the notes at the
    /// caret as a card citing the page ("> — Cell Biology, p. 12 · #finding"). Undo takes back both.
    /// `focusNotes`: put the caret back in the notes (not when a sticky note is about to take it).
    func code(_ code: Code, kind: ReaderAnnotation.Kind = .highlight, from selection: PendingSelection? = nil, focusNotes: Bool = true) {
        guard let s = selection ?? pending, let attachment, let store, let body = store.note(noteID)?.body else { return }
        let a = ReaderAnnotation(kind: kind, color: code.color, page: s.page, rects: s.rects, quote: s.text, tags: [code.tag])
        add(a)
        clearSelection()
        let quote = LiveQuote.quote(s.text, source: a.citation(in: attachment), code: code)
        let put = LiveQuote.insert(quote, into: body, at: NSMaxRange(notesSelection))
        store.update(noteID) { $0.body = put.body }
        notesSelection = NSRange(location: put.cursor, length: 0)
        if focusNotes { notesFocus += 1 }
        showsNotes = true
        AccessibilityNotification.Announcement("Coded \(code.name), added to notes").post()
        router?.showToast(Toast(.success, "Added to notes as \(code.tag)", actionTitle: "Undo")) { [weak self, weak store] in
            guard let self else { return }
            self.commit { $0.removeAll { $0.id == a.id } }
            if self.focusedID == a.id { self.focusedID = nil }
            if let store, let now = store.note(self.noteID)?.body, let undone = LiveQuote.remove(put, from: now) {
                store.update(self.noteID) { $0.body = undone }
            }
        }
    }

    /// A coded quote's words were clicked in the notes: go to its highlight (or at least its page).
    func jump(toQuote link: String) {
        guard let place = LiveQuote.page(forLink: link) else { return }
        if let match = annotation(forQuoteLink: link) {
            focus(match.id)
        } else {
            go(toPage: place.page)
        }
    }

    func selectionToNotes() {
        guard let s = pending else { return }
        addToNotes(ReaderAnnotation(kind: .highlight, color: color, page: s.page, quote: s.text))
        clearSelection()
    }

    func clearSelection() {
        pending = nil
        pdfView?.clearSelection()
    }

    // MARK: Page events

    /// A tap or click on the page. `hit` is the annotation under it, if any.
    func tapped(page: Int, at point: CGPoint, count: Int, hit: UUID?) {
        switch tool {
        case .select, .highlight, .underline, .area, .ink:
            if let hit {
                focus(hit, scroll: false)
                pending = nil
                if count >= 2 { menuID = nil; edit(hit) } else { menuID = hit }
            } else {
                focusedID = nil
                editingID = nil
                menuID = nil
                closeSticky()
            }
        case .note:
            if let hit { focus(hit, scroll: false); return }
            closeSticky()
            let a = ReaderAnnotation(kind: .note, color: color, page: page,
                                     rects: [CGRect(x: point.x - 10, y: point.y - 10, width: 20, height: 20)])
            add(a)
            stickyID = a.id
            showSidebarList()
        case .text:
            if let hit { focus(hit, scroll: false); return }
            closeSticky()
            let a = ReaderAnnotation(kind: .text, color: color, page: page,
                                     rects: [CGRect(x: point.x, y: point.y - 20, width: 200, height: 22)])
            add(a)
            stickyID = a.id
        case .eraser:
            // The Eraser removes whole strokes.
            if let hit, let a = annotation(hit), a.kind == .ink { delete(hit) }
        }
    }

    /// Area: drag a box around a figure or equation. Its text (if the PDF has a text layer) makes it searchable.
    func finishArea(page: Int, rect: CGRect) {
        guard rect.width > 8, rect.height > 8, let p = document?.page(at: page) else { return }
        let text = (p.selection(for: rect)?.string ?? "")
            .replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        add(ReaderAnnotation(kind: .area, color: color, page: page, rects: [rect], quote: text))
        showSidebarList()
    }

    func finishInk(page: Int, points: [CGPoint]) {
        guard points.count > 1 else { return }
        let xs = points.map(\.x), ys = points.map(\.y)
        let pad = inkWidth + 2
        let bounds = CGRect(x: xs.min()! - pad, y: ys.min()! - pad,
                            width: xs.max()! - xs.min()! + pad * 2, height: ys.max()! - ys.min()! + pad * 2)
        var a = ReaderAnnotation(kind: .ink, color: color, page: page, rects: [bounds])
        a.strokes = [points.map(PagePoint.init)]
        a.inkColor = inkColor
        a.inkWidth = inkWidth
        commit { $0.append(a) }
    }

    func key(_ c: Character) -> Bool {
        guard let t = ReaderTool.forKey(c) else { return false }
        tool = t
        AccessibilityNotification.Announcement("\(t.title) tool").post()
        return true
    }

    func editFocused() { if let id = focusedID { edit(id) } }
    func deleteFocused() { if let id = focusedID { delete(id) } }

    // MARK: Focus and editing

    func focus(_ id: UUID, scroll: Bool = true) {
        if menuID != id { menuID = nil }
        focusedID = id
        if editingID != id { editingID = nil }
        guard scroll, let a = annotation(id), let view = pdfView, let page = document?.page(at: a.page) else { return }
        if a.rects.isEmpty {
            view.go(to: page)
        } else {
            view.go(to: a.bounds.insetBy(dx: -40, dy: -120), on: page)
        }
    }

    func edit(_ id: UUID) {
        focusedID = id
        editingID = id
        closeSticky()
        showSidebarList()
    }

    func finishEditing() {
        if let id = editingID, let a = annotation(id), a.kind == .text, a.quote.isEmpty { commit { $0.removeAll { $0.id == id } } }
        editingID = nil
    }

    /// Done on the sticky note. An empty note or text box isn't kept.
    func closeSticky() {
        guard let id = stickyID else { return }
        stickyID = nil
        if let a = annotation(id), (a.kind == .note && a.comment.isEmpty) || (a.kind == .text && a.quote.isEmpty) {
            commit { $0.removeAll { $0.id == id } }
            if focusedID == id { focusedID = nil }
        }
    }

    /// The annotations are listed in the notes now (as cards), so there's no list to show: open the notes.
    private func showSidebarList() {
        showsNotes = true
    }

    /// Annotations made before the notes listed them go into the notes once, as cards in reading order.
    private func moveAnnotationsIntoNotes() {
        guard let store, let attachment, !attachment.annotationsInNotes, let note = store.note(noteID) else { return }
        let cards = annotations.compactMap { LiveQuote.card(for: $0, in: attachment) }
            .filter { card in !note.body.contains(card.components(separatedBy: "\n").first ?? card) }
        store.update(noteID) { n in
            if !cards.isEmpty {
                let body = n.body.trimmingCharacters(in: .whitespacesAndNewlines)
                n.body = (body.isEmpty ? "" : n.body.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) + "\n\n")
                    + cards.joined(separator: "\n\n") + "\n"
            }
            if let i = n.attachments.firstIndex(where: { $0.id == attachmentID }) { n.attachments[i].annotationsInNotes = true }
        }
    }

    /// ⌘[ and ⌘]: step through the list (only the filtered ones when a filter is on), wrapping around.
    func step(_ delta: Int) {
        let list = visibleAnnotations
        guard !list.isEmpty else { return }
        let current = list.firstIndex { $0.id == focusedID }
        let next = current.map { ($0 + delta + list.count) % list.count } ?? (delta > 0 ? 0 : list.count - 1)
        focus(list[next].id)
    }

    var focusedIndexInVisible: Int? { visibleAnnotations.firstIndex { $0.id == focusedID } }

    // MARK: Pages and zoom

    func go(toPage index: Int) {
        guard let page = document?.page(at: index) else { return }
        pdfView?.go(to: page)
    }

    func zoom(_ factor: CGFloat) {
        guard let view = pdfView else { return }
        view.autoScales = false
        view.scaleFactor = min(max(view.scaleFactor * factor, view.minScaleFactor), view.maxScaleFactor)
    }

    var zoomPercent: Int { Int((scale * 100).rounded()) }

    func viewportChanged() {
        viewportTick &+= 1
        guard let view = pdfView, let doc = document else { return }
        if let page = view.currentPage { pageIndex = doc.index(for: page) }
        scale = view.scaleFactor
        // The Selection Menu belongs to a selection; if that selection is gone (clicked away), so is the menu.
        if pending != nil, view.currentSelection == nil { pending = nil }
    }

    /// Where a rect on a page is in the PDF view, top-left origin (for things placed over the page).
    func viewRect(page: Int, rect: CGRect) -> CGRect? {
        _ = viewportTick
        guard let view = pdfView, let p = document?.page(at: page) else { return nil }
        var r = view.convert(rect, from: p)
        #if os(macOS)
        if !view.isFlipped { r.origin.y = view.bounds.height - r.maxY }
        #endif
        return r
    }

    // MARK: Find in PDF (RD7)

    func startFind() {
        if !finding {
            finding = true
            tab = .search
            showsSidebar = true
            if !findQuery.isEmpty { runFind() }
        }
        findFocusToken &+= 1
    }

    func closeFind() {
        finding = false
        matches = []
        pdfView?.highlightedSelections = nil
        if tab == .search { tab = .pages }
    }

    func runFind() {
        let q = findQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let doc = document, !q.isEmpty else {
            matches = []
            pdfView?.highlightedSelections = nil
            return
        }
        let found = doc.findString(q, withOptions: [.caseInsensitive])
        matches = found.enumerated().map { i, sel in
            let page = sel.pages.first.map { doc.index(for: $0) } ?? 0
            return Self.match(i, sel, page: page, query: q)
        }
        // Start at the first match on or after the page being read.
        matchIndex = matches.firstIndex { $0.page >= pageIndex } ?? 0
        showMatch()
        AccessibilityNotification.Announcement(matches.isEmpty ? "No matches" : "\(matches.count) matches").post()
    }

    /// Return / Shift-Return.
    func stepMatch(_ delta: Int) {
        guard !matches.isEmpty else { return }
        matchIndex = (matchIndex + delta + matches.count) % matches.count
        showMatch()
    }

    func showMatch(_ index: Int) {
        guard matches.indices.contains(index) else { return }
        matchIndex = index
        showMatch()
    }

    private func showMatch() {
        guard let view = pdfView else { return }
        let current = PlatformColor(CNColor.accentDefault).withAlphaComponent(0.3)
        let others = PlatformColor(Palette.hlYellow)
        view.highlightedSelections = matches.enumerated().map { i, m in
            m.selection.color = i == matchIndex ? current : others
            return m.selection
        }
        if matches.indices.contains(matchIndex) { view.go(to: matches[matchIndex].selection) }
    }

    // MARK: Images

    func thumbnail(_ index: Int) -> Image? {
        if let image = thumbnails[index] { return image }
        guard let page = document?.page(at: index) else { return nil }
        let image = Image(platformImage: page.thumbnail(of: CGSize(width: 168, height: 216), for: .cropBox))
        thumbnails[index] = image
        return image
    }

    /// The boxed part of the page, for an area annotation's card.
    func areaImage(_ a: ReaderAnnotation) -> Image? {
        let key = "\(a.id)-\(a.rects.first.map { "\($0.x),\($0.y),\($0.width),\($0.height)" } ?? "")"
        if let image = areaImages[key] { return image }
        guard let page = document?.page(at: a.page), let rect = a.rects.first?.cg else { return nil }
        let box = page.bounds(for: .cropBox)
        let scale: CGFloat = 2
        let full = page.thumbnail(of: CGSize(width: box.width * scale, height: box.height * scale), for: .cropBox)
        #if os(macOS)
        guard let cg = full.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        #else
        guard let cg = full.cgImage else { return nil }
        #endif
        let s = CGFloat(cg.width) / box.width
        let crop = CGRect(x: (rect.minX - box.minX) * s, y: (box.maxY - rect.maxY) * s, width: rect.width * s, height: rect.height * s)
        guard let cropped = cg.cropping(to: crop.integral) else { return nil }
        let image = Image(decorative: cropped, scale: scale)
        areaImages[key] = image
        return image
    }

    // MARK: Commands from the menu bar

    func handle(_ action: ReaderAction) {
        switch action {
        case .back:
            // Esc closes the innermost thing first.
            if pending != nil { clearSelection() }
            else if stickyID != nil { closeSticky() }
            else if editingID != nil { finishEditing() }
            else if finding { closeFind() }
            else if tool != .select { tool = .select }
            else { router?.closePDF() }
        case .find: startFind()
        case .toggleNotes: showsNotes.toggle()
        case .previousAnnotation: step(-1)
        case .nextAnnotation: step(1)
        case .zoomIn: zoom(1.1)
        case .zoomOut: zoom(1 / 1.1)
        }
    }

    // MARK: Helpers

    /// Sample annotations (and any saved without positions) find their place from their text.
    private func resolveMissingRects() {
        guard let doc = document else { return }
        let missing = annotations.filter { $0.rects.isEmpty && !$0.quote.isEmpty }
        guard !missing.isEmpty else { return }
        var found: [UUID: (Int, [CGRect])] = [:]
        for a in missing {
            let order = [a.page] + (0..<doc.pageCount).filter { $0 != a.page }
            for i in order {
                guard let page = doc.page(at: i), let text = page.string else { continue }
                let range = Self.range(of: a.quote, in: text)
                guard range.location != NSNotFound, let sel = page.selection(for: range) else { continue }
                found[a.id] = (i, Self.lineRects(sel, on: page))
                break
            }
        }
        guard !found.isEmpty else { return }
        commit { list in
            for i in list.indices {
                if let (page, rects) = found[list[i].id] {
                    list[i].page = page
                    list[i].rects = rects.map(PageRect.init)
                }
            }
        }
    }

    /// Finds `quote` in page text where line breaks may stand in for spaces.
    static func range(of quote: String, in text: String) -> NSRange {
        let words = quote.split(whereSeparator: \.isWhitespace).map { NSRegularExpression.escapedPattern(for: String($0)) }
        guard !words.isEmpty else { return NSRange(location: NSNotFound, length: 0) }
        return (text as NSString).range(of: words.joined(separator: #"\s+"#), options: .regularExpression)
    }

    static func lineRects(_ selection: PDFSelection, on page: PDFPage) -> [CGRect] {
        selection.selectionsByLine()
            .filter { $0.pages.first == page }
            .map { $0.bounds(for: page) }
            .filter { $0.width > 0.5 && $0.height > 0.5 }
    }

    private static func match(_ i: Int, _ sel: PDFSelection, page: Int, query: String) -> FindMatch {
        let text = sel.string ?? query
        guard let context = sel.copy() as? PDFSelection else {
            return FindMatch(id: i, page: page, selection: sel, before: "", match: text, after: "")
        }
        context.extend(atStart: 36)
        context.extend(atEnd: 36)
        let full = (context.string ?? text).replacingOccurrences(of: "\n", with: " ")
        guard let r = full.range(of: text, options: .caseInsensitive) else {
            return FindMatch(id: i, page: page, selection: sel, before: "", match: text, after: "")
        }
        let before = String(full[..<r.lowerBound]), after = String(full[r.upperBound...])
        return FindMatch(id: i, page: page, selection: sel,
                         before: before.isEmpty ? "" : "…" + before.trimmingPrefixWhitespace,
                         match: String(full[r]), after: after.isEmpty ? "" : after + "…")
    }

    private static func flatten(_ doc: PDFDocument?) -> [OutlineEntry] {
        guard let doc, let root = doc.outlineRoot else { return [] }
        var result: [OutlineEntry] = []
        func walk(_ node: PDFOutline, depth: Int) {
            for i in 0..<node.numberOfChildren {
                guard let child = node.child(at: i) else { continue }
                let page = child.destination?.page.map { doc.index(for: $0) }
                result.append(OutlineEntry(id: result.count, label: child.label ?? "Untitled", depth: depth, page: page))
                walk(child, depth: depth + 1)
            }
        }
        walk(root, depth: 0)
        return result
    }
}

private extension String {
    var trimmingPrefixWhitespace: String { String(drop { $0.isWhitespace }) }
}

extension Image {
    init(platformImage: PlatformImage) {
        #if os(macOS)
        self.init(nsImage: platformImage)
        #else
        self.init(uiImage: platformImage)
        #endif
    }
}

enum Pasteboard {
    static func copy(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
}
