//  ReaderAnnotation.swift
//  Annotations made in the PDF Reader (Figma page 17): highlight, underline, sticky note, text, area (image) and ink.
//  They're saved with the attachment in the library file, not written into the PDF, so the original stays untouched.

import Foundation
import CoreGraphics
import CaptionNotesUI

/// A rectangle in PDF page space (points, origin bottom-left). Stored as plain numbers so it's Codable and Hashable.
struct PageRect: Codable, Hashable, Sendable {
    var x: Double, y: Double, width: Double, height: Double
    init(_ r: CGRect) { x = r.origin.x; y = r.origin.y; width = r.width; height = r.height }
    var cg: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}

struct PagePoint: Codable, Hashable, Sendable {
    var x: Double, y: Double
    init(_ p: CGPoint) { x = p.x; y = p.y }
    var cg: CGPoint { CGPoint(x: x, y: y) }
}

/// Ink has its own pen colors (Figma RD5 ink bar), separate from the six highlight colors.
enum InkColor: String, Codable, CaseIterable, Identifiable, Sendable {
    case red, blue, black
    var id: String { rawValue }
    var name: String { rawValue.capitalized }
    var rgb: (Double, Double, Double) {
        switch self {
        case .red: (0.80, 0.24, 0.20)
        case .blue: (0.22, 0.40, 0.76)
        case .black: (0x3F / 255.0, 0x3F / 255.0, 0x3F / 255.0) // #3F3F3F
        }
    }
}

/// The reader's tools, with their single-key shortcuts (V H U N T A I E).
enum ReaderTool: String, CaseIterable, Identifiable, Sendable {
    case select, highlight, underline, note, text, area, ink, eraser
    var id: String { rawValue }

    var key: Character {
        switch self {
        case .select: "v"; case .highlight: "h"; case .underline: "u"; case .note: "n"
        case .text: "t"; case .area: "a"; case .ink: "i"; case .eraser: "e"
        }
    }
    var title: String {
        switch self {
        case .select: "Select"; case .highlight: "Highlight"; case .underline: "Underline"; case .note: "Note"
        case .text: "Text"; case .area: "Area"; case .ink: "Ink"; case .eraser: "Eraser"
        }
    }
    var symbol: String {
        switch self {
        case .select: "cursorarrow"; case .highlight: "highlighter"; case .underline: "underline"
        case .note: "note.text"; case .text: "textformat"; case .area: "viewfinder"
        case .ink: "scribble.variable"; case .eraser: "eraser"
        }
    }
    static func forKey(_ c: Character) -> ReaderTool? { allCases.first { $0.key == Character(c.lowercased()) } }
}

struct ReaderAnnotation: Identifiable, Codable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case highlight, underline, note, text, area, ink
        var title: String {
            switch self {
            case .highlight: "Highlight"; case .underline: "Underline"; case .note: "Note"
            case .text: "Text"; case .area: "Image"; case .ink: "Ink"
            }
        }
    }

    var id = UUID()
    var kind: Kind
    /// HighlightColor raw value.
    var colorName: String = HighlightColor.yellow.rawValue
    /// 0-based page index.
    var page: Int
    /// Line rects for text marks; one rect for notes, text boxes, areas and ink bounds. Empty until resolved from `quote`.
    var rects: [PageRect] = []
    var strokes: [[PagePoint]] = []
    var inkColor: InkColor = .red
    var inkWidth: Double = 2
    /// The marked text (highlight, underline, area), or the text of a Text box.
    var quote: String = ""
    var comment: String = ""
    var tags: [String] = []
    var created = Date.now
    /// The Zotero annotation this came from; sync keeps it up to date. nil for annotations made here.
    var zoteroKey: String?

    var color: HighlightColor {
        get { HighlightColor(rawValue: colorName) ?? .yellow }
        set { colorName = newValue.rawValue }
    }

    var bounds: CGRect { rects.map(\.cg).reduce(CGRect.null) { $0.union($1) } }

    /// The text shown in the sidebar under the color bar.
    var displayText: String {
        switch kind {
        case .note: comment.isEmpty ? "Empty note" : comment
        case .ink: "Drawing"
        case .area: quote.isEmpty ? "Area" : quote
        default: quote
        }
    }

    /// Notes keep their words in `comment`; everything else shows the comment under the quote.
    var showsSeparateComment: Bool { kind != .note && !comment.isEmpty }

    init(kind: Kind, color: HighlightColor = .yellow, page: Int, rects: [CGRect] = [], quote: String = "",
         comment: String = "", tags: [String] = []) {
        self.kind = kind
        self.colorName = color.rawValue
        self.page = page
        self.rects = rects.map(PageRect.init)
        self.quote = quote
        self.comment = comment
        self.tags = tags
    }

    // Tolerant decoding so annotations saved by older builds keep loading after fields are added.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        kind = try c.decode(Kind.self, forKey: .kind)
        colorName = try c.decodeIfPresent(String.self, forKey: .colorName) ?? HighlightColor.yellow.rawValue
        page = try c.decodeIfPresent(Int.self, forKey: .page) ?? 0
        rects = try c.decodeIfPresent([PageRect].self, forKey: .rects) ?? []
        strokes = try c.decodeIfPresent([[PagePoint]].self, forKey: .strokes) ?? []
        inkColor = try c.decodeIfPresent(InkColor.self, forKey: .inkColor) ?? .red
        inkWidth = try c.decodeIfPresent(Double.self, forKey: .inkWidth) ?? 2
        quote = try c.decodeIfPresent(String.self, forKey: .quote) ?? ""
        comment = try c.decodeIfPresent(String.self, forKey: .comment) ?? ""
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? .now
        zoteroKey = try c.decodeIfPresent(String.self, forKey: .zoteroKey)
    }

    /// "Ch. 7 Cellular respiration, p. 3", or for a Zotero paper "Hall, 2019, p. 3".
    func citation(in attachment: Attachment) -> String {
        "\(attachment.zotero?.citation ?? attachment.title), p. \(page + 1)"
    }

    /// What "Add to notes" (and dragging onto the note) puts in the reading note.
    func quoteMarkdown(in attachment: Attachment) -> String {
        var lines: [String] = []
        let text = kind == .note ? comment : quote
        if !text.isEmpty { lines.append("> “\(text.replacingOccurrences(of: "\n", with: " "))”") }
        lines.append("> — \(citation(in: attachment))")
        if kind != .note, !comment.isEmpty { lines.append(comment) }
        return lines.joined(separator: "\n")
    }

    /// Reading order: by page, then top to bottom (PDF y grows upward).
    static func readingOrder(_ a: ReaderAnnotation, _ b: ReaderAnnotation) -> Bool {
        if a.page != b.page { return a.page < b.page }
        let ay = a.rects.isEmpty ? 0 : a.bounds.maxY, by = b.rects.isEmpty ? 0 : b.bounds.maxY
        if ay != by { return ay > by }
        return a.created < b.created
    }
}

