//  LiveQuote.swift
//  The live redesign, step 4: coding a highlight sends it to the notes, at the cursor, with its #code.
//
//    > “make ATP”
//    > — Live, 12:03 · #finding
//    |                      ← the cursor lands here, so your thought joins the quote's paragraph
//                             (and is filed under #finding with it)
//
//  The quote starts a paragraph of its own (a blank line before it when there's text above), and the text
//  that was after the cursor moves down past a blank line. Undo takes out exactly what was put in.
//  The PDF reader codes highlights the same way, citing the page instead of the time:
//
//    > “make ATP”
//    > — Cell Biology, Ch. 9, p. 12 · #finding
//
//  Ranges are UTF-16 offsets into the note body, like the text view's. Pure, so it's easy to test.

import Foundation

enum LiveQuote {
    /// The quote for a coded highlight.
    static func quote(_ words: String, stamp: String, code: Code) -> String {
        quote(words, source: "Live, \(stamp)", code: code)
    }

    /// The quote for a coded highlight from `source` ("Live, 12:03", or "Cell Biology, p. 12" in the reader).
    static func quote(_ words: String, source: String, code: Code) -> String {
        let flat = words.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return "> “\(flat)”\n> — \(source) · \(code.tag)"
    }

    /// The card for an annotation made before the notes listed them: its words (or a sticky note's text), its
    /// page, and its first #tag that's a code, else its color's tag. nil for drawings and areas with no words.
    static func card(for a: ReaderAnnotation, in attachment: Attachment) -> String? {
        let words = (a.kind == .note ? a.comment : a.quote).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return nil }
        let code = a.tags.lazy.compactMap { Codebook.code(forTag: $0) }.first
            ?? Codebook.code(forTag: a.color.defaultTag)
            ?? Code(name: a.color.name, tag: a.color.defaultTag, color: a.color)
        return quote(words, source: a.citation(in: attachment), code: code)
    }

    /// A coded PDF quote's place, from the link on its words (`Synthesis.citationLink` with the title
    /// "Cell Biology, Ch. 9, p. 12"): the source's title, the page (0-based) and the quoted words.
    static func page(forLink link: String) -> (source: String, page: Int, quote: String)? {
        guard let cite = Synthesis.parseCitationLink(link), let r = cite.title.range(of: ", p. ", options: .backwards),
              let n = Int(cite.title[r.upperBound...].trimmingCharacters(in: .whitespaces)), n > 0 else { return nil }
        return (String(cite.title[..<r.lowerBound]), n - 1, cite.quote)
    }

    struct Insertion: Equatable {
        var body: String
        /// Where the cursor goes: the start of the line right under the quote.
        var cursor: Int
        /// What was put in, and where, for Undo.
        var range: NSRange
        var text: String
    }

    /// `quote` put into `body` at `point` (clamped to the body).
    static func insert(_ quote: String, into body: String, at point: Int) -> Insertion {
        let ns = body as NSString
        let p = max(0, min(point, ns.length))
        let before = ns.substring(to: p), after = ns.substring(from: p)
        let lead = before.isEmpty || before.hasSuffix("\n\n") ? "" : before.hasSuffix("\n") ? "\n" : "\n\n"
        let trail = after.isEmpty || after.hasPrefix("\n\n") ? "" : after.hasPrefix("\n") ? "\n" : "\n\n"
        let head = lead + quote + "\n"
        let text = head + trail
        return Insertion(body: before + text + after,
                         cursor: p + (head as NSString).length,
                         range: NSRange(location: p, length: (text as NSString).length),
                         text: text)
    }

    /// The caption a coded quote came from, from the link on its words (`Synthesis.citationLink` with the title
    /// "Live, 14:02"): the line said at that time whose text holds the quote, else the first line at that time.
    static func line(forLink link: String, in transcript: [CaptionLine]) -> CaptionLine? {
        guard let cite = Synthesis.parseCitationLink(link), cite.title.hasPrefix("Live, ") else { return nil }
        let stamp = String(cite.title.dropFirst("Live, ".count))
        let atTime = transcript.filter { $0.stamp == stamp }
        let quote = cite.quote.lowercased()
        return atTime.first { !quote.isEmpty && $0.text.lowercased().contains(quote) } ?? atTime.first
    }

    /// The coded quotes in a note body: each card from its first "> " line to the end of its
    /// "> — Live, 14:02 · #code" (or "> — Source, p. 12 · #code") line. Their text is read-only in the notes.
    static func lockedRanges(in body: String) -> [NSRange] {
        let ns = body as NSString
        func locks(_ line: String) -> Bool {
            line.hasPrefix("> — Live, ") || (line.hasPrefix("> — ") && line.contains(", p. ") && line.contains(" · #"))
        }
        return NoteMarkup.quoteBlocks(in: body).compactMap { block in
            guard block.lines.contains(where: { locks(ns.substring(with: $0)) }),
                  let first = block.lines.first, let last = block.lines.last else { return nil }
            return NSRange(location: first.location, length: NSMaxRange(last) - first.location)
        }
    }

    /// Whether typing, pasting or deleting `range` (with `text`) leaves the coded quote cards intact. A card can
    /// be removed whole (select all of it), and a new line can go right above it, but its words can't change,
    /// nothing can be typed into it, and the line under it can't be joined onto it.
    static func allowsEdit(_ range: NSRange, with text: String, in body: String) -> Bool {
        let length = (body as NSString).length
        for card in lockedRanges(in: body) {
            if range.location <= card.location, NSMaxRange(range) >= NSMaxRange(card) { continue }
            let withNewline = NSMaxRange(card) + (NSMaxRange(card) < length ? 1 : 0)
            if range.length == 0 {
                if range.location > card.location, range.location <= NSMaxRange(card) { return false }
                if range.location == card.location, !text.hasSuffix("\n") { return false }
            } else if range.location < withNewline, NSMaxRange(range) > card.location {
                return false
            }
        }
        return true
    }

    /// A caret that would land inside a coded quote card (from its first character to the end of its last line)
    /// steps out of it: back to the end of the line above when it was moving back, or on to the start of the
    /// line under it when moving forward. `atTop`: it was moving back but the card starts the text (nothing
    /// above it but the title). nil when the caret isn't in a card.
    static func caretOutsideCards(_ location: Int, movingBack: Bool, in body: String) -> (location: Int, atTop: Bool)? {
        let cards = lockedRanges(in: body)
        let length = (body as NSString).length
        var at = location, moved = false, atTop = false
        while let card = cards.first(where: { at >= $0.location && at <= NSMaxRange($0) }) {
            moved = true
            if movingBack, card.location > 0 { at = card.location - 1; continue }
            if movingBack { atTop = true }
            // Forward (or nothing above): the start of the line under it, or its end if it ends the text.
            at = min(NSMaxRange(card) + 1, length)
            if at == NSMaxRange(card) { break }
        }
        return moved ? (at, atTop) : nil
    }

    /// `body` with an insertion taken back out: at the same place if it's still there, else wherever that
    /// text now is (other words were typed above it). nil if it's gone (already edited away).
    static func remove(_ insertion: Insertion, from body: String) -> String? {
        let ns = body as NSString
        let r = insertion.range
        if NSMaxRange(r) <= ns.length, ns.substring(with: r) == insertion.text {
            return ns.replacingCharacters(in: r, with: "")
        }
        let found = ns.range(of: insertion.text)
        guard found.location != NSNotFound else { return nil }
        return ns.replacingCharacters(in: found, with: "")
    }

    // MARK: Changing a card (the reader's notes: a code, or Remove)

    /// The card in `body` that quotes `words` from `source` ("Cell Biology, p. 12"), if there is one.
    static func cardRange(quoting words: String, source: String, in body: String) -> NSRange? {
        let ns = body as NSString
        let flat = words.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return lockedRanges(in: body).first { r in
            let card = ns.substring(with: r)
            return card.contains("“\(flat)”") && card.contains("> — \(source) · ")
        }
    }

    /// The card's code tag: the "#tag" after the last " · ".
    static func tag(ofCard range: NSRange, in body: String) -> String? {
        let card = (body as NSString).substring(with: range)
        guard let r = card.range(of: " · #", options: .backwards) else { return nil }
        let tag = card[card.index(after: card.index(after: card.index(after: r.lowerBound)))...]
        return String(tag.prefix { !$0.isWhitespace })
    }

    /// `body` with the card's code changed to `tag`. nil if the card has no code.
    static func retag(card range: NSRange, to tag: String, in body: String) -> String? {
        let ns = body as NSString
        guard NSMaxRange(range) <= ns.length, let old = self.tag(ofCard: range, in: body) else { return nil }
        let card = ns.substring(with: range)
        guard let r = card.range(of: " · \(old)", options: .backwards) else { return nil }
        return ns.replacingCharacters(in: range, with: card.replacingCharacters(in: r, with: " · \(tag)"))
    }

    /// `body` without the card, and without the blank line it leaves (so the text around it closes up).
    /// `at` and `text` put it back (Undo).
    static func removing(card range: NSRange, from body: String) -> (body: String, at: Int, text: String) {
        let ns = body as NSString
        var r = range
        // The card's own line break, then one blank line (or the blank line before it, at the end).
        if NSMaxRange(r) < ns.length, ns.character(at: NSMaxRange(r)) == 10 { r.length += 1 }
        if NSMaxRange(r) < ns.length, ns.character(at: NSMaxRange(r)) == 10 { r.length += 1 }
        else if r.location > 0, ns.character(at: r.location - 1) == 10, NSMaxRange(r) == ns.length { r.location -= 1; r.length += 1 }
        let text = ns.substring(with: r)
        return (ns.replacingCharacters(in: r, with: ""), r.location, text)
    }
}
