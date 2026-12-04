//  CaptionAnnotationViews.swift
//  Annotating captions like PDFs, live and afterwards (Figma C3):
//  - CaptionTranscriptView: the captions, with highlights, quick marks and find hits drawn on them.
//    Tap a line to select it; the selected line shows Color · Words · Tag · Note · To notes inline (it pushes, never covers).
//  - QuickMarkBar: one tap (⌃⌘1–6) marks what's being said as Question, Exam, Idea… without looking away.
//  - CaptionMarksSidebar: every highlight and mark in the order said; filter by text, color and tag; click to jump.

import SwiftUI
import CaptionNotesUI

// MARK: - Store helpers

extension NoteStore {
    func updateMarks(_ noteID: Note.ID, _ change: (inout [CaptionMark]) -> Void) {
        update(noteID) { change(&$0.captionMarks) }
    }

    func updateMark(_ id: CaptionMark.ID, in noteID: Note.ID, _ change: (inout CaptionMark) -> Void) {
        updateMarks(noteID) { marks in if let i = marks.firstIndex(where: { $0.id == id }) { change(&marks[i]) } }
    }

    /// Fix a misheard caption. Word highlights stay inside the corrected text.
    func correctCaption(_ lineID: UUID, to text: String, in noteID: Note.ID) {
        let clean = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        guard !clean.isEmpty else { return }
        update(noteID) { note in
            guard let i = note.transcript.firstIndex(where: { $0.id == lineID }) else { return }
            note.transcript[i].text = clean
            for j in note.captionMarks.indices where note.captionMarks[j].lineID == lineID { note.captionMarks[j].clamp(to: clean) }
        }
    }

    /// The second pass's commas and periods for a finished line. Skipped if the line was corrected by hand meanwhile;
    /// word highlights move with their words.
    func applyPunctuationFix(_ lineID: UUID, _ fix: PunctuationFix, in noteID: Note.ID) {
        update(noteID, touch: false) { note in
            guard let i = note.transcript.firstIndex(where: { $0.id == lineID }), note.transcript[i].text == fix.original else { return }
            note.transcript[i].text = fix.revised
            for j in note.captionMarks.indices where note.captionMarks[j].lineID == lineID {
                guard let r = note.captionMarks[j].range else { continue }
                let start = fix.revisedOffset(r.location), end = fix.revisedOffset(r.location + r.length)
                note.captionMarks[j].range = CaptionMark.CharRange(location: start, length: max(0, end - start))
            }
        }
    }
}

/// Changing a mark's color swaps its color tag (peach = #exam), like PDF highlights.
extension CaptionMark {
    mutating func recolor(_ new: HighlightColor) {
        let old = color.defaultTag
        color = new
        if let i = tags.firstIndex(of: old) { tags[i] = new.defaultTag } else if !tags.contains(new.defaultTag) { tags.insert(new.defaultTag, at: 0) }
    }

    mutating func addTag(_ raw: String) {
        var tag = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: " ", with: "-")
        guard !tag.isEmpty, tag != "#" else { return }
        if !tag.hasPrefix("#") { tag = "#" + tag }
        if !tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) { tags.append(tag) }
    }
}

// MARK: - Shared state for one transcript (live or review)

@MainActor @Observable
final class CaptionAnnotator {
    let noteID: Note.ID
    weak var store: NoteStore?
    weak var router: Router?

    var selectedLineID: UUID?
    /// The mark the line editor works on (nil: a new highlight is made when a color is picked).
    var editingMarkID: UUID?
    /// Words chosen on the selected line by dragging across them (nil: the whole line).
    var wordRange: NSRange?
    /// The last quick mark made from the mark bar, shown inside the bar with Undo (live has no toast over the bar).
    var lastMark: CaptionMark?
    var filter = CaptionMarkFilter()
    /// Bumped to scroll the transcript to a line.
    var scrollTarget: (id: UUID, token: Int)?
    private var scrollToken = 0

    init(noteID: Note.ID) { self.noteID = noteID }

    var note: Note? { store?.note(noteID) }

    func select(_ lineID: UUID?) {
        if selectedLineID == lineID { lineID.map { _ in clearSelection() }; return }
        selectedLineID = lineID
        editingMarkID = lineID.flatMap { id in note?.sortedMarks.last { $0.lineID == id && $0.kind == .highlight }?.id }
        wordRange = nil
    }

    func clearSelection() {
        selectedLineID = nil
        editingMarkID = nil
        wordRange = nil
    }

    /// Live redesign: dragging across words on any finished line selects them (no tap first).
    func highlightWords(_ range: NSRange?, lineID: UUID, in text: String) {
        guard let range, range.length > 0 else { return }
        selectedLineID = lineID
        editingMarkID = nil
        chooseWords(range, in: text)
    }