/// Figma RD6: filter by text, color and tag at the same time.
struct AnnotationFilter: Equatable {
    var query = ""
    var colors: Set<HighlightColor> = []
    var tags: Set<String> = []

    var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    var isActive: Bool { !trimmedQuery.isEmpty || !colors.isEmpty || !tags.isEmpty }

    func matches(_ a: ReaderAnnotation) -> Bool {
        if !colors.isEmpty, !colors.contains(a.color) { return false }
        let lowered = Set(a.tags.map { $0.lowercased() })
        if !tags.allSatisfy({ lowered.contains($0.lowercased()) }) { return false }
        let q = trimmedQuery
        guard !q.isEmpty else { return true }
        return a.quote.localizedCaseInsensitiveContains(q) || a.comment.localizedCaseInsensitiveContains(q)
            || a.tags.contains { $0.localizedCaseInsensitiveContains(q) }
    }

    /// "Peach · #exam · “proton”" under the navigator count.
    var summary: String {
        var parts = HighlightColor.allCases.filter(colors.contains).map(\.name)
        parts += tags.sorted()
        if !trimmedQuery.isEmpty { parts.append("“\(trimmedQuery)”") }
        return parts.joined(separator: "  ")
    }
}

extension Note {
    /// The color of the annotation a quote in this note came from (matched by its text).
    func highlightColor(forQuote quote: String) -> HighlightColor? {
        let q = quote.lowercased()
        guard !q.isEmpty else { return nil }
        let all = attachments.flatMap(\.annotations)
        return (all.first { ($0.kind == .note ? $0.comment : $0.quote).replacingOccurrences(of: "\n", with: " ").lowercased() == q }
            ?? all.first { !$0.quote.isEmpty && q.contains($0.quote.lowercased().prefix(40)) })?.color
    }
}

extension Attachment {
    var highlightCount: Int { annotations.count }
}

extension NoteStore {
    func annotations(_ attachmentID: Attachment.ID, in noteID: Note.ID) -> [ReaderAnnotation] {
        note(noteID)?.attachments.first { $0.id == attachmentID }?.annotations ?? []
    }

    /// Change a PDF's annotations. Keeps the note's highlight count (shown in the library) in step.
    func updateAnnotations(_ attachmentID: Attachment.ID, in noteID: Note.ID, _ change: (inout [ReaderAnnotation]) -> Void) {
        update(noteID) { note in
            guard let i = note.attachments.firstIndex(where: { $0.id == attachmentID }) else { return }
            change(&note.attachments[i].annotations)
            if case .pdf = note.kind { note.kind = .pdf(highlights: note.attachments.reduce(0) { $0 + $1.annotations.count }) }
        }
    }

    /// Quote an annotation at the end of the reading note, with its citation.
    func appendToNote(_ text: String, noteID: Note.ID) {
        update(noteID) { note in
            let trimmed = note.body.trimmingCharacters(in: .whitespacesAndNewlines)
            note.body = trimmed.isEmpty ? text + "\n" : note.body.replacingOccurrences(
                of: #"\s+$"#, with: "", options: .regularExpression) + "\n\n" + text + "\n"
        }
    }
}
