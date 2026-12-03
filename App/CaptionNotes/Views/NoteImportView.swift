//  NoteImportView.swift
//  The file picker and messages for Import Notes… (File menu and the Notes list).

import SwiftUI
import UniformTypeIdentifiers
import CaptionNotesUI

extension View {
    func noteImporter(isPresented: Binding<Bool>, store: NoteStore, router: Router) -> some View {
        // Any file can be picked: Bear's own types are unknown to the system unless Bear is installed.
        fileImporter(isPresented: isPresented, allowedContentTypes: [.item, .folder], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): router.importNotes(from: urls, store: store)
            case .failure(let error): router.showToast(Toast(.error, error.localizedDescription))
            }
        }
    }
}

extension Router {
    func importNotes(from urls: [URL], store: NoteStore) {
        Task {
            let read = await Task.detached(priority: .userInitiated) {
                Result { () throws -> [ImportedNote] in
                    let notes = NoteImport.notes(from: try NoteImport.sources(at: urls)) { try? NoteImages.save($0) }
                    guard !notes.isEmpty else { throw NoteImport.Failure.noNotes }
                    return notes
                }
            }.value
            switch read {
            case .failure(let error):
                showToast(Toast(.error, error.localizedDescription))
            case .success(let notes):
                let result = store.importNotes(notes)
                store.saveNow()
                let count = result.added.count + result.filled.count
                guard count > 0 else {
                    showToast(Toast(.neutral, "Already imported. Nothing new to add."))
                    return
                }
                let skipped = result.skipped > 0 ? ", \(result.skipped) already here" : ""
                showToast(Toast(.success, "Imported \(count) note\(count == 1 ? "" : "s")\(skipped)"))
                if count == 1, let id = result.added.first ?? result.filled.first { open(id, store: store) }
                else { go(to: .all) }
            }
        }
    }
}
