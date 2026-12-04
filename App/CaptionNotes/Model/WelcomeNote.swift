//  WelcomeNote.swift
//  What a new library starts with: six notes that show you around Garden (WelcomeNotes/*.md in the app).
//  "Welcome to Garden" is on top and links into the others. Each has a fixed id, so they're one set of notes
//  once libraries sync. Delete any of them whenever you like.

import Foundation

enum WelcomeNote {
    /// "Welcome to Garden": the same on every device.
    static let id = UUID(uuidString: "6A7D0E52-3C1B-4B52-9C55-0F4B6B1E7A01")!

    /// In the order they're listed, top first. The ids never change.
    static let files: [(name: String, id: UUID)] = [
        ("Welcome to Garden", id),
        ("Get started with Garden", UUID(uuidString: "6A7D0E52-3C1B-4B52-9C55-0F4B6B1E7A02")!),
        ("Live captions in Garden", UUID(uuidString: "6A7D0E52-3C1B-4B52-9C55-0F4B6B1E7A03")!),
        ("Read PDFs in Garden", UUID(uuidString: "6A7D0E52-3C1B-4B52-9C55-0F4B6B1E7A04")!),
        ("Organize and find in Garden", UUID(uuidString: "6A7D0E52-3C1B-4B52-9C55-0F4B6B1E7A05")!),
        ("Work faster with Garden", UUID(uuidString: "6A7D0E52-3C1B-4B52-9C55-0F4B6B1E7A06")!),
    ]

    static func notes(bundle: Bundle = .main, now: Date = .now) -> [Note] {
        let notes = files.enumerated().compactMap { i, file -> Note? in
            guard let url = bundle.url(forResource: file.name, withExtension: "md"),
                  let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            let (title, body) = split(text, fallback: file.name)
            // A second apart, so lists sorted by date keep this order.
            let date = now.addingTimeInterval(-Double(i))
            return Note(id: file.id, title: title, body: NoteImport.clean(body), created: date, modified: date)
        }
        return notes.isEmpty ? [fallback(now: now)] : notes
    }

    /// The first "# " line is the title; the rest is the note.
    static func split(_ text: String, fallback: String) -> (title: String, body: String) {
        var lines = text.components(separatedBy: "\n")
        guard let i = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }),
              lines[i].hasPrefix("# ") else { return (fallback, text) }
        let title = String(lines[i].dropFirst(2)).trimmingCharacters(in: .whitespaces)
        lines.removeSubrange(...i)
        return (title, lines.joined(separator: "\n"))
    }

    /// Only if the app's copies can't be read.
    private static func fallback(now: Date) -> Note {
        Note(id: id, title: "Welcome to Garden", body: """
        Garden is a quiet place for your notes, readings and live captions. Delete this note whenever you like.

        ## Write
        Start a note with the pencil button. The bar at the bottom adds headings, checklists, tables, images and PDFs.

        ## Tag
        Type # and a word anywhere to file a note. Use / to put one tag inside another, like class/biology.

        ## Caption
        Press the microphone to start a live session. Garden shows what’s being said, and you can mark moments as they happen.
        """, created: now, modified: now)
    }
}
