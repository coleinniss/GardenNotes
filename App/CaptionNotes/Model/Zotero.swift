//  Zotero.swift
//  Import and sync papers, citations and annotations from the Zotero app on this Mac (one-way: Zotero → Caption Notes).
//  Uses Zotero's local API (http://localhost:23119/api/, Zotero 7+). No account or key: Zotero must be open, with
//  Settings › Advanced › "Allow other applications on this computer to communicate with Zotero" turned on.
//  Annotations from Zotero keep their Zotero key, so syncing updates them; annotations made here are never touched.

import Foundation
import CoreGraphics
import CaptionNotesUI

// MARK: - What Zotero sends (web API JSON)

struct ZoteroItem: Decodable, Sendable {
    struct Data: Decodable, Sendable {
        struct Creator: Decodable, Sendable { var firstName: String?; var lastName: String?; var name: String? }
        struct Tag: Decodable, Sendable { var tag: String }
        var key: String
        var itemType: String
        var title: String?
        var creators: [Creator]?
        var date: String?
        var parentItem: String?
        var contentType: String?
        var linkMode: String?
        var filename: String?
        var tags: [Tag]?
        var dateAdded: String?
        var dateModified: String?
        // Annotations
        var annotationType: String?
        var annotationText: String?
        var annotationComment: String?
        var annotationColor: String?
        var annotationPageLabel: String?
        var annotationPosition: String?
    }
    struct Meta: Decodable, Sendable { var creatorSummary: String?; var parsedDate: String? }
    var key: String
    var data: Data
    var meta: Meta?
    var citation: String?
    var bib: String?
}

/// A PDF in Zotero that can be imported.
struct ZoteroPaper: Identifiable, Hashable, Sendable {
    var id: String { attachmentKey }
    var itemKey: String?
    var attachmentKey: String
    var title: String
    /// "Hall et al." (Zotero's creator summary)
    var authors: String
    var year: String
    var citation: String
    var reference: String
    var annotationCount: Int
    var tags: [String]
}

enum ZoteroError: LocalizedError, Equatable {
    case notRunning, notAllowed, unexpected(Int), noFile(String), badPDF(String)

    var errorDescription: String? {
        switch self {
        case .notRunning: "Zotero isn’t open. Open Zotero, then try again."
        case .notAllowed: "Zotero is open but isn’t sharing with other apps. In Zotero, open Settings › Advanced and turn on “Allow other applications on this computer to communicate with Zotero”."
        case .unexpected(let code): "Zotero answered with an error (\(code)). Try again, or restart Zotero."
        case .noFile(let t): "Zotero doesn’t have the PDF for “\(t)” on this Mac."
        case .badPDF(let t): "The PDF for “\(t)” couldn’t be opened."
        }
    }
}

// MARK: - Converting Zotero annotations

enum ZoteroConvert {
    /// Zotero's colors, mapped to the app's six highlight colors.
    static func color(_ hex: String?) -> HighlightColor {
        switch hex?.lowercased() {
        case "#ffd400", "#ffff00": .yellow
        case "#f19837", "#ff8c19": .peach
        case "#5fb236", "#00ff00": .green
        case "#2ea8e5", "#0000ff": .blue
        case "#ff6666", "#e56eee", "#ff00ff": .pink
        case "#a28ae5", "#aaaaaa": .purple
        default: nearest(hex)
        }
    }

    private static func nearest(_ hex: String?) -> HighlightColor {
        guard let rgb = rgb(hex) else { return .yellow }
        let targets: [(HighlightColor, (Double, Double, Double))] = [
            (.yellow, (1, 0.83, 0)), (.peach, (0.95, 0.6, 0.2)), (.green, (0.37, 0.7, 0.21)),
            (.blue, (0.18, 0.66, 0.9)), (.pink, (0.9, 0.43, 0.6)), (.purple, (0.64, 0.54, 0.9)),
        ]
        return targets.min { d($0.1, rgb) < d($1.1, rgb) }!.0
        func d(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) -> Double {
            pow(a.0 - b.0, 2) + pow(a.1 - b.1, 2) + pow(a.2 - b.2, 2)
        }
    }

