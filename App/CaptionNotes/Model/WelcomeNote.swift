//  WelcomeNote.swift
//  The only note in a new library: a short introduction to Garden.

import Foundation

enum WelcomeNote {
    /// The same on every device, so it's one note once libraries sync.
    static let id = UUID(uuidString: "6A7D0E52-3C1B-4B52-9C55-0F4B6B1E7A01")!

    static func notes() -> [Note] {
        [Note(id: id, title: "Welcome to Garden", body: """
        Garden is a quiet place for your notes, readings and live captions. This is the only note here. Delete it whenever you like.

        ## Write
        Start a note with the pencil button. The bar at the bottom adds headings, checklists, tables, images and PDFs.

        ## Tag
        Type # and a word anywhere to file a note. Use / to put one tag inside another, like class/biology.

        ## Link
        Type two square brackets and a note’s title to link to it. The other note then shows what links to it.

        ## Read
        Add a PDF to a note to highlight it, write on it and quote it.

        ## Caption
        Press the microphone to start a live session. Garden shows what’s being said, and you can mark moments as they happen.

        ## Bring in your notes
        Open All notes and press Import to add Markdown, text or Bear files.
        """)]
    }
}