    /// Live redesign: a click on a line selects the whole line; clicking it again clears it.
    func highlightLine(_ lineID: UUID) {
        if selectedLineID == lineID, wordRange == nil { clearSelection(); return }
        selectedLineID = lineID
        editingMarkID = nil
        wordRange = nil
    }

    /// Live redesign: what to do with a freshly coded highlight beyond marking it: the live screen puts its
    /// quote in the notes. Returns how to take that back (Undo), or nil if nothing was sent.
    var sendCoded: ((CaptionMark, Code) -> (() -> Void)?)?

    /// Live redesign: tag the highlighted words (or line) with a code. The highlight takes the code's color
    /// and #tag, the selection lets go, `sendCoded` sends it on, and a toast offers Undo (both at once).
    /// Returns the new mark (nil: nothing highlighted).
    @discardableResult
    func applyCode(_ code: Code) -> CaptionMark? {
        guard let store, let lineID = selectedLineID, let line = note?.captionLine(lineID) else { return nil }
        let range = wordRange.map { CaptionMark.CharRange(location: $0.location, length: $0.length) }
        let mark = CaptionMark(kind: .highlight, lineID: lineID, time: line.start, range: range,
                               color: code.color, tags: [code.tag])
        store.updateMarks(noteID) { $0.append(mark) }
        clearSelection()
        let unsend = sendCoded?(mark, code)
        let message = unsend == nil ? "Coded \(code.tag)" : "Added to notes as \(code.tag)"
        router?.showToast(Toast(.undo, message, actionTitle: "Undo")) { [weak self] in
            self?.remove(mark.id, undoable: false)
            unsend?()
        }
        return mark
    }

    /// Words dragged across on the selected line, widened to whole words.
    func chooseWords(_ range: NSRange?, in text: String) {
        guard let range, range.length > 0 else { wordRange = nil; return }
        let snapped = CaptionAnnotator.wholeWords(range, in: text)
        wordRange = snapped.length == (text as NSString).length ? nil : snapped
    }

    nonisolated static func wholeWords(_ range: NSRange, in text: String) -> NSRange {
        let ns = text as NSString
        var lower = range.location, upper = NSMaxRange(range)
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byWords) { _, w, _, _ in
            if NSIntersectionRange(w, range).length > 0 {
                lower = min(lower, w.location)
                upper = max(upper, NSMaxRange(w))
            }
        }
        // Trim spaces left at the edges.
        while lower < upper, ns.character(at: lower) == 32 { lower += 1 }
        while upper > lower, ns.character(at: upper - 1) == 32 { upper -= 1 }
        return NSRange(location: lower, length: upper - lower)
    }

    /// A mark-bar button: with a line (or some of its words) selected, marks that; otherwise what's being said now.
    /// Returns false when nothing was selected, so the caller marks "now".
    @discardableResult
    func markSelection(_ color: HighlightColor) -> Bool {
        guard let store, let lineID = selectedLineID, let line = note?.captionLine(lineID) else { return false }
        let mark: CaptionMark
        if let words = wordRange {
            mark = CaptionMark(kind: .highlight, lineID: lineID, time: line.start,
                               range: CaptionMark.CharRange(location: words.location, length: words.length), color: color)
        } else {
            mark = CaptionMark(kind: .moment, lineID: lineID, time: line.start, color: color)
        }
        store.updateMarks(noteID) { $0.append(mark) }
        lastMark = mark
        clearSelection()
        return true
    }

    func scroll(to lineID: UUID) {
        scrollToken += 1
        scrollTarget = (lineID, scrollToken)
    }

    /// Pick a color for the selected line (or its chosen words): recolors the highlight being edited, or makes one.
    func applyColor(_ color: HighlightColor) {
        guard let store, let lineID = selectedLineID, let line = note?.captionLine(lineID) else { return }
        let range = wordRange.map { CaptionMark.CharRange(location: $0.location, length: $0.length) }
        if let id = editingMarkID, let mark = note?.captionMarks.first(where: { $0.id == id }), mark.range == range || range == nil {
            store.updateMark(id, in: noteID) { $0.recolor(color) }
        } else {
            let mark = CaptionMark(kind: .highlight, lineID: lineID, time: line.start, range: range, color: color)
            store.updateMarks(noteID) { $0.append(mark) }
            editingMarkID = mark.id
        }
        wordRange = nil
    }

    /// A quick mark on a line (the one being heard while live). `inline`: confirmed in the mark bar, not a toast,
    /// so pressing again right away always lands on the button.
    func markMoment(_ color: HighlightColor, lineID: UUID, time: TimeInterval, inline: Bool = false) {
        guard let store else { return }
        let mark = CaptionMark(kind: .moment, lineID: lineID, time: time, color: color)
        store.updateMarks(noteID) { $0.append(mark) }
        if inline { lastMark = mark; return }
        router?.showToast(Toast(.undo, "Marked “\(QuickMark.title(color))” at \(CaptionLine.stamp(time))", actionTitle: "Undo")) { [weak self] in
            self?.remove(mark.id, undoable: false)
        }
    }

    func remove(_ id: UUID, undoable: Bool = true) {
        guard let store else { return }
        var removed: (CaptionMark, Int)?
        store.updateMarks(noteID) { marks in
            if let i = marks.firstIndex(where: { $0.id == id }) { removed = (marks.remove(at: i), i) }
        }
        if editingMarkID == id { editingMarkID = nil }
        if lastMark?.id == id { lastMark = nil }
        guard undoable, let (mark, index) = removed else { return }
        router?.showToast(Toast(.undo, mark.kind == .moment ? "Mark removed" : "Highlight removed", actionTitle: "Undo")) { [weak self] in
            guard let self else { return }
            self.store?.updateMarks(self.noteID) { $0.insert(mark, at: min(index, $0.count)) }
        }
    }

    func toNotes(_ mark: CaptionMark) {
        guard let store, let note else { return }
        store.appendToNote(note.quoteMarkdown(mark), noteID: noteID)
        router?.showToast(Toast(.success, "Added to notes"))
    }

    /// The selected line (or its chosen words) into the notes, without highlighting it.
    func lineToNotes(_ line: CaptionLine) {
        let words = wordRange.map { (line.text as NSString).substring(with: $0) } ?? line.text
        store?.appendToNote("> “\(words)”\n> — Live, \(line.stamp)", noteID: noteID)
        router?.showToast(Toast(.success, "Added to notes"))
    }

    func copy(_ mark: CaptionMark) {
        guard let note else { return }
        Pasteboard.copy(note.citation(mark))
        router?.showToast(Toast(.success, "Copied with citation"))
    }
}