    static func rgb(_ hex: String?) -> (Double, Double, Double)? {
        guard var h = hex?.trimmingCharacters(in: .whitespaces), h.hasPrefix("#") else { return nil }
        h.removeFirst()
        guard h.count == 6, let v = Int(h, radix: 16) else { return nil }
        return (Double(v >> 16 & 0xFF) / 255, Double(v >> 8 & 0xFF) / 255, Double(v & 0xFF) / 255)
    }

    static func inkColor(_ hex: String?) -> InkColor {
        guard let (r, g, b) = rgb(hex) else { return .black }
        if max(r, g, b) < 0.35 { return .black }
        return b > r ? .blue : .red
    }

    /// "Leaf studies" → "#leaf-studies"
    /// A Zotero tag as a Garden #tag: lowercase, "&" read as "and", words joined by single dashes, other
    /// punctuation dropped, "/" kept for nesting. "Plant cells & light" → "#plant-cells-and-light".
    static func tag(_ zoteroTag: String) -> String? {
        let segments = zoteroTag.lowercased()
            .replacingOccurrences(of: "&", with: " and ")
            .split(separator: "/", omittingEmptySubsequences: true)
            .map { segment -> String in
                let kept = segment.map { $0.isLetter || $0.isNumber || $0 == "_" ? $0 : " " }
                return String(kept).split(whereSeparator: { $0 == " " }).joined(separator: "-")
            }
            .filter { !$0.isEmpty }
        return segments.isEmpty ? nil : "#" + segments.joined(separator: "/")
    }

    private struct Position: Decodable {
        var pageIndex: Int?
        var rects: [[Double]]?
        var paths: [[Double]]?
        var width: Double?
    }

    /// A Zotero annotation item as a reader annotation (nil for kinds the reader can't show).
    static func annotation(_ item: ZoteroItem) -> ReaderAnnotation? {
        let d = item.data
        guard d.itemType == "annotation", let type = d.annotationType else { return nil }
        let kind: ReaderAnnotation.Kind
        switch type {
        case "highlight": kind = .highlight
        case "underline": kind = .underline
        case "note": kind = .note
        case "text": kind = .text
        case "image": kind = .area
        case "ink": kind = .ink
        default: return nil
        }
        let position = d.annotationPosition.flatMap { try? JSONDecoder().decode(Position.self, from: Foundation.Data($0.utf8)) }
        let rects = (position?.rects ?? []).compactMap { r -> CGRect? in
            guard r.count == 4 else { return nil }
            return CGRect(x: min(r[0], r[2]), y: min(r[1], r[3]), width: abs(r[2] - r[0]), height: abs(r[3] - r[1]))
        }
        let comment = d.annotationComment ?? ""
        var a = ReaderAnnotation(kind: kind, color: color(d.annotationColor), page: position?.pageIndex ?? 0, rects: rects,
                                 quote: kind == .text ? comment : (d.annotationText ?? ""),
                                 comment: kind == .text ? "" : comment,
                                 tags: (d.tags ?? []).compactMap { tag($0.tag) })
        if kind == .ink {
            a.strokes = (position?.paths ?? []).map { path in
                stride(from: 0, to: path.count - 1, by: 2).map { PagePoint(CGPoint(x: path[$0], y: path[$0 + 1])) }
            }
            a.inkWidth = position?.width ?? 2
            a.inkColor = inkColor(d.annotationColor)
            let points = a.strokes.flatMap { $0 }.map(\.cg)
            if let first = points.first {
                let box = points.reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
                a.rects = [PageRect(box.insetBy(dx: -a.inkWidth, dy: -a.inkWidth))]
            }
        }
        if let added = d.dateAdded, let date = ISO8601DateFormatter().date(from: added) { a.created = date }
        a.zoteroKey = item.key
        return a
    }

