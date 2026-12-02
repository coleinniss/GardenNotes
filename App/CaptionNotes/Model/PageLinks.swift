//  PageLinks.swift
//  "Said at the same time" (Figma page 15, M5): while a live session runs with a PDF open beside the captions,
//  the session remembers which page was showing and when ("p. 12 open from 14:02 to 14:11").
//  Captions said then link to that page, and the page links back to that moment in the session.
//  Visits are kept on the session's note. Times are session time, like caption lines.

import Foundation

struct PageVisit: Codable, Hashable, Sendable {
    /// The note the PDF belongs to, and the PDF.
    var noteID: UUID
    var attachmentID: UUID
    /// 0-based.
    var page: Int
    var start: TimeInterval
    var end: TimeInterval

    var duration: TimeInterval { end - start }
    func contains(_ t: TimeInterval) -> Bool { t >= start && t <= end }
    /// "p. 12"
    var pageLabel: String { "p. \(page + 1)" }
    /// "14:02–14:11"
    var timeRange: String { "\(CaptionLine.stamp(start)) to \(CaptionLine.stamp(end))" }
}

/// Keeps track of the page on screen during a live session and turns it into visits.
struct PageVisitRecorder {
    /// A glance shorter than this (flipping past a page) isn't a visit.
    static let minimumVisit: TimeInterval = 3

    private(set) var visits: [PageVisit] = []
    private var open: PageVisit?

    init(visits: [PageVisit] = []) { self.visits = visits }

    /// This page is now showing (nil: no PDF showing).
    mutating func show(_ page: (noteID: UUID, attachmentID: UUID, page: Int)?, at t: TimeInterval) {
        if let current = open, let page, current.attachmentID == page.attachmentID, current.page == page.page { return }
        close(at: t)
        guard let page else { return }
        open = PageVisit(noteID: page.noteID, attachmentID: page.attachmentID, page: page.page, start: t, end: t)
    }

    /// Ends the visit in progress (stop, pause, switching back to notes).
    mutating func close(at t: TimeInterval) {
        guard var visit = open else { return }
        open = nil
        visit.end = max(visit.start, t)
        guard visit.duration >= Self.minimumVisit else { return }
        // Back to the same page right after a glance elsewhere: one visit.
        if var last = visits.last, last.attachmentID == visit.attachmentID, last.page == visit.page, visit.start - last.end < 10 {
            last.end = visit.end
            visits[visits.count - 1] = last
        } else {
            visits.append(visit)
        }
    }

    /// Saved visits plus the one in progress (so captions link while it's still open).
    func current(at t: TimeInterval) -> [PageVisit] {
        guard var visit = open else { return visits }
        visit.end = max(visit.start, t)
        return visits + [visit]
    }
}

enum PageLinks {
    /// The page showing when this was said (the latest visit if two touch).
    static func visit(at t: TimeInterval, in visits: [PageVisit]) -> PageVisit? {
        visits.last { $0.contains(t) }
    }
}

extension NoteStore {
    /// Sessions that had this page open, with when: newest session first.
    func sessions(showing attachmentID: UUID, page: Int) -> [(session: Note, visit: PageVisit)] {
        liveNotes
            .filter { !$0.pageVisits.isEmpty }
            .sorted { $0.created > $1.created }
            .flatMap { session in
                session.pageVisits.filter { $0.attachmentID == attachmentID && $0.page == page }.map { (session, $0) }
            }
    }
}
