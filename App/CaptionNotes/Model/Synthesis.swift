//  Synthesis.swift
//  A synthesis is a note that says what you understand about a tag, written while looking at what's filed under it.
//  It's an ordinary note (same editor, search and sync) with `synthesisOf` set to the tag. One per tag.
//  Quoting a passage into it adds a quote block with its source, the same format PDF quotes use:
//
//      > “Mitochondria fold their inner membrane into cristae.”
//      > — Lecture 9: Cell energy
//
//  Tags are taken out of quoted text, so a quote never files the synthesis under a tag again.
//  A tag whose synthesis has your own words in it (not only quotes) flowers in the garden.

import Foundation

enum Synthesis {
    /// Something of your own in it: a line that isn't a quote or its source. Only then does the plant flower.
    static func hasOwnWords(_ note: Note) -> Bool {
        note.body.split(separator: "\n").contains { line in
            let l = line.trimmingCharacters(in: .whitespaces)
            return !l.isEmpty && !l.hasPrefix(">") && !TagParser.strip(l).trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    static func title(for tag: String) -> String { "\(TagParser.leafName(tag).capitalized) · synthesis" }

    /// The quote block for a passage, ending with a blank line so the next thing typed starts fresh.
    static func quote(_ passage: Passage, from note: Note) -> String {
        "> “\(quotedText(passage, from: note))”\n> — \(note.displayTitle)\n\n"
    }

    /// The words a quote of this passage shows: one line, tags and Markdown marks left out.
    static func quotedText(_ passage: Passage, from note: Note) -> String {
        let source = passage.scope == .note ? (note.snippet.isEmpty ? note.displayTitle : note.snippet)
            : passage.scope == .tableRow ? passage.readableText.replacingOccurrences(of: "\n", with: " · ") : passage.text
        return source.split(separator: "\n")
            .map { line -> String in
                var l = TagParser.strip(String(line)).trimmingCharacters(in: .whitespaces)
                for prefix in ["###### ", "##### ", "#### ", "### ", "## ", "# ", "- [ ] ", "- [x] ", "- ", "* ", "> "] where l.hasPrefix(prefix) {
                    l.removeFirst(prefix.count); break
                }
                return l.trimmingCharacters(in: .whitespaces)
            }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// A quote's citation chip is a link back to the passage. Its link value carries the quoted words too.
    static func citationLink(title: String, quote: String) -> String { "\u{1}cite\u{1}\(title)\u{1}\(quote)" }

    static func parseCitationLink(_ value: String) -> (title: String, quote: String)? {
        let parts = value.components(separatedBy: "\u{1}")
        guard parts.count == 4, parts[1] == "cite" else { return nil }
        return (parts[2], parts[3])
    }

    /// Where a quote came from: the note named in its citation, and the passage whose words it quotes
    /// (or, if the note changed since, the first line that starts the same way).
    @MainActor static func source(ofQuote quote: String, citation: String, in store: NoteStore) -> (note: Note.ID, range: NSRange?)? {
        let title = citation.trimmingCharacters(in: .whitespaces)
        guard let note = store.liveNotes.first(where: { $0.displayTitle.caseInsensitiveCompare(title) == .orderedSame }) else { return nil }
        let wanted = quote.trimmingCharacters(in: .whitespaces).lowercased()
        if let passage = PassageParser.passages(in: note).first(where: { quotedText($0, from: note).lowercased() == wanted }) {
            return (note.id, passage.scope == .note ? nil : passage.range)
        }
        let start = String(wanted.prefix(40))
        guard !start.isEmpty else { return (note.id, nil) }
        let ns = note.body as NSString
        var found: NSRange?
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byLines) { line, range, _, stop in
            guard let line else { return }
            let plain = TagParser.strip(line).replacingOccurrences(of: "**", with: "").lowercased()
            if plain.contains(start) || (plain.count > 12 && wanted.contains(plain.trimmingCharacters(in: CharacterSet(charactersIn: " #-*>|")))) {
                found = range; stop.pointee = true
            }
        }
        return (note.id, found)
    }
}

extension NoteStore {
    /// The tag's synthesis note, if there is one (not in the Trash).
    func synthesis(for tag: String) -> Note? {
        liveNotes.first { $0.synthesisOf?.lowercased() == tag.lowercased() }
    }

    /// The tag's synthesis, made if there isn't one yet.
    @discardableResult
    func synthesisID(for tag: String) -> Note.ID {
        if let existing = synthesis(for: tag) { return existing.id }
        let id = create()
        update(id) {
            $0.title = Synthesis.title(for: tag)
            $0.synthesisOf = tag
        }
        return id
    }

    /// Add a passage to the end of the tag's synthesis as a quote with its source.
    @discardableResult
    func quote(_ passage: Passage, from note: Note, inSynthesisOf tag: String) -> Note.ID {
        let id = synthesisID(for: tag)
        update(id) { synthesis in
            let trimmed = synthesis.body.trimmingCharacters(in: .whitespacesAndNewlines)
            synthesis.body = (trimmed.isEmpty ? "" : trimmed + "\n\n") + Synthesis.quote(passage, from: note)
        }
        return id
    }
}