    /// Bring Zotero's current annotations into `existing`: update ones that came from Zotero (keeping their id),
    /// add new ones, drop ones deleted in Zotero. Annotations made in Caption Notes stay as they are.
    static func merge(_ existing: [ReaderAnnotation], with incoming: [ReaderAnnotation]) -> (result: [ReaderAnnotation], added: Int, removed: Int) {
        let incomingKeys = Set(incoming.compactMap(\.zoteroKey))
        var result: [ReaderAnnotation] = []
        var removed = 0
        var seen = Set<String>()
        for old in existing {
            guard let key = old.zoteroKey else { result.append(old); continue }
            guard incomingKeys.contains(key), var new = incoming.first(where: { $0.zoteroKey == key }) else { removed += 1; continue }
            new.id = old.id
            result.append(new)
            seen.insert(key)
        }
        let added = incoming.filter { $0.zoteroKey.map { !seen.contains($0) } ?? false }
        return (result + added, added.count, removed)
    }

    /// "<span>(Hall et al., 2019)</span>" → "Hall et al., 2019"
    static func plainCitation(_ html: String?) -> String? {
        guard var s = html.map(stripHTML), !s.isEmpty else { return nil }
        if s.hasPrefix("("), s.hasSuffix(")") { s = String(s.dropFirst().dropLast()) }
        return s
    }

    static func stripHTML(_ html: String) -> String {
        var s = html.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (entity, char) in [("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#38;", "&"), ("&#39;", "'"), ("&nbsp;", " ")] {
            s = s.replacingOccurrences(of: entity, with: char)
        }
        return s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Talking to Zotero (Mac)

#if os(macOS)
enum ZoteroLocal {
    static let root = URL(string: "http://127.0.0.1:23119/api/")!
    static let style = "apa"

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 60
        return URLSession(configuration: c)
    }()

    /// Is Zotero open and sharing?
    static func check() async throws {
        _ = try await get(root)
    }

    private static func url(_ path: String, _ query: [String: String] = [:]) -> URL {
        var c = URLComponents(url: root.appendingPathComponent("users/0/" + path), resolvingAgainstBaseURL: false)!
        c.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }.sorted { $0.name < $1.name }
        return c.url!
    }

    private static func get(_ url: URL) async throws -> Data {
        if DemoMode.isOn { throw ZoteroError.notRunning } // your papers stay out of a demo
        var req = URLRequest(url: url)
        req.setValue("3", forHTTPHeaderField: "Zotero-API-Version")
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw ZoteroError.notRunning
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 403 { throw ZoteroError.notAllowed }
        guard (200..<300).contains(code) else { throw ZoteroError.unexpected(code) }
        return data
    }

    private static func items(_ path: String, _ query: [String: String] = [:]) async throws -> [ZoteroItem] {
        var q = query
        q["format"] = "json"
        return try JSONDecoder().decode([ZoteroItem].self, from: try await get(url(path, q)))
    }

