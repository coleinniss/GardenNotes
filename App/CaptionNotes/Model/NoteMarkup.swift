//  NoteMarkup.swift
//  Where tags and checklist items sit in the note text, in UTF-16 ranges (what the text view uses),
//  plus the small edits behind Return, Tab and tapping a checkbox. Pure, so it's easy to test.

import Foundation
import CaptionNotesUI

/// Replace `range` with `text`.
struct TextReplacement: Equatable {
    var range: NSRange
    var text: String
}

enum NoteMarkup {
    // Same rule as TagParser: # then a letter, not preceded by a letter, digit, _ or # ("# Heading" isn't a tag).
    private static let tagRegex = try! NSRegularExpression(pattern: #"(?<![\p{L}\p{N}_#])#\p{L}[\p{L}\p{N}_\-/]*"#)

    /// Ranges of every tag, including the "#". A trailing "/" isn't part of the tag.
    static func tagRanges(in text: String) -> [NSRange] {
        let ns = text as NSString
        return tagRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { match in
            var r = match.range
            while r.length > 2, ns.character(at: NSMaxRange(r) - 1) == 0x2F { r.length -= 1 }
            return r
        }
    }

    /// The parts of a long tag shown as "…": every one before the last (TagLabel).
    static func foldedParts(ofTag tag: String) -> [NSRange] {
        guard TagLabel.short(tag) != tag else { return [] }
        let ns = tag as NSString
        var result: [NSRange] = []
        var start = 1
        for i in 1..<ns.length where ns.character(at: i) == 0x2F {
            if i > start { result.append(NSRange(location: start, length: i - start)) }
            start = i + 1
        }
        return result
    }

    /// The tag being typed: the caret is inside it or right after its last character.
    static func activeTag(in text: String, selection: NSRange) -> NSRange? {
        guard selection.length == 0, selection.location != NSNotFound else { return nil }
        return tagRanges(in: text).first { selection.location > $0.location && selection.location <= NSMaxRange($0) }
    }

    // MARK: Note links ("[[Title]]", L1)

    struct Link: Equatable {
        /// "[[Title]]"
        var full: NSRange
        /// "Title"
        var inner: NSRange
        /// False while "[[Title" is still being typed (no "]]" yet).
        var closed = true
    }

    private static let linkRegex = try! NSRegularExpression(pattern: #"\[\[([^\[\]\n]*)\]\]"#)

    static func links(in text: String) -> [Link] {
        linkRegex.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length))
            .map { Link(full: $0.range, inner: $0.range(at: 1)) }
    }

    /// Where "|nickname" starts in a link's text ("∣" is a bar inside a table cell).
    static func aliasBar(_ inner: String) -> NSRange? {
        let r = (inner as NSString).rangeOfCharacter(from: CharacterSet(charactersIn: "|∣"))
        return r.location == NSNotFound || r.location == 0 || NSMaxRange(r) == (inner as NSString).length ? nil : r
    }

    /// `text` with each "[[Title]]" as it reads: the title, or the nickname if it has one.
    static func plainLinks(_ text: String) -> String {
        let out = NSMutableString(string: text)
        for link in links(in: text).reversed() {
            let inner = out.substring(with: link.inner)
            let shown = aliasBar(inner).map { (inner as NSString).substring(from: NSMaxRange($0)) } ?? inner
            out.replaceCharacters(in: link.full, with: shown)
        }
        return out as String
    }

    /// The title a link's text names, without Bear's "|nickname".
    static func linkTitle(_ inner: String) -> String {
        let title = aliasBar(inner).map { (inner as NSString).substring(to: $0.location) } ?? inner
        return title.replacingOccurrences(of: "\\/", with: "/").trimmingCharacters(in: .whitespaces)
    }

    /// Titles a link's text can mean, best first: as written, without a nickname, without a "/heading".
    static func linkCandidates(_ inner: String) -> [String] {
        var names = [inner.trimmingCharacters(in: .whitespaces), linkTitle(inner)]
        var parts = linkTitle(inner).components(separatedBy: "/")
        while parts.count > 1 {
            parts.removeLast()
            names.append(parts.joined(separator: "/").trimmingCharacters(in: .whitespaces))
        }
        return names.filter { !$0.isEmpty }
    }