// MARK: - Transcript

struct CaptionTranscriptView: View {
    let note: Note
    @Bindable var annotator: CaptionAnnotator
    var captionSize: CGFloat = 22
    /// false: no tap-to-select editor, double-tap or menu (the live redesign).
    var interactive = true
    /// The live redesign: drag across words on any finished line, or click a line for all of it.
    var highlights = false
    /// The codes offered over a highlight (highlights mode).
    var codebook: Codebook = .sixColors
    /// Opens the codebook editor from the code toolbar.
    var onEditCodebook: (() -> Void)? = nil
    /// PDF pages open while it was said ("p. 12" on each caption), and what tapping one does.
    var pageVisits: [PageVisit] = []
    var onOpenPage: ((PageVisit) -> Void)?
    /// Live: the line being heard.
    var partial: (id: UUID, start: TimeInterval, text: String)?
    /// Review: the line playing, find hits, and the current hit.
    var playingLineID: UUID?
    var hits: [TranscriptFind.Hit] = []
    var currentHit: TranscriptFind.Hit?
    var editable = false
    var onPlay: ((TimeInterval) -> Void)?
    var emptyText: String?

    var body: some View {
        let marksByLine = Dictionary(grouping: note.captionMarks, by: \.lineID)
        LazyVStack(alignment: .leading, spacing: CNSpace.s4) {
            if note.transcript.isEmpty, partial?.text.isEmpty ?? true, let emptyText {
                Text(emptyText).cnTextStyle(.callout).foregroundStyle(CNColor.textTertiary)
            }
            ForEach(note.transcript) { line in
                VStack(alignment: .leading, spacing: CNSpace.s2) {
                    if highlights {
                        row(line, marks: marksByLine[line.id] ?? [])
                        if annotator.selectedLineID == line.id {
                            // The code toolbar hangs just under the highlight: a zero-height slot it overflows,
                            // so it floats over the lines below instead of pushing them down.
                            CodeToolbar(codebook: codebook, words: selectedWords(line),
                                        onCode: { annotator.applyCode($0) },
                                        onClose: { annotator.clearSelection() },
                                        onEdit: onEditCodebook)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, maxHeight: 0, alignment: .topLeading)
                                .transition(.opacity)
                        }
                    } else if interactive {
                        row(line, marks: marksByLine[line.id] ?? [])
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) { annotator.lineToNotes(line) }
                            .onTapGesture { withAnimation(CNMotion.standard()) { annotator.select(line.id) } }
                            .contextMenu { menu(line) }
                    } else {
                        row(line, marks: marksByLine[line.id] ?? [])
                    }
                    if interactive, annotator.selectedLineID == line.id {
                        CaptionLineEditor(note: note, line: line, annotator: annotator, editable: editable)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .id(line.id)
                .zIndex(annotator.selectedLineID == line.id ? 1 : 0)
            }
            if let partial, !partial.text.isEmpty {
                CaptionLineRow(line: CaptionLine(id: partial.id, start: partial.start, text: partial.text),
                               marks: marksByLine[partial.id] ?? [], size: captionSize, done: false,
                               selected: false, playing: false, hits: [], currentHit: nil, wordRange: nil, onPlay: nil)
                    .id(partial.id)
            }
            // Live: room under the newest caption, so it reads above the bottom edge (and clear of "Jump to live").
            Color.clear.frame(height: highlights ? 160 : 1).id("end")
        }
    }

