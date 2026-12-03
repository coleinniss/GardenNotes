//  LibraryFilter.swift
//  Sidebar destinations, in the order the Nav Row spec gives:
//  Today, All notes, Untagged, To-dos, Live sessions, PDFs, Annotations, then shared spaces and the tag tree.

import Foundation
import CaptionNotesUI

enum LibraryFilter: Hashable, Codable, Sendable {
    case today, all, untagged, todos, liveSessions, pdfs, annotations
    case space(String)
    case tag(String)
    case trash

    static let fixed: [LibraryFilter] = [.today, .all, .untagged, .todos, .liveSessions, .pdfs, .annotations]

    var title: String {
        switch self {
        case .today: "Today"
        case .all: "All notes"
        case .untagged: "Untagged"
        case .todos: "To-dos"
        case .liveSessions: "Live sessions"
        case .pdfs: "PDFs"
        case .annotations: "Annotations"
        case .space(let name): name
        case .tag(let tag): tag
        case .trash: "Trash"
        }
    }

    /// The title with a long tag shortened (back links).
    var shortTitle: String { if case .tag(let tag) = self { TagLabel.short(tag) } else { title } }

    /// SF Symbols mapping (the Figma wireframes use a placeholder glyph for every row).
    var symbol: String {
        switch self {
        case .today: "sun.max"
        case .all: "note.text"
        case .untagged: "tray"
        case .todos: "checklist"
        case .liveSessions: "captions.bubble"
        case .pdfs: "doc.richtext"
        case .annotations: "highlighter"
        case .space: "person.2"
        case .tag: "number"
        case .trash: "trash"
        }
    }

    func includes(_ note: Note) -> Bool {
        if case .trash = self { return note.trashed != nil }
        guard note.trashed == nil else { return false }
        return switch self {
        case .today: Calendar.current.isDateInToday(note.modified)
        case .all: true
        case .untagged: note.tags.isEmpty && note.synthesisOf == nil
        case .todos: note.hasOpenTodos
        case .liveSessions: if case .liveSession = note.kind { true } else { false }
        case .pdfs: note.hasPDF
        case .annotations: !note.captionMarks.isEmpty || note.attachments.contains { !$0.annotations.isEmpty }
        case .space(let name): note.space == name
        case .tag(let tag): note.tags.contains { TagParser.tag($0, isWithin: tag) }
        case .trash: false
        }
    }
}
