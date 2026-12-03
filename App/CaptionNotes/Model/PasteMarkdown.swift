//  PasteMarkdown.swift
//  Pasting text keeps its shape. Copied rich text (a web page, Notes, Pages, Word) becomes the note's
//  Markdown: big lines become headings, the rest stays body text, bold/italic and lists carry over, and
//  tables (rich-text tables or tab-separated rows from a spreadsheet) become "| a | b |" tables.
//  Pasting several lines into the title keeps only the first as the title; the rest goes into the note.

import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum PasteMarkdown {
    // MARK: Plain text

    /// One kind of line break.
    static func normalizeNewlines(_ s: String) -> String {
        s.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{2028}", with: "\n")
            .replacingOccurrences(of: "\u{2029}", with: "\n")
    }

    static func hasLineBreak(_ s: String) -> Bool {
        s.contains { $0 == "\n" || $0 == "\r" || $0 == "\u{2028}" || $0 == "\u{2029}" }
    }

    /// A table cell's text: one line, no "|" (it would start a new cell).
    static func cell(_ s: String) -> String {
        normalizeNewlines(s).replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "|", with: "∣")
            .trimmingCharacters(in: .whitespaces)
    }

    /// Rows of cells → a Markdown table; the first row is the header.
    static func table(_ rows: [[String]]) -> [String] {
        let width = rows.map(\.count).max() ?? 0
        guard width > 0, !rows.isEmpty else { return [] }
        func line(_ cells: [String]) -> String {
            let padded = cells + Array(repeating: "", count: width - cells.count)
            return "| " + padded.map(cell).joined(separator: " | ") + " |"
        }
        return [line(rows[0]), "| " + Array(repeating: "---", count: width).joined(separator: " | ") + " |"]
            + rows.dropFirst().map(line)
    }

    /// Runs of two or more tab-separated lines with the same number of columns become tables
    /// (what Numbers, Excel, Google Sheets and web pages put on the clipboard as plain text).
    static func tableize(_ text: String) -> String {
        let lines = normalizeNewlines(text).components(separatedBy: "\n")
        var out: [String] = []
        var i = 0
        func columns(_ line: String) -> Int {
            guard line.contains("\t"), !line.hasPrefix("|") else { return 0 }
            return trimmedCells(line).count
        }
        while i < lines.count {
            let n = columns(lines[i])
            var j = i
            if n >= 2 { while j < lines.count, columns(lines[j]) == n { j += 1 } }
            if n >= 2, j - i >= 2 {
                out += table(lines[i..<j].map(trimmedCells))
                i = j
            } else {
                out.append(lines[i])
                i += 1
            }
        }
        return out.joined(separator: "\n")
    }

    /// Tab-separated cells, without the empty ones spreadsheets leave at the end of a row.
    private static func trimmedCells(_ line: String) -> [String] {
        var cells = line.components(separatedBy: "\t")
        while cells.count > 1, cells.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { cells.removeLast() }
        return cells
    }

    // MARK: Markdown tables from other apps

    private static let anySeparator = try! NSRegularExpression(pattern: #"^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*$"#)

    /// Cells of a Markdown row from any app: outer bars are optional, "\\|" is a bar inside a cell.
    private static func markdownCells(_ line: String) -> [String] {
        var t = line.replacingOccurrences(of: "\\|", with: "∣").trimmingCharacters(in: .whitespaces)
        // A link's "|nickname" isn't a new cell.
        t = t.replacing(/\[\[[^\[\]]*\]\]/) { $0.output.replacingOccurrences(of: "|", with: "∣") }
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") { t.removeLast() }
        return t.components(separatedBy: "|").map {
            $0.replacingOccurrences(of: #"\s*<br\s*/?>\s*"#, with: " ", options: [.regularExpression, .caseInsensitive])
                .trimmingCharacters(in: .whitespaces)
        }
    }

    /// Markdown tables as other apps (Bear…) write them → the note's own form. Code blocks are left alone.
    static func normalizeTables(_ text: String) -> String {
        let lines = normalizeNewlines(text).components(separatedBy: "\n")
        var out: [String] = []
        var i = 0
        var fenced = false
        while i < lines.count {
            let line = lines[i]
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") { fenced.toggle() }
            if !fenced, line.contains("|"), i + 1 < lines.count, isTableDivider(lines[i + 1]),
               markdownCells(line).count == markdownCells(lines[i + 1]).count {
                var rows = [markdownCells(line)]
                i += 2
                while i < lines.count, lines[i].contains("|") {
                    rows.append(markdownCells(lines[i]))
                    i += 1
                }
                out += table(rows)
            } else {
                out.append(line)
                i += 1
            }
        }
        return out.joined(separator: "\n")
    }

    private static func isTableDivider(_ line: String) -> Bool {
        line.contains("|") && anySeparator.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) != nil
    }

    /// The clipboard's plain text already has a Markdown table.
    static func hasMarkdownTable(_ text: String) -> Bool {
        let lines = normalizeNewlines(text).components(separatedBy: "\n")
        return lines.indices.dropFirst().contains { i in
            isTableDivider(lines[i]) && lines[i - 1].contains("|")
                && markdownCells(lines[i - 1]).count == markdownCells(lines[i]).count
        }
    }

    static func containsTable(_ text: String) -> Bool {
        text.components(separatedBy: "\n").contains { NoteTable.isSeparator($0) }
    }

    // MARK: Title

    /// Several pasted lines in the title: the first line (without heading or bold marks) is the title,
    /// the rest is note text. A paste that starts with a table leaves the title empty.
    static func splitTitle(_ text: String) -> (title: String, rest: String) {
        var lines = normalizeNewlines(text).components(separatedBy: "\n")
        while let first = lines.first, first.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeFirst() }
        guard let first = lines.first else { return ("", "") }
        if first.trimmingCharacters(in: .whitespaces).hasPrefix("|") { return ("", lines.joined(separator: "\n")) }
        lines.removeFirst()
        while let next = lines.first, next.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeFirst() }
        // "# # Title" (some apps copy their own heading marks) → "Title".
        let title = first.drop { $0 == "#" || $0.isWhitespace }
        let clean = String(title).replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces)
        return (clean, lines.joined(separator: "\n"))
    }

    // MARK: HTML

    /// HTML → rich text. iPad's HTML reader drops tables, so there they become "| a | b |" lines first.
    static func attributed(html: String) throws -> NSAttributedString {
        #if os(macOS)
        let source = html
        #else
        let source = tablesAsText(inHTML: html)
        #endif
        return try NSAttributedString(data: Data(source.utf8), options: [.documentType: NSAttributedString.DocumentType.html,
                                                                         .characterEncoding: String.Encoding.utf8.rawValue],
                                      documentAttributes: nil)
    }

    /// Tables of two or more rows and columns become paragraphs of Markdown; other tables are left alone.
    static func tablesAsText(inHTML html: String) -> String {
        func pieces(_ pattern: String, _ s: String) -> [String] {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
            let ns = s as NSString
            return regex.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range(at: 1)) }
        }
        guard let regex = try? NSRegularExpression(pattern: #"<table\b[^>]*>((?:(?!<table\b).)*?)</table\s*>"#,
                                                   options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return html }
        let ns = html as NSString
        var result = html as NSString
        for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)).reversed() {
            let rows = pieces(#"<tr\b[^>]*>(.*?)(?=</tr\s*>|<tr\b|$)"#, ns.substring(with: match.range(at: 1))).map { row in
                pieces(#"<t[dh]\b[^>]*>(.*?)(?=</t[dh]\s*>|<t[dh]\b|$)"#, row).map { cell in
                    cell.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
                        .replacingOccurrences(of: "&(#124|#x7c|vert|verbar);", with: "|", options: [.regularExpression, .caseInsensitive])
                        .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                }
            }.filter { !$0.isEmpty }
            guard rows.count >= 2, (rows.map(\.count).max() ?? 0) >= 2 else { continue }
            let text = "<p><br></p>" + table(rows).map { "<p>\($0)</p>" }.joined() + "<p><br></p>"
            result = result.replacingCharacters(in: match.range, with: text) as NSString
        }
        return result as String
    }

    // MARK: Rich text

    private static let markdownPrefixes = ["#", "- ", "* ", "> ", "|", "1. "]

    /// Rich text → note Markdown.
    static func markdown(from attr: NSAttributedString) -> String {
        let ns = attr.string as NSString
        let full = NSRange(location: 0, length: ns.length)
        guard full.length > 0 else { return "" }

        // The body text size: the size most of the letters are in.
        var sizes: [CGFloat: Int] = [:]
        attr.enumerateAttribute(.font, in: full) { value, range, _ in
            guard let font = value as? PlatformFont else { return }
            let letters = ns.substring(with: range).filter { !$0.isWhitespace }.count
            sizes[font.pointSize.rounded(), default: 0] += letters
        }
        let bodySize = sizes.max { $0.value < $1.value }?.key ?? 12

        var out: [String] = []
        var pendingTable: (id: ObjectIdentifier, cells: [Int: [Int: String]])?

        func flushTable() {
            guard let t = pendingTable else { return }
            pendingTable = nil
            let rows = t.cells.keys.sorted().map { r -> [String] in
                let row = t.cells[r]!
                return (0...(row.keys.max() ?? 0)).map { row[$0] ?? "" }
            }
            // A blank line on each side, so the table doesn't run into the text around it.
            out += [""] + table(rows) + [""]
        }

        ns.enumerateSubstrings(in: full, options: [.byParagraphs, .substringNotRequired]) { _, range, _, _ in
            let raw = ns.substring(with: range)
            let paragraph = range.length > 0 ? attr.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle : nil

            #if os(macOS)
            if let block = paragraph?.textBlocks.compactMap({ $0 as? NSTextTableBlock }).first {
                let id = ObjectIdentifier(block.table)
                if pendingTable?.id != id { flushTable(); pendingTable = (id, [:]) }
                let text = raw.trimmingCharacters(in: .whitespaces)
                let existing = pendingTable!.cells[block.startingRow]?[block.startingColumn]
                pendingTable!.cells[block.startingRow, default: [:]][block.startingColumn] =
                    existing.map { text.isEmpty ? $0 : "\($0) \(text)" } ?? text
                return
            }
            #endif
            flushTable()

            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { out.append(""); return }

            // Already Markdown (copied from a note): keep it as it is.
            if markdownPrefixes.contains(where: { trimmed.hasPrefix($0) }) && !(paragraph?.textLists.isEmpty == false) {
                out.append(raw)
                return
            }

            // Lists: "- item", indented by nesting level. The list marker text ("•\t") is dropped.
            if let lists = paragraph?.textLists, !lists.isEmpty {
                let item = trimmed.drop { "•◦▪‣-–*·\t ".contains($0) || $0.isNumber || $0 == "." || $0 == ")" }
                let itemRange = (raw as NSString).range(of: String(item), options: .backwards)
                let rich = itemRange.location == NSNotFound ? String(item)
                    : inline(attr, NSRange(location: range.location + itemRange.location, length: itemRange.length))
                out.append(String(repeating: "  ", count: lists.count - 1) + "- " + rich)
                return
            }
            if let first = trimmed.first, "•◦▪‣".contains(first) {
                out.append("- " + trimmed.dropFirst().trimmingCharacters(in: .whitespaces))
                return
            }

            // Headings: a short line in a clearly bigger font.
            let size = dominantSize(attr, range)
            let ratio = size / bodySize
            if ratio >= 1.15, trimmed.count <= 160, !trimmed.contains("\t") {
                let level = ratio >= 1.7 ? 1 : ratio >= 1.35 ? 2 : 3
                out.append(String(repeating: "#", count: level) + " " + trimmed)
                return
            }
            out.append(inline(attr, range))
        }
        flushTable()

        // At most one empty line in a row, none at the ends.
        var lines: [String] = []
        for line in out where !(line.isEmpty && (lines.last?.isEmpty ?? true)) { lines.append(line) }
        while lines.last?.isEmpty == true { lines.removeLast() }
        while lines.first?.isEmpty == true { lines.removeFirst() }
        return tableize(normalizeTables(lines.joined(separator: "\n")))
    }

    private static func dominantSize(_ attr: NSAttributedString, _ range: NSRange) -> CGFloat {
        var counts: [CGFloat: Int] = [:]
        attr.enumerateAttribute(.font, in: range) { value, r, _ in
            guard let font = value as? PlatformFont else { return }
            counts[font.pointSize.rounded(), default: 0] += r.length
        }
        return counts.max { $0.value < $1.value }?.key ?? 12
    }

    private static func traits(_ font: PlatformFont?) -> (bold: Bool, italic: Bool) {
        guard let font else { return (false, false) }
        #if os(macOS)
        let t = font.fontDescriptor.symbolicTraits
        return (t.contains(.bold), t.contains(.italic))
        #else
        let t = font.fontDescriptor.symbolicTraits
        return (t.contains(.traitBold), t.contains(.traitItalic))
        #endif
    }

    /// The paragraph's text with **bold** and _italic_ runs marked.
    private static func inline(_ attr: NSAttributedString, _ range: NSRange) -> String {
        guard range.length > 0 else { return "" }
        let ns = attr.string as NSString
        var runs: [(text: String, bold: Bool, italic: Bool)] = []
        attr.enumerateAttribute(.font, in: range) { value, r, _ in
            let t = traits(value as? PlatformFont)
            let text = ns.substring(with: r)
            if let last = runs.last, last.bold == t.bold, last.italic == t.italic {
                runs[runs.count - 1].text += text
            } else {
                runs.append((text, t.bold, t.italic))
            }
        }
        // A whole paragraph in bold is usually a label or a bold font, not emphasis.
        if runs.count == 1 { return runs[0].text.trimmingCharacters(in: .whitespaces) }
        return runs.map { run in
            let core = run.text.trimmingCharacters(in: .whitespaces)
            guard !core.isEmpty, run.bold || run.italic else { return run.text }
            let lead = String(run.text.prefix { $0 == " " }), trail = String(run.text.reversed().prefix { $0 == " " })
            var marked = core
            if run.italic { marked = "_\(marked)_" }
            if run.bold { marked = "**\(marked)**" }
            return lead + marked + trail
        }.joined().trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - Clipboard

enum PasteboardReader {
    #if os(macOS)
    private static var board: NSPasteboard { .general }
    private static var changeCount: Int { board.changeCount }
    #else
    private static var board: UIPasteboard { .general }
    private static var changeCount: Int { board.changeCount }
    #endif

    /// Set after the note text copies or cuts, so pasting it back keeps its own Markdown as-is.
    private static var ownChangeCount: Int?

    static func noteDidCopy() { ownChangeCount = changeCount }

    /// A picture on the clipboard (and no text with it), as image file data.
    static func imageData() -> Data? {
        #if os(macOS)
        guard board.string(forType: .string) == nil else { return nil }
        for type in [NSPasteboard.PasteboardType.png, .init("public.jpeg"), .init("public.heic"), .tiff] {
            if let data = board.data(forType: type) { return data }
        }
        return nil
        #else
        guard board.hasImages, !board.hasStrings else { return nil }
        for type in ["public.png", "public.jpeg", "public.heic"] {
            if let data = board.data(forPasteboardType: type) { return data }
        }
        return board.image?.pngData()
        #endif
    }

    static var hasImage: Bool {
        #if os(macOS)
        board.canReadItem(withDataConformingToTypes: ["public.image"])
        #else
        board.hasImages
        #endif
    }

    static func plainString() -> String? {
        #if os(macOS)
        board.string(forType: .string)
        #else
        board.string
        #endif
    }

    private static func richText() -> NSAttributedString? {
        #if os(macOS)
        let types = board.types ?? []
        guard types.contains(.rtf) || types.contains(.rtfd) || types.contains(.html) else { return nil }
        return board.readObjects(forClasses: [NSAttributedString.self])?.first as? NSAttributedString
        #else
        let kinds: [(String, NSAttributedString.DocumentType)] = [
            ("com.apple.flat-rtfd", .rtfd), ("public.rtf", .rtf), ("public.html", .html),
        ]
        for (type, docType) in kinds {
            guard let data = board.data(forPasteboardType: type) else { continue }
            if docType == .html, let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) {
                if let attr = try? PasteMarkdown.attributed(html: html) { return attr }
                continue
            }
            if let attr = try? NSAttributedString(data: data, options: [.documentType: docType], documentAttributes: nil) {
                return attr
            }
        }
        return nil
        #endif
    }

    /// What to paste into a note, when it should differ from the plain text on the clipboard; nil to paste normally.
    static func markdown() -> String? {
        let plain = plainString().map(PasteMarkdown.normalizeNewlines)
        if ownChangeCount == changeCount { return nil }
        let fromPlain = plain.map { PasteMarkdown.tableize(PasteMarkdown.normalizeTables($0)) }
        var result: String?
        if let plain, PasteMarkdown.hasMarkdownTable(plain) {
            // Already Markdown (Bear): more exact than its rich-text copy.
            result = fromPlain
        } else if let rich = richText() {
            let converted = PasteMarkdown.markdown(from: rich)
            // Some rich text loses its tables on the way in; the plain text's tab-separated rows still have them.
            if !PasteMarkdown.containsTable(converted), let fromPlain, PasteMarkdown.containsTable(fromPlain) {
                result = fromPlain
            } else if !converted.isEmpty {
                result = converted
            }
        }
        result = result ?? fromPlain
        return result == plain ? nil : result
    }
}