    /// The link whose title the caret is in (being typed or edited).
    static func activeLink(in text: String, selection: NSRange) -> Link? {
        guard selection.length == 0, selection.location != NSNotFound else { return nil }
        if let link = links(in: text).first(where: { selection.location >= $0.inner.location && selection.location <= NSMaxRange($0.inner) }) {
            return link
        }
        // "[[Tit|" typed by hand: from the last "[[" on this line to the caret, with no brackets in between.
        let ns = text as NSString
        guard selection.location <= ns.length else { return nil }
        let line = ns.lineRange(for: NSRange(location: selection.location, length: 0))
        let before = NSRange(location: line.location, length: selection.location - line.location)
        let open = ns.range(of: "[[", options: .backwards, range: before)
        guard open.location != NSNotFound else { return nil }
        let inner = NSRange(location: NSMaxRange(open), length: selection.location - NSMaxRange(open))
        let typed = ns.substring(with: inner)
        guard !typed.contains("[") && !typed.contains("]") && typed.count <= 80 else { return nil }
        return Link(full: NSRange(location: open.location, length: inner.length + 2), inner: inner, closed: false)
    }

    struct Checkbox: Equatable {
        /// The whole line, without its newline.
        var line: NSRange
        /// "- [ ]" or "- [x]" at the start of the line.
        var marker: NSRange
        var checked: Bool
    }

    static func checkboxes(in text: String) -> [Checkbox] {
        let ns = text as NSString
        var result: [Checkbox] = []
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byLines) { line, range, _, _ in
            guard let line else { return }
            let checked: Bool
            if line.hasPrefix("- [ ] ") || line == "- [ ]" { checked = false }
            else if line.hasPrefix("- [x] ") || line.hasPrefix("- [X] ") || line == "- [x]" { checked = true }
            else { return }
            result.append(Checkbox(line: range, marker: NSRange(location: range.location, length: 5), checked: checked))
        }
        return result
    }

    /// Tapping the checkbox whose marker starts at `marker`: flips "[ ]" ↔ "[x]".
    static func checkboxToggle(in text: String, marker: Int) -> TextReplacement? {
        guard let box = checkboxes(in: text).first(where: { $0.marker.location == marker }) else { return nil }
        return TextReplacement(range: NSRange(location: marker + 3, length: 1), text: box.checked ? " " : "x")
    }

    /// A quoted annotation: consecutive lines starting with "> ".
    struct QuoteBlock: Equatable {
        /// Each line without its newline.
        var lines: [NSRange]
    }

    static func quoteBlocks(in text: String) -> [QuoteBlock] {
        let ns = text as NSString
        var blocks: [QuoteBlock] = []
        var current: [NSRange] = []
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byLines) { line, range, _, _ in
            if let line, line.hasPrefix("> ") || line == ">" {
                current.append(range)
            } else if !current.isEmpty {
                blocks.append(QuoteBlock(lines: current))
                current = []
            }
        }
        if !current.isEmpty { blocks.append(QuoteBlock(lines: current)) }
        return blocks
    }

    /// "> — Source, p. 3"
    static func isCitation(_ line: String) -> Bool { line.hasPrefix("> — ") }

    /// The quoted words of a "> “…”" line, without the marks and curly quotes.
    static func quoteText(_ line: String) -> String {
        var s = Substring(line)
        if s.hasPrefix("> ") { s = s.dropFirst(2) }
        s = s.drop { $0 == "“" || $0 == "\"" }
        while let last = s.last, last == "”" || last == "\"" { s = s.dropLast() }
        return s.trimmingCharacters(in: .whitespaces)
    }

    /// Return in a checklist or bullet item continues the list; Return on an empty item ends it.
    static func returnReplacement(in text: String, at location: Int) -> TextReplacement? {
        let ns = text as NSString
        guard location <= ns.length else { return nil }
        var line = ns.lineRange(for: NSRange(location: location, length: 0))
        if line.length > 0, ns.character(at: NSMaxRange(line) - 1) == 10 { line.length -= 1 }
        let content = ns.substring(with: line)
        for prefix in ["- [ ] ", "- [x] ", "- [X] ", "- "] where content.hasPrefix(prefix) {
            guard location >= line.location + (prefix as NSString).length else { return nil }
            if content.dropFirst(prefix.count).allSatisfy(\.isWhitespace) {
                return TextReplacement(range: line, text: "")
            }
            let next = prefix.hasPrefix("- [") ? "- [ ] " : prefix
            return TextReplacement(range: NSRange(location: location, length: 0), text: "\n" + next)
        }
        return nil
    }
}
