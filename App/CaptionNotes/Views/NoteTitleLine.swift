//  NoteTitleLine.swift
//  The H1 title line above a session's notes (live and review), like a note page's title: it reads as the
//  notes' first line. Return (even with nothing typed) moves down into the body text; ↑ or Delete at the
//  start of the body comes back up (see NoteTextView.onExitTop).

import SwiftUI
import CaptionNotesUI

struct NoteTitleLine: View {
    let title: String
    let onChange: (String) -> Void
    /// Bump to put the caret in the title.
    let focusToken: Int
    /// Return: move on to the body text.
    let onReturn: () -> Void
    @Environment(\.typography) private var typography
    @FocusState private var focused: Bool

    var body: some View {
        #if os(iOS)
        TitleTextView(text: title, onChange: onChange, focusToken: focusToken, undoManager: nil,
                      design: typography.headingFont, onReturn: onReturn)
            .fixedSize(horizontal: false, vertical: true)
        #else
        TextField("Title", text: Binding(get: { title }, set: { value in
            // A line break (pasted) ends the title: keep the first line.
            onChange(value.components(separatedBy: .newlines).first ?? value)
        }), axis: .vertical)
            .textFieldStyle(.plain)
            .cnTextStyle(.h1)
            .fontDesign(typography.headingFont.design)
            .foregroundStyle(CNColor.textPrimary)
            .focused($focused)
            .onSubmit { focused = false; onReturn() }
            .onChange(of: focusToken) { focused = true }
            .padding(.leading, 9)
            .accessibilityLabel("Title")
        #endif
    }
}