    private func selectedWords(_ line: CaptionLine) -> String {
        guard let r = annotator.wordRange, NSMaxRange(r) <= (line.text as NSString).length else { return line.text }
        return (line.text as NSString).substring(with: r)
    }

    private func row(_ line: CaptionLine, marks: [CaptionMark]) -> CaptionLineRow {
        let isSelected = annotator.selectedLineID == line.id
        let lineHits: [NSRange] = hits.filter { $0.lineID == line.id }.map(\.range)
        let current: NSRange? = currentHit?.lineID == line.id ? currentHit?.range : nil
        let play: (() -> Void)? = onPlay.map { play in { play(line.start) } }
        let choose: ((NSRange?) -> Void)?
        if highlights {
            choose = { [annotator] r in annotator.highlightWords(r, lineID: line.id, in: line.text) }
        } else {
            choose = isSelected ? { [annotator] r in annotator.chooseWords(r, in: line.text) } : nil
        }
        let tap: (() -> Void)? = highlights ? { [annotator] in annotator.highlightLine(line.id) } : nil
        return CaptionLineRow(line: line, marks: marks, size: captionSize, done: true,
                              selected: isSelected, playing: playingLineID == line.id,
                              hits: lineHits, currentHit: current,
                              wordRange: isSelected ? annotator.wordRange : nil,
                              onPlay: play, onChooseWords: choose, onTapLine: tap,
                              page: PageLinks.visit(at: line.start, in: pageVisits), onPage: onOpenPage)
    }

    @ViewBuilder private func menu(_ line: CaptionLine) -> some View {
        Button("Add to Notes", systemImage: "text.badge.plus") { annotator.lineToNotes(line) }
        Menu("Highlight", systemImage: "highlighter") {
            ForEach(HighlightColor.allCases) { c in
                Button(QuickMark.title(c)) { annotator.select(line.id); annotator.applyColor(c) }
            }
        }
        Menu("Mark", systemImage: "flag") {
            ForEach(QuickMark.all, id: \.self) { c in
                Button(QuickMark.title(c), systemImage: QuickMark.symbol(c)) { annotator.markMoment(c, lineID: line.id, time: line.start) }
            }
        }
        Button("Copy", systemImage: "doc.on.doc") { Pasteboard.copy("“\(line.text)” (\(note.displayTitle), \(line.stamp))") }
        if let onPlay { Button("Play from \(line.stamp)", systemImage: "play") { onPlay(line.start) } }
    }
}

/// One caption: its time, quick-mark chips, and the text with highlights drawn behind the marked words.
struct CaptionLineRow: View {
    let line: CaptionLine
    let marks: [CaptionMark]
    let size: CGFloat
    let done: Bool
    let selected: Bool
    let playing: Bool
    let hits: [NSRange]
    let currentHit: NSRange?
    let wordRange: NSRange?
    let onPlay: (() -> Void)?
    /// The selected line: drag across its words to choose some of them.
    var onChooseWords: ((NSRange?) -> Void)? = nil
    /// The live redesign: a click that chose no words takes the whole line.
    var onTapLine: (() -> Void)? = nil
    var page: PageVisit? = nil
    var onPage: ((PageVisit) -> Void)? = nil

