//  MockLibrary.swift
//  DEBUG only: `-CNMockData <path>` loads a mock library for screen recordings
//  (CaptionNotesUI/MockData/garden-mock-library.json). It's kept in memory, so the real library is never touched.
//  `-CNMockLive` then opens the mock's live session, with its captions arriving word by word.

#if DEBUG
import Foundation
import CaptionNotesUI

struct MockLibrary: Decodable {
    struct LiveSession: Decodable {
        var title: String
        var tags: String
        var captions: [String]
    }

    struct MockLine: Decodable { var t: TimeInterval; var text: String }

    struct MockMark: Decodable {
        var line: Int
        var kind: CaptionMark.Kind
        var color: String
        var range: [Int]?
        var comment: String?
        var tags: [String]?
    }

    struct MockNote: Decodable {
        var title: String
        var body: String
        var kind: String?
        var minutes: Int?
        var highlights: Int?
        var count: Int?
        var space: String?
        var samplePDF: Bool?
        var synthesisOf: String?
        var createdMinutesAgo: Double?
        var createdDaysAgo: Double?
        var modifiedMinutesAgo: Double?
        var modifiedDaysAgo: Double?
        var transcript: [MockLine]?
        var marks: [MockMark]?
    }

    var tagColors: [String: TagColor]
    var liveSession: LiveSession?
    var notes: [MockNote]

    /// The mock loaded for this launch, if any.
    @MainActor static var current: MockLibrary?

    @MainActor static func store(arguments: [String]) -> NoteStore? {
        guard let i = arguments.firstIndex(of: "-CNMockData"), i + 1 < arguments.count else { return nil }
        let url = URL(fileURLWithPath: arguments[i + 1])
        do {
            let mock = try JSONDecoder().decode(MockLibrary.self, from: Data(contentsOf: url))
            current = mock
            let store = NoteStore(fileURL: nil, seed: mock.makeNotes())
            for (tag, color) in mock.tagColors { store.setColor(color, for: tag) }
            return store
        } catch {
            print("CNMockData: couldn't load \(url.path): \(error)")
            return nil
        }
    }

    func makeNotes(now: Date = .now) -> [Note] {
        func ago(_ minutes: Double?, _ days: Double?) -> Date? {
            guard minutes != nil || days != nil else { return nil }
            return now.addingTimeInterval(-((minutes ?? 0) * 60 + (days ?? 0) * 86_400))
        }
        return notes.map { m in
            let kind: Note.Kind = switch m.kind {
            case "liveSession": .liveSession(minutes: m.minutes ?? 30)
            case "pdf": .pdf(highlights: m.highlights ?? 0)
            case "image": .image(count: m.count ?? 1)
            default: .note
            }
            let modified = ago(m.modifiedMinutesAgo, m.modifiedDaysAgo) ?? now
            var note = Note(title: m.title, body: m.body, kind: kind, space: m.space,
                            attachments: m.samplePDF == true ? [SamplePDF.attachment()].compactMap { $0 } : [],
                            created: ago(m.createdMinutesAgo, m.createdDaysAgo) ?? modified, modified: modified)
            note.synthesisOf = m.synthesisOf
            if m.samplePDF == true {
                for j in note.attachments.indices { note.attachments[j].annotations = SamplePDF.annotations }
            }
            note.transcript = (m.transcript ?? []).map { CaptionLine(start: $0.t, text: $0.text) }
            note.captionMarks = (m.marks ?? []).compactMap { mark in
                guard note.transcript.indices.contains(mark.line) else { return nil }
                let line = note.transcript[mark.line]
                let range = mark.range.flatMap { $0.count == 2 ? CaptionMark.CharRange(location: $0[0], length: $0[1]) : nil }
                return CaptionMark(kind: mark.kind, lineID: line.id, time: line.start, range: range,
                                   color: HighlightColor(rawValue: mark.color) ?? .yellow,
                                   comment: mark.comment ?? "", tags: mark.tags)
            }
            return note
        }
    }
}
#endif
