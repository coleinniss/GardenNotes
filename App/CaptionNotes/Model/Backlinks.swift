//  Backlinks.swift
//  Which notes point at this one, and keeping them pointing at it when it's renamed.
//
//  A note points at another in two ways:
//  • a "[[Title]]" link anywhere in its body
//  • a synthesis quote whose source line is "> — Title"
//  Titles match the way links open notes (Router.openLink): trimmed, ignoring case.
//  Pure text functions, so they're easy to test; NoteStore applies them to the library.

import Foundation

struct Backlink: Identifiable, Equatable {
    enum Kind: Equatable { case link, quote }
    var noteID: Note.ID
    var kind: Kind
    /// The line that holds the link (brackets and Markdown marks left out), or the quoted words.
    var context: String
    /// Where that line is in the linking note's body, to open it scrolled there.
    var range: NSRange

    var id: String { "\(noteID)-\(range.location)" }
}

enum Backlinks {
    private static func same(_ a: String, _ b: String) -> Bool {
        a.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(b.trimmingCharacters(in: .whitespaces)) == .orderedSame
    }

    /// Whether a link's text names this title, with or without Bear's "|nickname" or "/heading".
    private static func names(_ inner: String, _ title: String) -> Bool {
        NoteMarkup.linkCandidates(inner).contains { same($0, title) }
    }

    /// The places in `text` that point at a note titled `title`, in order.
    static func references(to title: String, in text: String) -> [(kind: Backlink.Kind, context: String, range: NSRange)] {
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
        let ns = text as NSString
        var result: [(Backlink.Kind, String, NSRange)] = []
        var linkedLines = Set<Int>()
        for link in NoteMarkup.links(in: text) where names(ns.substring(with: link.inner), title) {
            let line = ns.lineRange(for: link.full)
            guard linkedLines.insert(line.location).inserted else { continue }
            result.append((.link, readable(ns.substring(with: line)), trimmed(line, in: ns)))
        }
        // "> — Title" after a quote: the quote is the line(s) just above it.
        var quoteLines: [String] = []
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byLines) { line, range, _, _ in
            guard let line else { return }
            if line.hasPrefix("> — ") {
                if same(String(line.dropFirst(4)), title) {
                    let words = quoteLines.joined(separator: " ")
                        .trimmingCharacters(in: CharacterSet(charactersIn: "“”\" ").union(.whitespaces))
                    result.append((.quote, words.isEmpty ? "Quoted" : "“\(words)”", range))
                }
                quoteLines = []
            } else if line.hasPrefix("> ") {
                quoteLines.append(String(line.dropFirst(2)))
            } else {
                quoteLines = []
            }
        }
        return result.sorted { $0.2.location < $1.2.location }
    }

    /// `text` with every "[[old]]" link and "> — old" quote source changed to `new`; nil if nothing pointed at `old`.
    static func renaming(_ old: String, to new: String, in text: String) -> String? {
        let old = old.trimmingCharacters(in: .whitespaces), new = new.trimmingCharacters(in: .whitespaces)
        guard !old.isEmpty, !new.isEmpty, old != new else { return nil }
        let ns = NSMutableString(string: text)
        var changed = false
        // Back to front, so earlier ranges stay valid.
        for link in NoteMarkup.links(in: text).reversed() where names(ns.substring(with: link.inner), old) {
            // Only the title changes; a nickname or heading after it stays.
            let inner = ns.substring(with: link.inner)
            let typed = inner.trimmingCharacters(in: .whitespaces)
            let suffix = same(typed, old) || !typed.lowercased().hasPrefix(old.lowercased())
                ? "" : String(typed.dropFirst(old.count))
            ns.replaceCharacters(in: link.inner, with: new + suffix)
            changed = true
        }
        var lines: [NSRange] = []
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byLines) { line, range, _, _ in
            if let line, line.hasPrefix("> — "), same(String(line.dropFirst(4)), old) { lines.append(range) }
        }
        for range in lines.reversed() {
            ns.replaceCharacters(in: range, with: "> — \(new)")
            changed = true
        }
        return changed ? ns as String : nil
    }

    /// "- [ ] Read **[[Ch. 7]]** #bio" → "Read Ch. 7 #bio"
    static func readable(_ line: String) -> String {
        var l = line.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["###### ", "##### ", "#### ", "### ", "## ", "# ", "- [ ] ", "- [x] ", "- [X] ", "- ", "* ", "> "] where l.hasPrefix(prefix) {
            l.removeFirst(prefix.count); break
        }
        l = NoteMarkup.plainLinks(l)
        for mark in ["[[", "]]", "**", "__"] { l = l.replacingOccurrences(of: mark, with: "") }
        return l.trimmingCharacters(in: .whitespaces)
    }

    private static func trimmed(_ line: NSRange, in ns: NSString) -> NSRange {
        var r = line
        while r.length > 0, let s = Unicode.Scalar(ns.character(at: NSMaxRange(r) - 1)), CharacterSet.newlines.contains(s) { r.length -= 1 }
        return r
    }
}

extension NoteStore {
    /// Live notes that link to or quote this note, most recently changed first.
    func backlinks(to id: Note.ID) -> [Backlink] {
        guard let target = note(id) else { return [] }
        let title = target.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return [] }
        return liveNotes
            .filter { $0.id != id }
            .sorted { $0.modified > $1.modified }
            .flatMap { other in
                Backlinks.references(to: title, in: other.body)
                    .map { Backlink(noteID: other.id, kind: $0.kind, context: $0.context, range: $0.range) }
            }
    }

    /// A note was renamed: point every link and quote source at the new title. Returns how many notes changed.
    /// Those notes aren't marked as edited (their order in the library stays put).
    @discardableResult
    func renameLinks(from old: String, to new: String, except id: Note.ID) -> Int {
        var count = 0
        for other in notes where other.id != id {
            guard let body = Backlinks.renaming(old, to: new, in: other.body) else { continue }
            update(other.id, touch: false) { $0.body = body }
            count += 1
        }
        return count
    }
}
