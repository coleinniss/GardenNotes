//  PassageList.swift
//  "Tagged parts" on a tag's page: instead of whole notes, only the parts where the tag was typed (the paragraph,
//  heading section, list item or table row around an inline #tag), grouped under their note. A button by the
//  tag's title turns it on and off. Clicking a part opens its note scrolled to it, highlighted for a moment.
//  (In code these are `Passage`s.)

import SwiftUI
import CaptionNotesUI

/// The button beside a tag's title: show only the tagged parts of notes, or whole notes.
struct TaggedPartsButton: View {
    @Binding var isOn: Bool
    let tag: String

    var body: some View {
        Button { isOn.toggle() } label: {
            Label("Tagged parts", systemImage: "text.quote")
                .cnTextStyle(.labelSmall)
                .lineLimit(1).fixedSize()
                .foregroundStyle(isOn ? CNColor.accentText : CNColor.textSecondary)
                .padding(.horizontal, CNSpace.s3).frame(minHeight: 32)
                .background(RoundedRectangle(cornerRadius: CNRadius.sm, style: .continuous)
                    .fill(isOn ? CNColor.accentSubtle : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isOn ? "Show whole notes again" : "Show only the parts of notes where \(tag) was typed")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct TaggedPartsList: View {
    let groups: [(note: Note, passages: [Passage])]
    /// The tag being looked at. Parts filed under a tag nested inside it show which one ("bio/cells").
    let tag: String
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        // Laid out like the notes list: each note is a row (icon, title, time) with a line between rows, and
        // its tagged parts sit under the title as cards edged in their tag's color.
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(groups, id: \.note.id) { group in
                VStack(alignment: .leading, spacing: CNSpace.s3) {
                    Button { router.open(group.note.id, store: store) } label: {
                        NoteCell.titleRow(kind: group.note.cellModel().kind, title: group.note.displayTitle,
                                          time: Note.cellTime(group.note.modified))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Open \(group.note.displayTitle)")
                    ForEach(group.passages) { passage in
                        TaggedPartRow(passage: passage, note: group.note, tag: tag)
                    }
                    .padding(.leading, NoteCell.titleInset)
                }
                .padding(.horizontal, CNSpace.s1)
                .padding(.vertical, CNSpace.s5)
                if group.note.id != groups.last?.note.id {
                    Rectangle().fill(CNColor.borderDefault).frame(height: 1)
                }
            }
        }
    }
}

private struct TaggedPartRow: View {
    let passage: Passage
    let note: Note
    let tag: String
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        openButton
            .contextMenu {
                Button("Open Note", systemImage: "doc.text") { router.open(note.id, store: store) }
            }
    }

    private var openButton: some View {
        // Not a Button: links inside a button's text can't be clicked.
        Group {
            VStack(alignment: .leading, spacing: CNSpace.s2) {
                Text(card)
                    .cnTextStyle(.body)
                    .foregroundStyle(passage.scope == .note ? CNColor.textSecondary : CNColor.textPrimary)
                    .lineLimit(14)
                    .multilineTextAlignment(.leading)
                if !nested.isEmpty {
                    FlowRow(spacing: CNSpace.s1) {
                        ForEach(nested, id: \.self) { t in
                            if let color = store.color(for: t)?.color {
                                MiniTag(t, fill: color.opacity(0.16), foreground: CNColor.textPrimary)
                            } else {
                                MiniTag(t)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, CNSpace.s4)
            .padding(.trailing, CNSpace.s3)
            .padding(.vertical, CNSpace.s3)
            // A card like a coded quote in the notes: white, outlined and barred in the tag's color.
            .background(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous).fill(CNColor.bgSurface))
            .overlay {
                RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous)
                    .strokeBorder(accent.opacity(0.45), lineWidth: 1)
            }
            .overlay(alignment: .leading) {
                UnevenRoundedRectangle(topLeadingRadius: CNRadius.md, bottomLeadingRadius: CNRadius.md, style: .continuous)
                    .fill(accent).frame(width: 4)
            }
            .contentShape(Rectangle())
        }
        .onTapGesture { open() }
        .opensNoteLinks(from: note.id)
        .pointingHand()
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
        .accessibilityHint(passage.scope == .note ? "Opens \(note.displayTitle)" : "Opens \(note.displayTitle) at this part")
    }

    private func open() {
        if passage.scope == .note { router.open(note.id, store: store) }
        else { router.open(note.id, store: store, revealing: passage.range) }
    }

    /// The part's words, with its bold and italics; a heading reads bold. Note links read as their titles.
    private var card: AttributedString {
        passage.scope == .note ? LinkedText.attributed(text) : LinkedText.attributed(passage.cardMarkdown, markdown: true)
    }

    private var text: String {
        guard passage.scope == .note else { return passage.readableText }
        return note.snippet.isEmpty ? "Whole note" : "Whole note:  \(note.snippet)"
    }

    /// The part's tag color (or its parent's), else a quiet gray.
    private var accent: Color { store.color(for: passage.tags.first ?? tag)?.color ?? CNColor.borderStrong }

    /// The part's other tags (all but the one being viewed), so the card says what else it's filed under.
    private var nested: [String] {
        passage.tags.filter { $0.lowercased() != tag.lowercased() }
    }
}