    /// Every PDF in the Zotero library, with its paper's citation and reference.
    static func papers() async throws -> [ZoteroPaper] {
        let attachments = try await items("items", ["itemType": "attachment"])
            .filter { $0.data.contentType == "application/pdf" && $0.data.linkMode != "linked_url" }
        let annotations = try await annotationsByParent()
        let parentKeys = Array(Set(attachments.compactMap(\.data.parentItem)))
        var parents: [String: ZoteroItem] = [:]
        for start in stride(from: 0, to: parentKeys.count, by: 50) {
            let keys = parentKeys[start..<min(start + 50, parentKeys.count)].joined(separator: ",")
            for p in try await items("items", ["itemKey": keys, "include": "data,citation,bib", "style": style]) { parents[p.key] = p }
        }
        return attachments.map { a in
            let parent = a.data.parentItem.flatMap { parents[$0] }
            let title = parent?.data.title ?? a.data.title ?? a.data.filename ?? "Untitled PDF"
            let year = parent?.meta?.parsedDate.map { String($0.prefix(4)) } ?? ""
            let authors = parent?.meta?.creatorSummary ?? ""
            let fallback = [authors, year].filter { !$0.isEmpty }.joined(separator: ", ")
            return ZoteroPaper(itemKey: parent?.key, attachmentKey: a.key, title: title, authors: authors, year: year,
                               citation: ZoteroConvert.plainCitation(parent?.citation) ?? (fallback.isEmpty ? title : fallback),
                               reference: parent?.bib.map(ZoteroConvert.stripHTML) ?? title,
                               annotationCount: annotations[a.key]?.count ?? 0,
                               tags: (parent?.data.tags ?? []).compactMap { ZoteroConvert.tag($0.tag) })
        }
        .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    /// All annotations, grouped by the PDF attachment they belong to.
    static func annotationsByParent() async throws -> [String: [ZoteroItem]] {
        Dictionary(grouping: try await items("items", ["itemType": "annotation"]).filter { $0.data.parentItem != nil },
                   by: { $0.data.parentItem! })
    }

    /// The PDF on disk (Zotero returns a file:// URL).
    static func fileURL(_ attachmentKey: String) async throws -> URL? {
        let text = String(decoding: try await get(url("items/\(attachmentKey)/file/view/url")), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let u = URL(string: text), u.isFileURL, FileManager.default.fileExists(atPath: u.path) else { return nil }
        return u
    }
}

// MARK: - Import and sync

@MainActor
enum ZoteroSync {
    struct Summary { var papers = 0; var added = 0; var removed = 0 }

    /// Attachment keys already in the library (to mark papers as imported).
    static func importedKeys(in store: NoteStore) -> Set<String> {
        Set(store.notes.flatMap(\.attachments).compactMap { $0.zotero?.attachmentKey })
    }

    /// Copy the PDFs in, one note per paper (title, full reference, #zotero), with Zotero's annotations.
    /// `addingTags`: Garden tags chosen in the import window, added to every paper.
    static func importPapers(_ papers: [ZoteroPaper], into store: NoteStore, addingTags: [String] = []) async throws -> [Note.ID] {
        let annotations = try await ZoteroLocal.annotationsByParent()
        var created: [Note.ID] = []
        for paper in papers {
            guard let file = try await ZoteroLocal.fileURL(paper.attachmentKey) else { throw ZoteroError.noFile(paper.title) }
            var attachment: Attachment
            do { attachment = try AttachmentStore.importPDF(from: file) } catch { throw ZoteroError.badPDF(paper.title) }
            attachment.title = paper.title
            attachment.zotero = ZoteroSource(itemKey: paper.itemKey, attachmentKey: paper.attachmentKey,
                                             citation: paper.citation, reference: paper.reference, lastSynced: .now)
            attachment.annotations = (annotations[paper.attachmentKey] ?? []).compactMap(ZoteroConvert.annotation)
            let id = store.createNote(with: attachment)
            let tags = ZoteroPicker.noteTags(for: paper, adding: addingTags).joined(separator: " ")
            store.update(id) { n in
                n.title = paper.title
                n.body = paper.reference + "\n\n" + tags
                n.kind = .pdf(highlights: attachment.annotations.count)
            }
            created.append(id)
        }
        return created
    }

    /// Refresh every imported paper: citation, reference and Zotero's annotations.
    static func syncAll(in store: NoteStore) async throws -> Summary {
        guard !importedKeys(in: store).isEmpty else { return Summary() }
        let papers = Dictionary(uniqueKeysWithValues: try await ZoteroLocal.papers().map { ($0.attachmentKey, $0) })
        let annotations = try await ZoteroLocal.annotationsByParent()
        var summary = Summary()
        for note in store.notes {
            for attachment in note.attachments {
                guard let source = attachment.zotero else { continue }
                let incoming = (annotations[source.attachmentKey] ?? []).compactMap(ZoteroConvert.annotation)
                let merged = ZoteroConvert.merge(attachment.annotations, with: incoming)
                let paper = papers[source.attachmentKey]
                summary.papers += 1
                summary.added += merged.added
                summary.removed += merged.removed
                let changed = merged.result != attachment.annotations
                    || (paper.map { $0.citation != source.citation || $0.reference != source.reference } ?? false)
                store.update(note.id, touch: changed) { n in
                    guard let i = n.attachments.firstIndex(where: { $0.id == attachment.id }) else { return }
                    n.attachments[i].annotations = merged.result
                    if let paper {
                        n.attachments[i].zotero?.citation = paper.citation
                        n.attachments[i].zotero?.reference = paper.reference
                    }
                    n.attachments[i].zotero?.lastSynced = .now
                }
            }
        }
        return summary
    }
}
#endif
