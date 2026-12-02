//  Attachment.swift
//  A file added to a note (L2 "Paste a URL or PDF"). PDFs are copied into the app's
//  Application Support/Attachments folder so the note keeps working if the original moves.

import Foundation

/// Where a PDF came from in Zotero, and how to cite it.
struct ZoteroSource: Codable, Hashable, Sendable {
    /// The Zotero item (the paper); nil for a PDF that stands alone in Zotero.
    var itemKey: String?
    /// The PDF attachment item.
    var attachmentKey: String
    /// In-text citation without parentheses, e.g. "Hall, 2019".
    var citation: String
    /// Full reference (APA), plain text.
    var reference: String
    var lastSynced: Date
}

struct Attachment: Identifiable, Codable, Hashable, Sendable {
    /// L2 "Show as": Link = one line of inline text, Preview = card with the first page.
    enum Display: String, Codable, Sendable { case link, preview }

    var id = UUID()
    var title: String
    var fileName: String
    var pageCount: Int
    var display: Display = .preview
    var added = Date.now
    /// Highlights, notes and drawings made in the PDF Reader.
    var annotations: [ReaderAnnotation] = []
    /// Set when the PDF came from Zotero; syncing refreshes its citation and Zotero's annotations.
    var zotero: ZoteroSource?
    /// The annotations made before the reader's notes listed them have been put into the note as cards (once).
    var annotationsInNotes = false

    var fileURL: URL? { AttachmentStore.directory?.appendingPathComponent(fileName) }
}

extension Attachment {
    // Libraries saved before annotations existed don't have the key.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        fileName = try c.decode(String.self, forKey: .fileName)
        pageCount = try c.decode(Int.self, forKey: .pageCount)
        display = try c.decodeIfPresent(Display.self, forKey: .display) ?? .preview
        added = try c.decodeIfPresent(Date.self, forKey: .added) ?? .now
        annotations = try c.decodeIfPresent([ReaderAnnotation].self, forKey: .annotations) ?? []
        zotero = try c.decodeIfPresent(ZoteroSource.self, forKey: .zotero)
        annotationsInNotes = try c.decodeIfPresent(Bool.self, forKey: .annotationsInNotes) ?? false
    }
}

extension Note {
    var hasPDF: Bool {
        if case .pdf = kind { return true }
        return !attachments.isEmpty
    }
}
