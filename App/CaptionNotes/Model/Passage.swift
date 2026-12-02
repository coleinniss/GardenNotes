//  Passage.swift
//  A tag files the part of the note it's written in, not the whole note:
//
//  • In a paragraph → that paragraph (consecutive non-blank lines that aren't headings or list items).
//  • On a heading → the heading and everything under it, up to the next heading of the same or higher level.
//  • On a list or checklist item → that item and the items indented under it.
//  • On a line of its own, right above a heading or list item → that heading's section or that item.
//  • In a table row → that row (shown with the table's column names). In the header row → the whole table.
//  • In the title, or on a line of its own with blank lines around it → the whole note (the old behaviour).
//
//  Nested tags roll up: a passage tagged #class/bio/cells shows under #class/bio and #class too.
//  Ranges are UTF-16 offsets into the note body (what the text view uses). Pure, so it's easy to test.

import Foundation

struct Passage: Hashable, Identifiable, Sendable {
    enum Scope: Hashable, Sendable {
        /// The whole note: tagged in the title or on a line of its own.
        case note
        /// A heading and everything under it.
        case section
        case paragraph
        /// A list item and its indented sub-items.
        case listItem
        /// One row of a "| a | b |" table.
        case tableRow
    }

    var noteID: UUID
    var scope: Scope
    /// Where the passage sits in the note body. The whole body for `.note`.
    var range: NSRange
    /// The passage's text, as written (tags and Markdown included).
    var text: String
    /// Every tag that files this passage here, in order of first appearance.
    var tags: [String]
    /// For a table row: the table's column names, if it has a header row.
    var tableHeader: [String]? = nil

    var id: String { "\(noteID)-\(range.location)-\(range.length)" }

    /// The passage for a card, as inline Markdown: headings bold without their "#"s, list markers as "•",
    /// lines that are only tags left out (they show as chips), blank lines dropped. Table rows as `readableText`.
    var cardMarkdown: String {
        guard scope != .tableRow, scope != .note else { return readableText }
        let out = text.split(separator: "\n", omittingEmptySubsequences: false).compactMap { raw -> String? in
            let line = String(raw)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { return nil }
            if !TagParser.tags(in: trimmed).isEmpty,
               TagParser.strip(trimmed).trimmingCharacters(in: .whitespaces).isEmpty { return nil }
            if let m = trimmed.firstMatch(of: /^#{1,6}[ \t]+(.+)$/) { return "**\(m.output.1)**" }
            if let m = line.firstMatch(of: /^([ \t]*)(?:[-*+]|\d+[.)])[ \t]+(?:\[[ xX]\][ \t]+)?(.*)$/) {
                return String(repeating: "   ", count: min(m.output.1.count / 2, 3)) + "•  " + m.output.2
            }
            return trimmed
        }
        return out.isEmpty ? readableText : out.joined(separator: "\n")
    }

    /// The passage as it reads: a table row becomes "Column: value" lines (cells that are only tags are left out,
    /// since the tags show on their own); anything else is the text as written.
    var readableText: String {
        guard scope == .tableRow else { return text.trimmingCharacters(in: .whitespacesAndNewlines) }
        let cells = NoteTable.cells(in: text)
        let lines = cells.enumerated().compactMap { i, cell -> String? in
            let plain = TagParser.strip(cell).trimmingCharacters(in: .whitespaces)
            guard !plain.isEmpty, plain != "·" else { return nil }
            let name = tableHeader.flatMap { i < $0.count ? $0[i] : nil }?.trimmingCharacters(in: .whitespaces) ?? ""
            return name.isEmpty ? plain : "\(name): \(plain)"
        }
        return lines.isEmpty ? cells.joined(separator: "  ") : lines.joined(separator: "\n")
    }
}

enum PassageParser {
    private enum Kind: Equatable {
        case blank
        case heading(level: Int)
        case listItem(indent: Int)
        case tableRow
        case text
    }

