//  SampleData.swift
//  First-run content, taken from the Figma example notes (pages 14 and O5 "Start with examples").

import Foundation

enum SampleData {
    static func notes(now: Date = .now) -> [Note] {
        func ago(minutes: Double = 0, days: Double = 0) -> Date { now.addingTimeInterval(-(minutes * 60 + days * 86_400)) }
        return [
            Note(title: "Questions for office hours",
                 body: "Do plant cells need both organelles? Why does fermentation yield less?\n\n- [ ] Ask about the ATP yield table\n\n#question",
                 created: ago(minutes: 30), modified: ago(minutes: 12)),
            Note(title: "Lecture 9: Cell energy",
                 body: "3 caption clips  1 summary  4 highlights\n\nThe mitochondria make most of the cell’s usable energy.\n\n#class/bio #exam",
                 kind: .liveSession(minutes: 42), created: ago(minutes: 90), modified: ago(minutes: 60)),
            Note(title: SamplePDF.noteTitle,
                 body: "Linked to Lecture 9 at 14:02\n\n#class/bio",
                 kind: .pdf(highlights: 12), attachments: [SamplePDF.attachment()].compactMap { $0 },
                 created: ago(days: 1), modified: ago(minutes: 80)),
            Note(title: "Whiteboard, Nov 12",
                 body: "Electron transport chain sketch",
                 kind: .image(count: 2), created: ago(days: 3), modified: ago(days: 3)),
            Note(title: "Chapter 2 outline",
                 body: """
                 #thesis/ch2

                 ## Argument
                 Access is a practice, not a feature. Captions change who can take part in a seminar, not only what they can hear.

                 ### Sources
                 - Hall (2019), Ch. 3
                 - Kim & Patel (2022)
                 """,
                 created: ago(days: 2), modified: ago(days: 1)),
            Note(title: "Seminar thoughts",
                 body: "Positionality in interview methods, and how it shapes the Leaf studies chapter of the thesis.",
                 created: ago(days: 4), modified: ago(days: 4)),
            Note(title: "Call with Jensen",
                 body: "Shared drive for the poster, deadline Dec 1. Lab meeting moved to Thursday.",
                 created: ago(days: 5), modified: ago(days: 5)),
            Note(title: "Midterm study plan",
                 body: "Review glycolysis first, then compare with Lecture 9: Mitochondria.\n\n- [ ] Flashcards for the Krebs cycle\n- [ ] Practice exam, section B\n\n#exam #question",
                 space: "Midterm plan", created: ago(days: 6), modified: ago(days: 2)),
            Note(title: "Study group agenda",
                 body: "Split the reading for Ch. 8. Jensen takes photosynthesis.\n\n#class/bio",
                 space: "Bio study group", created: ago(days: 7), modified: ago(days: 6)),
            Note(title: "Lit review: captioning in seminars",
                 body: "Three themes so far: timing, speaker labels, trust in corrections.\n\n#thesis",
                 created: ago(days: 9), modified: ago(days: 8)),
        ]
    }

    /// People in the sample shared spaces (Figma S7).
    static let sharing: [String: SpaceSharing] = [
        "Bio study group": SpaceSharing(people: [
            SharedPerson(name: SpaceSharing.ownerName, role: .owner),
            SharedPerson(name: "Jensen", role: .canEdit),
            SharedPerson(name: "Dr. Kim", role: .viewOnly),
            SharedPerson(name: "alex@example.com", role: .invited),
        ]),
        "Midterm plan": SpaceSharing(people: [
            SharedPerson(name: SpaceSharing.ownerName, role: .owner),
            SharedPerson(name: "Jensen", role: .canEdit),
        ]),
    ]
}