    private var highlights: [CaptionMark] { marks.filter { $0.kind == .highlight } }
    private var moments: [CaptionMark] { marks.filter { $0.kind == .moment } }
    /// Quick marks on this line, one chip per kind with how many times it was pressed ("Question ×2").
    private var momentGroups: [(color: HighlightColor, first: CaptionMark, count: Int)] {
        var order: [HighlightColor] = []
        var groups: [HighlightColor: [CaptionMark]] = [:]
        for m in moments {
            if groups[m.color] == nil { order.append(m.color) }
            groups[m.color, default: []].append(m)
        }
        return order.map { ($0, groups[$0]![0], groups[$0]!.count) }
    }
    /// A whole-line highlight colors the whole card.
    private var lineColor: HighlightColor? { highlights.last { $0.range == nil }?.color }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if let bar = lineColor ?? moments.last?.color {
                RoundedRectangle(cornerRadius: 2).fill(bar.fill).frame(width: 4).padding(.trailing, CNSpace.s3)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: CNSpace.s2) {
                    if let onPlay {
                        Button(action: onPlay) {
                            HStack(spacing: 3) {
                                Image(systemName: "play.fill").font(.system(size: 8, weight: .bold))
                                Text(line.stamp).monospacedDigit()
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Play from \(line.stamp)")
                    } else {
                        Text(line.stamp).monospacedDigit()
                    }
                    ForEach(momentGroups, id: \.color) { group in
                        let m = group.first
                        Label(group.count > 1 ? "\(QuickMark.title(m.color)) ×\(group.count)" : QuickMark.title(m.color),
                              systemImage: QuickMark.symbol(m.color))
                            .contentTransition(.numericText())
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.black.opacity(0.8))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(m.color.fill))
                    }
                    if let page {
                        Button { onPage?(page) } label: {
                            Label(page.pageLabel, systemImage: "doc.richtext")
                                .font(.system(size: 11, weight: .semibold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill(CNColor.accentSubtle))
                        }
                        .buttonStyle(.plain)
                        .disabled(onPage == nil)
                        .help("Open the PDF at the page that was showing (\(page.pageLabel))")
                        .accessibilityLabel("Open PDF at page \(page.page + 1)")
                    }
                    if highlights.contains(where: { !$0.comment.isEmpty }) || moments.contains(where: { !$0.comment.isEmpty }) {
                        Image(systemName: "text.bubble").font(.system(size: 11)).foregroundStyle(CNColor.textSecondary)
                            .accessibilityLabel("Has a comment")
                    }
                }
                .cnTextStyle(.meta).foregroundStyle(CNColor.accentText)
                if let onChooseWords {
                    WordDragText(text: line.text, size: size, highlights: highlights.compactMap { m in m.range.map { ($0.ns, m.color) } },
                                 chosen: wordRange, onChoose: onChooseWords, onTap: onTapLine)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text(attributed)
                        .font(.system(size: size, weight: done ? .medium : .regular, design: .rounded))
                        .foregroundStyle(done ? CNColor.textPrimary : CNColor.textSecondary)
                        .lineSpacing(size * 0.25)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.vertical, lineColor != nil || selected || playing ? CNSpace.s2 : 0)
        .padding(.horizontal, lineColor != nil || selected || playing ? CNSpace.s3 : 0)
        .background(RoundedRectangle(cornerRadius: CNRadius.md).fill(background))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.md).strokeBorder(selected ? CNColor.borderFocus : .clear, lineWidth: 2))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint(!done ? "Still being heard" : onTapLine != nil ? "Drag across words to highlight them, or activate to highlight the whole line." : "Select to highlight, tag or comment. Double-tap twice quickly to add to notes.")
    }

    private var background: Color {
        if let lineColor { return lineColor.fill.opacity(0.45) }
        if playing { return CNColor.accentSubtle }
        if selected { return CNColor.bgSubtle }
        return .clear
    }

    private var attributed: AttributedString {
        var s = AttributedString(line.text)
        let ns = line.text as NSString
        func apply(_ r: NSRange, _ body: (inout AttributeContainer) -> Void) {
            guard r.location != NSNotFound, NSMaxRange(r) <= ns.length, let range = Range(r, in: line.text),
                  let lower = AttributedString.Index(range.lowerBound, within: s),
                  let upper = AttributedString.Index(range.upperBound, within: s) else { return }
            var c = AttributeContainer()
            body(&c)
            s[lower..<upper].mergeAttributes(c)
        }
        for m in highlights { if let r = m.range { apply(r.ns) { $0.backgroundColor = m.color.fill; $0.foregroundColor = .black.opacity(0.85) } } }
        if let wordRange { apply(wordRange) { $0.underlineStyle = .single; $0.backgroundColor = CNColor.accentSubtle } }
        for h in hits { apply(h) { $0.backgroundColor = HighlightColor.yellow.fill.opacity(0.6) } }
        if let currentHit { apply(currentHit) { $0.backgroundColor = HighlightColor.peach.fill; $0.foregroundColor = .black } }
        return s
    }

    private var accessibilityText: String {
        var parts = [line.stamp, line.text]
        for g in momentGroups { parts.append("Marked \(QuickMark.title(g.color))\(g.count > 1 ? " \(g.count) times" : "")") }
        for m in highlights { parts.append("\(m.color.name) highlight") }
        return parts.joined(separator: ", ")
    }
}

// MARK: - C3: the selected line's editor

struct CaptionLineEditor: View {
    let note: Note
    let line: CaptionLine
    @Bindable var annotator: CaptionAnnotator
    var editable: Bool
    @Environment(NoteStore.self) private var store
    @State private var tagDraft = ""
    @State private var fixing = false
    @State private var fixDraft = ""
    @FocusState private var commentFocused: Bool

    private var mark: CaptionMark? {
        annotator.editingMarkID.flatMap { id in note.captionMarks.first { $0.id == id } }
    }
    private var lineMarks: [CaptionMark] { note.sortedMarks.filter { $0.lineID == line.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: CNSpace.s3) {
            colors
            if fixing { fixer }
            if let mark { details(mark) }
            if lineMarks.count > 1 || lineMarks.contains(where: { $0.kind == .moment }) { otherMarks }
            actions
        }
        .padding(CNSpace.s3)
        .background(RoundedRectangle(cornerRadius: CNRadius.lg).fill(CNColor.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.lg).strokeBorder(CNColor.borderDefault))
        .onChange(of: annotator.editingMarkID) { tagDraft = "" }
    }