    private struct Line {
        /// Without the newline.
        var range: NSRange
        var text: String
        var kind: Kind
        var tags: [String]

        /// Only tags on this line, nothing else ("#bio #exam").
        var isTagsOnly: Bool {
            kind == .text && !tags.isEmpty && TagParser.strip(text).trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    private static let headingPattern = /^(#{1,6})[ \t]/
    private static let listPattern = /^([ \t]*)([-*+]|\d+[.)])[ \t]/

    private static func lines(of body: String) -> [Line] {
        let ns = body as NSString
        var result: [Line] = []
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byLines) { text, range, _, _ in
            let text = text ?? ""
            let kind: Kind
            if text.trimmingCharacters(in: .whitespaces).isEmpty {
                kind = .blank
            } else if NoteTable.isRow(text) {
                kind = .tableRow
            } else if let m = text.prefixMatch(of: headingPattern) {
                kind = .heading(level: m.output.1.count)
            } else if let m = text.prefixMatch(of: listPattern) {
                kind = .listItem(indent: m.output.1.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) })
            } else {
                kind = .text
            }
            result.append(Line(range: range, text: text, kind: kind, tags: TagParser.tags(in: text)))
        }
        return result
    }

    /// Every tagged passage in the note, in order. A passage tagged more than once appears once, with all its tags.
    static func passages(in note: Note) -> [Passage] {
        let ns = note.body as NSString
        let lines = lines(of: note.body)
        var order: [NSRange] = []
        var found: [NSRange: (scope: Passage.Scope, tags: [String])] = [:]
        var headers: [NSRange: [String]] = [:]

        func add(_ scope: Passage.Scope, _ range: NSRange, _ tags: [String]) {
            if var existing = found[range] {
                for tag in tags where !existing.tags.contains(where: { $0.lowercased() == tag.lowercased() }) {
                    existing.tags.append(tag)
                }
                found[range] = existing
            } else {
                order.append(range)
                found[range] = (scope, tags)
            }
        }

        let whole = NSRange(location: 0, length: ns.length)
        let titleTags = TagParser.tags(in: note.title)
        if !titleTags.isEmpty { add(.note, whole, titleTags) }

        for (i, line) in lines.enumerated() where !line.tags.isEmpty {
            switch line.kind {
            case .heading:
                add(.section, section(from: i, in: lines), line.tags)
            case .listItem:
                add(.listItem, listItem(from: i, in: lines), line.tags)
            case .tableRow:
                var first = i
                while first > 0, lines[first - 1].kind == .tableRow { first -= 1 }
                var last = i
                while last + 1 < lines.count, lines[last + 1].kind == .tableRow { last += 1 }
                let hasHeader = first + 1 <= last && NoteTable.isSeparator(lines[first + 1].text)
                if hasHeader && i == first {
                    add(.paragraph, span(lines, first, last), line.tags)
                } else {
                    add(.tableRow, line.range, line.tags)
                    if hasHeader { headers[line.range] = NoteTable.cells(in: lines[first].text) }
                }
            case .text where line.isTagsOnly:
                let prevBlank = i == 0 || lines[i - 1].kind == .blank
                let next = i + 1 < lines.count ? lines[i + 1].kind : .blank
                // Right under a list or table (or a heading): it files that block, with its heading when
                // the block is all there is under it.
                if i > 0, lines[i - 1].kind != .text, lines[i - 1].kind != .blank {
                    let above = block(endingAt: i, in: lines)
                    add(above.scope, above.range, line.tags)
                    continue
                }
                switch next {
                case .heading: add(.section, section(from: i + 1, in: lines), line.tags)
                case .listItem: add(.listItem, listItem(from: i + 1, in: lines), line.tags)
                case .blank where prevBlank: add(.note, whole, line.tags)
                default: add(.paragraph, paragraph(around: i, in: lines), line.tags)
                }
            case .text:
                add(.paragraph, paragraph(around: i, in: lines), line.tags)
            case .blank:
                break
            }
        }

        return order.map { range in
            let f = found[range]!
            return Passage(noteID: note.id, scope: f.scope, range: range, text: ns.substring(with: range), tags: f.tags,
                           tableHeader: headers[range])
        }
    }

    /// The passages filed under `tag` (or a tag nested inside it). A passage that sits inside another
    /// matching passage is left out, so the same words never show twice.
    static func passages(in note: Note, taggedWithin tag: String) -> [Passage] {
        let matching = passages(in: note).filter { $0.tags.contains { TagParser.tag($0, isWithin: tag) } }
        return matching.filter { p in
            !matching.contains { other in
                other.range != p.range && NSIntersectionRange(other.range, p.range) == p.range
            }
        }
    }

    // MARK: Block extents

    private static func span(_ lines: [Line], _ first: Int, _ last: Int) -> NSRange {
        NSRange(location: lines[first].range.location, length: NSMaxRange(lines[last].range) - lines[first].range.location)
    }

    /// The heading at `i` through the line before the next heading of the same or higher level, minus trailing blank lines.
    private static func section(from i: Int, in lines: [Line]) -> NSRange {
        guard case .heading(let level) = lines[i].kind else { return lines[i].range }
        var last = i
        var j = i + 1
        while j < lines.count {
            if case .heading(let l) = lines[j].kind, l <= level { break }
            if lines[j].kind != .blank { last = j }
            j += 1
        }
        return span(lines, i, last)
    }

    /// The list item at `i` and the lines indented more deeply under it, up to a blank line.
    private static func listItem(from i: Int, in lines: [Line]) -> NSRange {
        guard case .listItem(let indent) = lines[i].kind else { return lines[i].range }
        var last = i
        var j = i + 1
        while j < lines.count {
            switch lines[j].kind {
            case .listItem(let d) where d > indent: last = j
            case .text where lines[j].text.prefix(while: { $0 == " " || $0 == "\t" }).count > indent: last = j
            default: return span(lines, i, last)
            }
            j += 1
        }
        return span(lines, i, last)
    }

    /// The lines from the last blank line or heading above `i` through `i` (a tag line under a list or table).
    /// When that is all there is under a heading, the heading's section instead.
    private static func block(endingAt i: Int, in lines: [Line]) -> (scope: Passage.Scope, range: NSRange) {
        var first = i
        while first > 0, lines[first - 1].kind != .blank {
            if case .heading = lines[first - 1].kind { break }
            first -= 1
        }
        var h = first - 1
        while h >= 0, lines[h].kind == .blank { h -= 1 }
        if h >= 0, case .heading = lines[h].kind {
            let sec = section(from: h, in: lines)
            if NSMaxRange(sec) == NSMaxRange(lines[i].range) { return (.section, sec) }
        }
        if case .heading = lines[first].kind, first == i { return (.paragraph, lines[i].range) }
        return (.paragraph, span(lines, first, i))
    }

    /// The consecutive plain-text lines around `i`.
    private static func paragraph(around i: Int, in lines: [Line]) -> NSRange {
        var first = i, last = i
        while first > 0, lines[first - 1].kind == .text { first -= 1 }
        while last + 1 < lines.count, lines[last + 1].kind == .text { last += 1 }
        return span(lines, first, last)
    }
}

extension Note {
    /// The parts of this note filed under `tag` or a tag nested inside it.
    func passages(taggedWithin tag: String) -> [Passage] { PassageParser.passages(in: self, taggedWithin: tag) }
}

extension NoteStore {
    /// Every passage filed under `tag`, grouped by note, in the same order the tag's note list uses.
    func passages(taggedWithin tag: String) -> [(note: Note, passages: [Passage])] {
        notes(in: .tag(tag)).compactMap { note in
            let p = note.passages(taggedWithin: tag)
            return p.isEmpty ? nil : (note, p)
        }
    }
}