// MARK: - Tables in the note text

enum NoteTable {
    private static let separatorRegex = try! NSRegularExpression(pattern: #"^\s*\|?\s*(:?-{2,}:?|:-:?|-:)\s*(\|\s*(:?-{2,}:?|:-:?|-:|-)\s*)*\|?\s*$"#)

    /// "| --- | --- |"
    static func isSeparator(_ line: String) -> Bool {
        line.contains("-") && line.contains("|")
            && separatorRegex.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) != nil
    }

    static func isRow(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        return t.hasPrefix("|") && t.count >= 2
    }

    struct Block: Equatable {
        /// Each line without its newline.
        var lines: [NSRange]
        /// Index of the "| --- |" line, if there is one.
        var separator: Int?
    }

    /// Two or more consecutive "| … |" lines.
    static func blocks(in text: String) -> [Block] {
        let ns = text as NSString
        var blocks: [Block] = []
        var current = Block(lines: [], separator: nil)
        func flush() {
            if current.lines.count >= 2 { blocks.append(current) }
            current = Block(lines: [], separator: nil)
        }
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byLines) { line, range, _, _ in
            guard let line, isRow(line) else { flush(); return }
            if current.separator == nil, isSeparator(line) { current.separator = current.lines.count }
            current.lines.append(range)
        }
        flush()
        return blocks
    }

    /// Whether `location` (the caret) is in the table, counting the end of its last line.
    static func contains(_ table: Block, _ location: Int?) -> Bool {
        guard let location, let first = table.lines.first, let last = table.lines.last else { return false }
        return location >= first.location && location <= NSMaxRange(last)
    }

    /// The cells of a "| a | b |" row, trimmed.
    static func cells(in line: String) -> [String] {
        var t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") { t.removeLast() }
        return t.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// Offsets of the "|" characters in a row (UTF-16, relative to the line).
    static func pipes(in line: String) -> [Int] {
        var result: [Int] = []
        for (i, unit) in line.utf16.enumerated() where unit == 0x7C { result.append(i) }
        return result
    }
}
