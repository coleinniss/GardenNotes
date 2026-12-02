//  BacklinksView.swift
//  "Linked from 3 notes" under a note's date. Tapping it lists the notes that link to or quote this one,
//  each with the line that does; tapping a line opens that note scrolled to it.

import SwiftUI
import CaptionNotesUI

struct BacklinksButton: View {
    let noteID: Note.ID
    let backlinks: [Backlink]
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router
    @State private var showsList = false

    private var noteCount: Int { Set(backlinks.map(\.noteID)).count }

    var body: some View {
        Button { showsList = true } label: {
            Label("Linked from \(noteCount) note\(noteCount == 1 ? "" : "s")", systemImage: "arrow.turn.up.left")
                .cnTextStyle(.footnote).foregroundStyle(CNColor.accentDefault)
                .frame(minHeight: CNSpace.minTarget, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Lists the notes that link to this one")
        .popover(isPresented: $showsList, arrowEdge: .top) {
            list.presentationCompactAdaptation(.popover)
        }
        #if DEBUG
        // `-CNBacklinks` opens the list (the simulator can't be tapped from scripts).
        .onAppear {
            if ProcessInfo.processInfo.arguments.contains("-CNBacklinks") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { showsList = true }
            }
        }
        #endif
    }

    private var groups: [(note: Note, links: [Backlink])] {
        var order: [Note.ID] = []
        var byNote: [Note.ID: [Backlink]] = [:]
        for b in backlinks {
            if byNote[b.noteID] == nil { order.append(b.noteID) }
            byNote[b.noteID, default: []].append(b)
        }
        return order.compactMap { id in store.note(id).map { ($0, byNote[id] ?? []) } }
    }

    /// Fits its rows when they're few, scrolls when they're many.
    private var list: some View {
        ViewThatFits(in: .vertical) {
            listContent
            ScrollView { listContent }.frame(height: 420)
        }
        .frame(width: 340)
    }

    private var listContent: some View {
        VStack(alignment: .leading, spacing: CNSpace.s4) {
            Text("Linked from").cnTextStyle(.meta).foregroundStyle(CNColor.textTertiary)
            ForEach(groups, id: \.note.id) { group in
                VStack(alignment: .leading, spacing: CNSpace.s1) {
                    Text(group.note.displayTitle).cnTextStyle(.bodyEmphasis).foregroundStyle(CNColor.textPrimary).lineLimit(1)
                    ForEach(group.links) { link in row(link) }
                }
            }
        }
        .padding(CNSpace.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ link: Backlink) -> some View {
        Button {
            showsList = false
            router.open(link.noteID, store: store, revealing: link.range)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: CNSpace.s2) {
                Image(systemName: link.kind == .quote ? "text.quote" : "link")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(CNColor.textTertiary)
                    .frame(width: 16)
                Text(link.context.isEmpty ? "Link" : link.context)
                    .cnTextStyle(.callout).foregroundStyle(CNColor.textSecondary)
                    .lineLimit(3).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(link.kind == .quote ? "Quoted" : "Linked") in \(store.note(link.noteID)?.displayTitle ?? "note"): \(link.context)")
        .accessibilityHint("Opens that note at this line")
    }
}