    private var colors: some View {
        HStack(spacing: CNSpace.s2) {
            Text(annotator.wordRange != nil ? "Highlight words" : (mark == nil ? "Highlight" : "Color"))
                .cnTextStyle(.labelSmall).foregroundStyle(CNColor.textSecondary)
            ForEach(HighlightColor.allCases) { c in
                let on = mark?.color == c && annotator.wordRange == nil
                Button { annotator.applyColor(c) } label: {
                    Circle().fill(c.fill).frame(width: 26, height: 26)
                        .overlay(Circle().strokeBorder(on ? CNColor.textPrimary : CNColor.borderDefault, lineWidth: on ? 2 : 1))
                        .frame(width: 36, height: 36).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("\(c.name)  \(c.defaultTag)")
                .accessibilityLabel("\(c.name), \(QuickMark.title(c))")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 0)
            Text(annotator.wordRange == nil ? "Drag across words to choose some" : "Pick a color or a mark")
                .cnTextStyle(.meta).foregroundStyle(CNColor.textTertiary)
        }
    }

    private var fixer: some View {
        HStack {
            TextField("Caption text", text: $fixDraft).textFieldStyle(.roundedBorder)
                .onSubmit(saveFix)
            Button("Save", action: saveFix).keyboardShortcut(.defaultAction)
            Button("Cancel") { fixing = false }
        }
    }

    private func saveFix() {
        store.correctCaption(line.id, to: fixDraft, in: note.id)
        fixing = false
    }

    private func details(_ mark: CaptionMark) -> some View {
        VStack(alignment: .leading, spacing: CNSpace.s2) {
            TextField("Add a note…", text: Binding(get: { mark.comment },
                                                    set: { v in store.updateMark(mark.id, in: note.id) { $0.comment = v } }),
                      axis: .vertical)
                .textFieldStyle(.plain).cnTextStyle(.callout)
                .focused($commentFocused)
                .padding(CNSpace.s2)
                .background(RoundedRectangle(cornerRadius: CNRadius.md).fill(CNColor.bgSubtle))
            FlowLayout(spacing: 6) {
                ForEach(mark.tags, id: \.self) { tag in
                    Button { store.updateMark(mark.id, in: note.id) { $0.tags.removeAll { $0 == tag } } } label: {
                        HStack(spacing: 3) { Text(tag); Image(systemName: "xmark").font(.system(size: 8, weight: .bold)) }
                            .cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Capsule().fill(CNColor.accentSubtle))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove tag \(tag)")
                }
                TextField("#tag", text: $tagDraft)
                    .textFieldStyle(.plain).cnTextStyle(.labelSmall).frame(width: 90)
                    .onSubmit {
                        store.updateMark(mark.id, in: note.id) { $0.addTag(tagDraft) }
                        tagDraft = ""
                    }
            }
        }
    }

    private var otherMarks: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("ON THIS LINE").cnTextStyle(.meta).foregroundStyle(CNColor.textTertiary)
            ForEach(lineMarks) { m in
                HStack(spacing: CNSpace.s2) {
                    Circle().fill(m.color.fill).frame(width: 10, height: 10)
                    Button {
                        annotator.editingMarkID = m.id
                    } label: {
                        Text(m.kind == .moment ? "Marked \(QuickMark.title(m.color))" : "“\(m.text(in: line))”")
                            .cnTextStyle(.footnote).lineLimit(1)
                            .foregroundStyle(m.id == annotator.editingMarkID ? CNColor.textPrimary : CNColor.textSecondary)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Button { annotator.remove(m.id) } label: { Image(systemName: "xmark.circle") }
                        .buttonStyle(.plain).foregroundStyle(CNColor.textTertiary)
                        .accessibilityLabel("Remove")
                }
            }
        }
    }

    private var actions: some View {
        HStack(spacing: CNSpace.s4) {
            Button("To notes", systemImage: "text.badge.plus") {
                if let mark, annotator.wordRange == nil { annotator.toNotes(mark) } else { annotator.lineToNotes(line) }
            }
            .keyboardShortcut(.return, modifiers: .command)
            Button("Copy", systemImage: "doc.on.doc") {
                if let mark { annotator.copy(mark) } else { Pasteboard.copy("“\(line.text)” (\(note.displayTitle), \(line.stamp))") }
            }
            if editable {
                Button("Fix text", systemImage: "pencil") { fixDraft = line.text; fixing = true }
            }
            if let mark {
                Button(mark.kind == .moment ? "Remove mark" : "Remove highlight", systemImage: "trash", role: .destructive) { annotator.remove(mark.id) }
            }
            Spacer()
            Button { withAnimation(CNMotion.standard()) { annotator.clearSelection() } } label: { Image(systemName: "xmark") }
                .accessibilityLabel("Close")
                .keyboardShortcut(.cancelAction)
        }
        .buttonStyle(.plain)
        .cnTextStyle(.labelSmall)
        .foregroundStyle(CNColor.accentText)
        .frame(minHeight: CNSpace.minTarget)
    }
}

