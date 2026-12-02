//  UntaggedView.swift
//  B3 Untagged inbox: info banner, then each note that has no tag yet. Tags are added in the note itself.

import SwiftUI
import CaptionNotesUI

struct UntaggedView: View {
    @Environment(NoteStore.self) private var store
    @AppStorage("untagged.hideTips") private var hideTips = false

    var body: some View {
        let notes = store.notes(in: .untagged)
        ScrollView {
            ReadingColumn {
                VStack(alignment: .leading, spacing: CNSpace.s3) {
                    Text("Untagged").cnTextStyle(.h1).foregroundStyle(CNColor.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    if !hideTips && !notes.isEmpty {
                        Banner(.info,
                               title: notes.count == 1 ? "1 note needs a tag" : "\(notes.count) notes need a tag",
                               message: "Open a note and type a #tag anywhere in it to file it. Nothing is lost if you leave them here.",
                               actionTitle: "Hide tips") { hideTips = true }
                    }
                    if notes.isEmpty {
                        Banner(.success, title: "Everything is filed", message: "Every note has at least one tag.")
                    }
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(notes) { note in
                            UntaggedRow(note: note)
                            if note.id != notes.last?.id {
                                Rectangle().fill(CNColor.borderDefault).frame(height: 1)
                            }
                        }
                    }
                }
                .padding(.top, Layout.columnTop)
                .padding(.bottom, CNSpace.s12)
                .cnAnimation(CNMotion.emphasized(0.22), value: notes.map(\.id))
                .cnAnimation(CNMotion.emphasized(0.22), value: hideTips)
            }
        }
    }
}

private struct UntaggedRow: View {
    let note: Note
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: CNSpace.s2) {
            Button { router.open(note.id, store: store) } label: {
                VStack(alignment: .leading, spacing: CNSpace.s1) {
                    Text(note.displayTitle).cnTextStyle(.bodyEmphasis).foregroundStyle(CNColor.textPrimary)
                    if !note.snippet.isEmpty {
                        Text(note.snippet).cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary).lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, CNSpace.s1)
        .padding(.vertical, CNSpace.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .transition(.opacity)
    }
}
