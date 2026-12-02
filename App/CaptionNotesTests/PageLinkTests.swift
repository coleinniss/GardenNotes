import Testing
import Foundation
@testable import CaptionNotes

@MainActor
struct PageLinkTests {
    private let note = UUID(), pdf = UUID()
    private func page(_ p: Int) -> (noteID: UUID, attachmentID: UUID, page: Int) { (note, pdf, p) }

    @Test func recordsVisitsAndSkipsGlances() {
        var r = PageVisitRecorder()
        r.show(page(11), at: 120)      // p. 12 from 2:00
        r.show(page(12), at: 300)      // p. 13 for one second: a glance
        r.show(page(13), at: 301)
        r.show(nil, at: 400)           // back to notes
        #expect(r.visits.map(\.page) == [11, 13])
        #expect(r.visits[0].start == 120 && r.visits[0].end == 300)
        #expect(r.visits[0].pageLabel == "p. 12")
        #expect(r.visits[0].timeRange == "2:00 to 5:00")
    }

    @Test func returningToTheSamePageRightAwayIsOneVisit() {
        var r = PageVisitRecorder()
        r.show(page(4), at: 0)
        r.show(page(5), at: 60)
        r.show(page(4), at: 61)        // flipped forward and straight back
        r.close(at: 90)
        #expect(r.visits.count == 1)
        #expect(r.visits[0].start == 0 && r.visits[0].end == 90)
    }

    @Test func openVisitCountsForCaptionsSaidNow() {
        var r = PageVisitRecorder()
        r.show(page(2), at: 10)
        #expect(r.visits.isEmpty)
        #expect(PageLinks.visit(at: 25, in: r.current(at: 30))?.page == 2)
        #expect(PageLinks.visit(at: 35, in: r.current(at: 30)) == nil)
    }

    @Test func pagesFindTheSessionsThatShowedThem() {
        var session = Note(title: "Lecture 11", body: "")
        session.pageVisits = [PageVisit(noteID: note, attachmentID: pdf, page: 11, start: 122, end: 671)]
        let store = NoteStore(fileURL: nil, seed: [session])
        #expect(store.sessions(showing: pdf, page: 11).map(\.session.id) == [session.id])
        #expect(store.sessions(showing: pdf, page: 12).isEmpty)
    }

    @Test func visitsSurviveSavingAndOldNotesStillLoad() throws {
        var session = Note(title: "Lecture 11", body: "")
        session.pageVisits = [PageVisit(noteID: note, attachmentID: pdf, page: 3, start: 1, end: 9)]
        let decoded = try JSONDecoder().decode(Note.self, from: JSONEncoder().encode(session))
        #expect(decoded.pageVisits == session.pageVisits)
        var old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(session)) as! [String: Any]
        old["pageVisits"] = nil
        let legacy = try JSONDecoder().decode(Note.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(legacy.pageVisits.isEmpty)
    }
}