// MARK: - Quick marks

/// Six one-tap marks under the live captions. They mark the line being heard (or the last one).
struct QuickMarkBar: View {
    @Bindable var annotator: CaptionAnnotator
    /// Nothing selected: mark what's being said now.
    let onMarkNow: (HighlightColor) -> Void

    private var target: String? {
        guard let id = annotator.selectedLineID, let line = annotator.note?.captionLine(id) else { return nil }
        return annotator.wordRange == nil ? "MARK \(line.stamp)" : "MARK WORDS"
    }

    var body: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: CNSpace.s2) {
                    Text(target ?? "MARK").cnTextStyle(.meta)
                        .foregroundStyle(target == nil ? CNColor.textTertiary : CNColor.accentText)
                        .monospacedDigit()
                    ForEach(Array(QuickMark.all.enumerated()), id: \.element) { i, c in
                        Button {
                            if !annotator.markSelection(c) { onMarkNow(c) }
                        } label: {
                            Label(QuickMark.title(c), systemImage: QuickMark.symbol(c))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color.black.opacity(0.82))
                                .padding(.horizontal, CNSpace.s3).frame(minHeight: 36)
                                .background(Capsule().fill(c.fill))
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: [.command, .control])
                        .help(target == nil ? "Mark what’s being said as \(QuickMark.title(c)) (⌃⌘\(i + 1))"
                                            : "Mark the selected caption as \(QuickMark.title(c)) (⌃⌘\(i + 1))")
                        .accessibilityLabel(target == nil ? "Mark as \(QuickMark.title(c))" : "Mark selection as \(QuickMark.title(c))")
                    }
                }
                .padding(.horizontal, CNSpace.s4)
                .padding(.vertical, CNSpace.s2)
            }
            if let mark = annotator.lastMark {
                // The confirmation stays in the bar, so it never covers the buttons.
                HStack(spacing: CNSpace.s2) {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(CNColor.successText)
                    Text("\(QuickMark.title(mark.color))  \(CaptionLine.stamp(mark.time))").cnTextStyle(.meta)
                        .foregroundStyle(CNColor.textSecondary).monospacedDigit().lineLimit(1)
                    Button("Undo") { annotator.remove(mark.id, undoable: false) }
                        .buttonStyle(.plain).cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText)
                        .frame(minHeight: 36)
                }
                .padding(.trailing, CNSpace.s4)
                .fixedSize()
                .transition(.opacity)
                .id(mark.id)
                .task(id: mark.id) {
                    try? await Task.sleep(for: .seconds(4))
                    if annotator.lastMark?.id == mark.id { withAnimation { annotator.lastMark = nil } }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Marked \(QuickMark.title(mark.color)) at \(CaptionLine.stamp(mark.time))")
            }
        }
        .background(CNColor.bgSurface)
        .animation(CNMotion.standard(), value: annotator.lastMark?.id)
    }
}

// MARK: - Sidebar

struct CaptionMarksSidebar: View {
    let note: Note
    @Bindable var annotator: CaptionAnnotator
    var onPlay: ((TimeInterval) -> Void)?
    /// Tapping a card also selects its line to edit the mark. Off in the live redesign, where a selected line
    /// opens the code toolbar: there a tap just scrolls to the caption.
    var selectsOnTap = true

