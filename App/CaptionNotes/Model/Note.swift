//  Note.swift
//  A note is plain Markdown-ish text. Tags live in the text (#class/bio) — "tags are the folders".

import SwiftUI
import CaptionNotesUI

struct Note: Identifiable, Codable, Hashable, Sendable {
    enum Kind: Codable, Hashable, Sendable {
        case note
        case liveSession(minutes: Int)
        case pdf(highlights: Int)
        case image(count: Int)
    }

    var id = UUID()
    var title = ""
    var body = ""
    var kind: Kind = .note
    /// Shared space (CloudKit share unit) this note belongs to, if any.
    var space: String?
    /// PDFs added to the note (drag and drop or Add PDF…), shown above the text.
    var attachments: [Attachment] = []
    var created = Date.now
    var modified = Date.now
    /// When the note was moved to the Trash. Trashed notes only show in Trash and are deleted after 30 days.
    var trashed: Date?
    /// Live session captions, in order (Live sessions only).
    var transcript: [CaptionLine] = []
    /// The live session's audio, saved with the note.
    var recording: SessionRecording?
    /// Highlights and quick marks on the captions (Live sessions only).
    var captionMarks: [CaptionMark] = []
    /// This note is the synthesis for a tag: your own understanding of what's filed under it ("#class/bio").
    var synthesisOf: String?
    /// Live sessions: the PDF pages that were open beside the captions, and when (PageLinks).
    var pageVisits: [PageVisit] = []

    var isEmpty: Bool {
        attachments.isEmpty && title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Tags found in the title and body, in order of first appearance, without duplicates.
    var tags: [String] { TagParser.tags(in: title + "\n" + body) }

    var hasOpenTodos: Bool { body.contains("- [ ]") }

    /// First line of real content, with Markdown markers removed. Used by Note Cell.
    var snippet: String {
        for raw in body.split(separator: "\n", omittingEmptySubsequences: true) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("![]("), line.hasSuffix(")") { continue } // an image
            for prefix in ["#### ", "### ", "## ", "# ", "- [ ] ", "- [x] ", "- ", "* ", "> "] where line.hasPrefix(prefix) {
                line.removeFirst(prefix.count)
                break
            }
            let withoutTags = TagParser.strip(line).trimmingCharacters(in: .whitespaces)
            if !withoutTags.isEmpty {
                return ["**", "[[", "]]"].reduce(NoteMarkup.plainLinks(line)) { $0.replacingOccurrences(of: $1, with: "") }
            }
        }
        return ""
    }

    var displayTitle: String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "New note" : t
    }

    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return true }
        return title.localizedCaseInsensitiveContains(q) || body.localizedCaseInsensitiveContains(q)
            || transcript.contains { $0.text.localizedCaseInsensitiveContains(q) }
            || attachments.contains { $0.title.localizedCaseInsensitiveContains(q) }
    }
}

extension Note {
    enum CodingKeys: String, CodingKey { case id, title, body, kind, space, attachments, created, modified, trashed, transcript, recording, captionMarks, synthesisOf, pageVisits }

    /// Decodes libraries saved before attachments existed.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id),
                  title: try c.decode(String.self, forKey: .title),
                  body: try c.decode(String.self, forKey: .body),
                  kind: try c.decode(Kind.self, forKey: .kind),
                  space: try c.decodeIfPresent(String.self, forKey: .space),
                  attachments: try c.decodeIfPresent([Attachment].self, forKey: .attachments) ?? [],
                  created: try c.decode(Date.self, forKey: .created),
                  modified: try c.decode(Date.self, forKey: .modified))
        trashed = try c.decodeIfPresent(Date.self, forKey: .trashed)
        transcript = try c.decodeIfPresent([CaptionLine].self, forKey: .transcript) ?? []
        recording = try c.decodeIfPresent(SessionRecording.self, forKey: .recording)
        captionMarks = (try? c.decodeIfPresent([CaptionMark].self, forKey: .captionMarks)) ?? []
        synthesisOf = try c.decodeIfPresent(String.self, forKey: .synthesisOf)
        pageVisits = (try? c.decodeIfPresent([PageVisit].self, forKey: .pageVisits)) ?? []
    }
}

enum TagParser {
    // A tag is # followed by a letter, then letters, digits, -, _ or / (nesting). "# Heading" is not a tag.
    // Group 1 is the boundary before the # (start of text or a non-word character), group 2 is the tag.
    private static let pattern = /(^|[^\p{L}\p{N}_#])#([\p{L}][\p{L}\p{N}_\-\/]*)/

    static func tags(in text: String) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for match in text.matches(of: pattern) {
            var tag = "#" + String(match.output.2)
            while tag.hasSuffix("/") { tag.removeLast() }
            if seen.insert(tag.lowercased()).inserted { result.append(tag) }
        }
        return result
    }

    /// "#class/bio" → "bio": the name shown next to the tag icon.
    static func leafName(_ tag: String) -> String {
        tag.dropFirst().split(separator: "/").last.map(String.init) ?? String(tag.dropFirst())
    }

    /// `text` with long tags shown short ("#…/…/survey"), for previews.
    static func shortened(_ text: String) -> String {
        text.replacing(pattern) { String($0.output.1) + TagLabel.short("#" + $0.output.2) }
    }

    static func strip(_ text: String) -> String {
        text.replacing(pattern) { String($0.output.1) }
    }

    /// `#class/bio` is inside `#class`.
    static func tag(_ tag: String, isWithin parent: String) -> Bool {
        let t = tag.lowercased(), p = parent.lowercased()
        return t == p || t.hasPrefix(p + "/")
    }
}

extension Note {
    /// - Parameter color: the color for a tag, if it's color-coded.
    func cellModel(color: (String) -> TagColor? = { _ in nil }) -> NoteCellModel {
        let kind: NoteCellModel.Kind = switch self.kind {
        case .note: .note
        case .liveSession(let m): .liveSession(minutes: m)
        case .pdf(let h): .pdf(highlights: h)
        case .image(let c): .image(count: c)
        }
        let snippet = self.snippet.isEmpty
            ? attachments.map { "\($0.title)  \($0.pageCount) page\($0.pageCount == 1 ? "" : "s")" }.joined(separator: ", ")
            : TagParser.shortened(self.snippet)
        let tags = self.tags
        var colors: [String: Color] = [:]
        for tag in tags { if let c = color(tag) { colors[tag] = c.color } }
        return NoteCellModel(id: id, kind: kind, title: displayTitle, snippet: snippet,
                             tags: tags.isEmpty ? ["Untagged"] : tags,
                             timeText: Self.cellTime(modified), tagColors: colors)
    }

    static func cellTime(_ date: Date) -> String {
        Calendar.current.isDateInToday(date)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.month(.abbreviated).day())
    }
}
