//  ReadingNotesPane.swift
//  Right pane of the reader (RD1): the note this PDF belongs to, editable right here, like a live session's notes:
//  an H1 title line, then the body. Coding a highlight puts its quote here at the caret; one click on a coded
//  quote's words goes back to its highlight. The notes are the list of annotations.

import SwiftUI
import CaptionNotesUI

struct ReadingNotesPane: View {
    @Bindable var model: ReaderModel
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.readerSettings) private var reader
    @Environment(\.typography) private var typography
    @State private var titleFocus = 0

    var body: some View {
        let note = store.note(model.noteID)
        VStack(alignment: .leading, spacing: 0) {
            if let note {
                NoteTitleLine(title: note.title, onChange: { t in store.update(model.noteID) { $0.title = t } },
                              focusToken: titleFocus) {
                    model.notesSelection = NSRange(location: 0, length: 0)
                    model.notesFocus += 1
                }
                NoteTextView(
                    text: note.body,
                    selection: $model.notesSelection,
                    focusToken: model.notesFocus,
                    style: NoteTextStyle(typography: typography, tagColors: store.tagColors, fontSize: 15),
                    tagColor: { store.color(for: $0) },
                    quoteColor: { store.note(model.noteID)?.highlightColor(forQuote: $0) },
                    onChange: { text in store.update(model.noteID) { $0.body = text } },
                    // The notes list the codes: one click on a coded quote's words goes to its highlight.
                    liveQuoteClicks: 1,
                    onLiveQuote: { model.jump(toQuote: $0) },
                    // Released on a card: its highlight is shown on the page, and a small menu changes its code or removes it.
                    onQuoteCard: { click in
                        if let link = click.link { model.jump(toQuote: link) }
                        model.menuID = nil
                        model.cardMenu = ReaderModel.CardMenu(range: click.range, link: click.link, rect: click.rect)
                    },
                    onExitTop: { titleFocus += 1 }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay { cardMenu(body: note.body) }
                .padding(.top, CNSpace.s2)
                .overlay(alignment: .topLeading) {
                    if note.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("Type notes here. Select words on the page and pick a code to quote them.")
                            .font(.system(size: 15, design: .rounded))
                            .foregroundStyle(CNColor.textTertiary)
                            .padding(.top, CNSpace.s2 + NoteTextView.textOrigin.y).padding(.leading, NoteTextView.textOrigin.x)
                            .allowsHitTesting(false)
                    }
                }
            }
        }
        .padding(.horizontal, CNSpace.s4)
        .padding(.top, CNSpace.s4)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(CNColor.bgSurface)
        // Typing, moving the caret or picking something on the page closes it.
        .onChange(of: model.notesSelection) { model.cardMenu = nil }
        .onChange(of: note?.body) { model.cardMenu = nil }
        .onChange(of: model.menuID) { if model.menuID != nil { model.cardMenu = nil } }
        .onKeyPress(.escape) {
            guard model.cardMenu != nil else { return .ignored }
            model.cardMenu = nil
            return .handled
        }
    }

    @ViewBuilder private func cardMenu(body: String) -> some View {
        GeometryReader { geo in
            if let menu = model.cardMenu, NSMaxRange(menu.range) <= (body as NSString).length {
                let below = menu.rect.maxY + 56 < geo.size.height
                let annotation = model.annotation(forQuoteLink: menu.link)
                AnnotationMenu(codes: model.codebooks.selected.codes,
                               current: annotation.map(model.codeTag) ?? LiveQuote.tag(ofCard: menu.range, in: body) ?? "",
                               onCode: { model.recodeCard(menu, to: $0) },
                               onRemove: { model.removeCard(menu) })
                    .position(x: min(max(menu.rect.midX, 200), max(geo.size.width - 200, 200)),
                              y: below ? menu.rect.maxY + 30 : max(menu.rect.minY - 30, 28))
                    .transition(.opacity)
            }
        }
    }
}