    private var shown: [CaptionMark] {
        note.sortedMarks.filter { annotator.filter.includes($0, text: $0.text(in: note.captionLine($0.lineID))) }
    }
    private var allTags: [String] { Array(Set(note.captionMarks.flatMap(\.tags))).sorted() }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: CNSpace.s2) {
                Text("MARKS  \(note.captionMarks.count)").cnTextStyle(.meta).foregroundStyle(CNColor.textTertiary)
                TextField("Search marks", text: $annotator.filter.query).textFieldStyle(.roundedBorder)
                HStack(spacing: 6) {
                    ForEach(HighlightColor.allCases) { c in
                        let on = annotator.filter.colors.contains(c)
                        Button {
                            if on { annotator.filter.colors.remove(c) } else { annotator.filter.colors.insert(c) }
                        } label: {
                            Circle().fill(c.fill).frame(width: 20, height: 20)
                                .overlay(Circle().strokeBorder(on ? CNColor.textPrimary : CNColor.borderDefault, lineWidth: on ? 2 : 1))
                                .frame(width: 30, height: 30).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Show \(QuickMark.title(c))")
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                if !allTags.isEmpty {
                    FlowLayout(spacing: 4) {
                        ForEach(allTags, id: \.self) { tag in
                            let on = annotator.filter.tags.contains(tag)
                            Button(tag) {
                                if on { annotator.filter.tags.remove(tag) } else { annotator.filter.tags.insert(tag) }
                            }
                            .buttonStyle(.plain).cnTextStyle(.labelSmall)
                            .foregroundStyle(on ? CNColor.textOnAccent : CNColor.accentText)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(on ? CNColor.accentDefault : CNColor.accentSubtle))
                        }
                    }
                }
                if annotator.filter.isActive {
                    Button("Clear filters") { annotator.filter = CaptionMarkFilter() }
                        .buttonStyle(.plain).cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText)
                }
            }
            .padding(CNSpace.s4)
            Rectangle().fill(CNColor.borderDefault).frame(height: 1)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: CNSpace.s2) {
                    if note.captionMarks.isEmpty {
                        Text(selectsOnTap ? "Nothing marked yet. Tap a caption to highlight it, or use the Mark buttons while listening."
                                          : "Nothing coded yet. Highlight words in the captions and pick a code.")
                            .cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
                    } else if shown.isEmpty {
                        Text("No marks match these filters.").cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
                    }
                    ForEach(shown) { mark in card(mark) }
                }
                .padding(CNSpace.s3)
            }
        }
        .background(CNColor.bgCanvas)
    }

    private func card(_ mark: CaptionMark) -> some View {
        let line = note.captionLine(mark.lineID)
        let selected = annotator.editingMarkID == mark.id
        // A coded highlight shows its code ("Idea", with its symbol) rather than its color.
        let code = mark.tags.lazy.compactMap { Codebook.code(forTag: $0) }.first
        func choose() {
            if selectsOnTap {
                annotator.select(mark.lineID)
                annotator.editingMarkID = mark.id
            }
            annotator.scroll(to: mark.lineID)
            onPlay?(line?.start ?? mark.time)
        }
        // Not a Button: links inside a button's text can't be clicked.
        return Group {
            HStack(alignment: .top, spacing: CNSpace.s2) {
                RoundedRectangle(cornerRadius: 2).fill(mark.color.fill).frame(width: 4)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        if let code {
                            Image(systemName: code.symbol)
                            Text(code.name)
                        } else {
                            Image(systemName: mark.kind == .moment ? QuickMark.symbol(mark.color) : "highlighter")
                            Text(mark.kind == .moment ? QuickMark.title(mark.color) : "\(mark.color.name) highlight")
                        }
                        Spacer()
                        Text(CaptionLine.stamp(line?.start ?? mark.time)).monospacedDigit()
                    }
                    .cnTextStyle(.meta).foregroundStyle(CNColor.textSecondary)
                    Text(line == nil ? "(still being heard)" : mark.text(in: line))
                        .cnTextStyle(.footnote).foregroundStyle(CNColor.textPrimary).lineLimit(3)
                        .multilineTextAlignment(.leading)
                    if !mark.comment.isEmpty {
                        Text(LinkedText.attributed(mark.comment)).cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary).lineLimit(2)
                    }
                    if !mark.tags.isEmpty {
                        Text(mark.tags.joined(separator: " ")).cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText).lineLimit(1)
                    }
                }
            }
            .padding(CNSpace.s2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: CNRadius.md).fill(selected ? CNColor.accentSubtle : CNColor.bgSurface))
            .overlay(RoundedRectangle(cornerRadius: CNRadius.md).strokeBorder(selected ? CNColor.borderFocus : CNColor.borderDefault))
            .contentShape(Rectangle())
        }
        .onTapGesture { choose() }
        .opensNoteLinks(from: note.id)
        .pointingHand()
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { choose() }
        .contextMenu {
            Button("Add to Notes", systemImage: "text.badge.plus") { annotator.toNotes(mark) }
            Button("Copy with Citation", systemImage: "doc.on.doc") { annotator.copy(mark) }
            Button("Remove", systemImage: "trash", role: .destructive) { annotator.remove(mark.id) }
        }
    }
}

// MARK: - Flow layout (word chooser, tags)

struct FlowLayout: SwiftUI.Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: LayoutSubviews, cache: inout ()) -> CGSize {
        let rows = arrange(proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: rows.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: LayoutSubviews, cache: inout ()) {
        for row in arrange(bounds.width, subviews) {
            var x = bounds.minX
            for i in row.items {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row { var items: [Int] = []; var y: CGFloat = 0; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ width: CGFloat, _ subviews: LayoutSubviews) -> [Row] {
        var rows: [Row] = [Row()]
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(.unspecified)
            if rows[rows.count - 1].width + size.width > width, !rows[rows.count - 1].items.isEmpty {
                let last = rows[rows.count - 1]
                rows.append(Row(y: last.y + last.height + spacing))
            }
            rows[rows.count - 1].items.append(i)
            rows[rows.count - 1].width += size.width + (rows[rows.count - 1].items.count > 1 ? spacing : 0)
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
        }
        return rows
    }
}
