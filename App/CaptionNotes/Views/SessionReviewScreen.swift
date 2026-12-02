//  SessionReviewScreen.swift
//  Reviewing a saved live session, like reading a PDF with its notes:
//  marks sidebar (left) · transcript with the recording (middle) · the session's notes (right).
//  The line being played is highlighted and followed; find with ⌘F (Return / ⇧Return); fix misheard words in place.

import SwiftUI
import CaptionNotesUI

struct SessionReviewScreen: View {
    let noteID: Note.ID
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.readerSettings) private var reader
    @Environment(\.typography) private var typography
    @State private var annotator: CaptionAnnotator
    @State private var player = RecordingPlayer()
    @State private var showsMarks = true
    @State private var showsNotes = true
    @State private var captionSize: CGFloat = 20
    @State private var query = ""
    @State private var hitIndex = 0
    @State private var finding = false
    @State private var followPlayback = true
    @State private var selection = NSRange(location: 0, length: 0)
    /// A coded live quote double-clicked in the notes: offer to show its caption.
    @State private var liveQuoteJump: LiveQuoteJump?
    @State private var notesFocus = 0
    @State private var titleFocus = 0
    @FocusState private var findFocused: Bool

    init(noteID: Note.ID) {
        self.noteID = noteID
        _annotator = State(initialValue: CaptionAnnotator(noteID: noteID))
    }

    var body: some View {
        if let note = store.note(noteID) {
            let hits = TranscriptFind.hits(query, in: note.transcript)
            VStack(spacing: 0) {
                topBar(note, hits: hits)
                Rectangle().fill(CNColor.borderDefault).frame(height: 1)
                GeometryReader { geo in
                    let wide = geo.size.width >= 900
                    HStack(spacing: 0) {
                        if showsMarks, geo.size.width >= 700 {
                            CaptionMarksSidebar(note: note, annotator: annotator, onPlay: note.recording == nil ? nil : { player.seek($0, play: true) })
                                .frame(width: 280)
                            Rectangle().fill(CNColor.borderDefault).frame(width: 1)
                        }
                        transcript(note, hits: hits)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(CNColor.bgSurface)
                        if showsNotes, wide {
                            Rectangle().fill(CNColor.borderDefault).frame(width: 1)
                            notes(note).frame(width: max(320, geo.size.width * 0.32))
                        }
                    }
                }
            }
            .background(CNColor.bgCanvas)
            .onAppear {
                annotator.store = store
                annotator.router = router
                // Opened from a PDF page's "said at the same time": show the line said then.
                if let t = router.reviewStartTime {
                    router.reviewStartTime = nil
                    if let line = note.transcript.last(where: { $0.start <= t + 0.5 }) ?? note.transcript.first {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            annotator.select(line.id)
                            annotator.scroll(to: line.id)
                        }
                    }
                }
            }
            .onDisappear { player.stop() }
        }
    }

    // MARK: Top bar

    private func topBar(_ note: Note, hits: [TranscriptFind.Hit]) -> some View {
        VStack(spacing: CNSpace.s2) {
            HStack(spacing: CNSpace.s3) {
                Button { router.reviewingSessionID = nil } label: {
                    Label("Done", systemImage: "chevron.left").cnTextStyle(.labelSmall)
                }
                .buttonStyle(.plain).foregroundStyle(CNColor.accentText)
                VStack(alignment: .leading, spacing: 0) {
                    Text(note.displayTitle).cnTextStyle(.bodyEmphasis).foregroundStyle(CNColor.textPrimary).lineLimit(1)
                    Text("\(note.transcript.count) lines  \(note.captionMarks.count) marks")
                        .cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
                }
                Spacer()
                findField(hits)
                Menu {
                    Picker("Caption size", selection: $captionSize) {
                        Text("Small").tag(CGFloat(16)); Text("Medium").tag(CGFloat(20))
                        Text("Large").tag(CGFloat(26)); Text("Extra large").tag(CGFloat(32))
                    }
                    .pickerStyle(.inline)
                } label: { Text("Aa").cnTextStyle(.labelSmall) }
                .menuStyle(.button).fixedSize()
                .accessibilityLabel("Caption size")
                Toggle(isOn: $showsMarks) { Label("Marks", systemImage: "sidebar.left") }
                    .toggleStyle(.button).keyboardShortcut("m", modifiers: [.command, .shift])
                Toggle(isOn: $showsNotes) { Label("Notes", systemImage: "sidebar.right") }
                    .toggleStyle(.button).keyboardShortcut("n", modifiers: [.command, .option])
            }
            if let recording = note.recording {
                RecordingCard(recording: recording, player: player)
            }
        }
        .padding(.horizontal, CNSpace.s4).padding(.vertical, CNSpace.s2)
        .background(CNColor.bgSurface)
    }

    private func findField(_ hits: [TranscriptFind.Hit]) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(CNColor.textTertiary)
            TextField("Find in transcript", text: $query)
                .textFieldStyle(.plain).frame(width: 180)
                .focused($findFocused)
                .onSubmit { step(hits, by: 1) }
                .onChange(of: query) { hitIndex = 0; if let h = hits.first { annotator.scroll(to: h.lineID) } }
            if !query.isEmpty {
                Text(hits.isEmpty ? "0" : "\(hitIndex + 1)/\(hits.count)").cnTextStyle(.footnote).monospacedDigit()
                    .foregroundStyle(CNColor.textSecondary)
                Button { step(hits, by: -1) } label: { Image(systemName: "chevron.up") }.buttonStyle(.plain)
                    .keyboardShortcut(.return, modifiers: .shift).accessibilityLabel("Previous match")
                Button { step(hits, by: 1) } label: { Image(systemName: "chevron.down") }.buttonStyle(.plain)
                    .accessibilityLabel("Next match")
            }
            Button("") { findFocused = true }.keyboardShortcut("f", modifiers: .command).frame(width: 0).opacity(0)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, CNSpace.s2).frame(height: 32)
        .background(RoundedRectangle(cornerRadius: CNRadius.md).fill(CNColor.bgSubtle))
    }

    private func step(_ hits: [TranscriptFind.Hit], by delta: Int) {
        guard !hits.isEmpty else { return }
        hitIndex = (hitIndex + delta + hits.count) % hits.count
        annotator.scroll(to: hits[hitIndex].lineID)
    }

    // MARK: Transcript

    private func playingLine(_ note: Note) -> UUID? {
        guard note.recording != nil, player.isPlaying || player.current > 0 else { return nil }
        return note.transcript.last { $0.start <= player.current + 0.05 }?.id
    }

    private func transcript(_ note: Note, hits: [TranscriptFind.Hit]) -> some View {
        let playing = playingLine(note)
        return ScrollViewReader { proxy in
            ScrollView {
                CaptionTranscriptView(
                    note: note, annotator: annotator, captionSize: captionSize,
                    pageVisits: note.pageVisits,
                    onOpenPage: { visit in router.openPDF(visit.attachmentID, in: visit.noteID, page: visit.page) },
                    playingLineID: playing, hits: hits,
                    currentHit: hits.indices.contains(hitIndex) ? hits[hitIndex] : nil,
                    editable: true,
                    onPlay: note.recording == nil ? nil : { t in followPlayback = true; player.seek(t, play: true) },
                    emptyText: "This session has no captions.")
                    .padding(CNSpace.s6)
            }
            .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in followPlayback = false })
            .onChange(of: playing) { _, id in
                guard let id, followPlayback, player.isPlaying, annotator.selectedLineID == nil else { return }
                withAnimation(CNMotion.standard()) { proxy.scrollTo(id, anchor: .center) }
            }
            .onChange(of: annotator.scrollTarget?.token) {
                guard let id = annotator.scrollTarget?.id else { return }
                withAnimation(CNMotion.standard()) { proxy.scrollTo(id, anchor: .center) }
            }
            .overlay(alignment: .bottom) {
                if player.isPlaying, !followPlayback, let playing {
                    Button {
                        followPlayback = true
                        withAnimation(CNMotion.standard()) { proxy.scrollTo(playing, anchor: .center) }
                    } label: {
                        Label("Follow playback", systemImage: "waveform")
                            .cnTextStyle(.labelSmall).foregroundStyle(CNColor.textOnAccent)
                            .padding(.horizontal, CNSpace.s4).frame(minHeight: 36)
                            .background(Capsule().fill(CNColor.accentDefault))
                    }
                    .buttonStyle(.plain).padding(.bottom, CNSpace.s3)
                }
            }
            .accessibilityLabel("Transcript")
        }
    }

    // MARK: Notes

    private func notes(_ note: Note) -> some View {
        VStack(alignment: .leading, spacing: CNSpace.s2) {
            NoteTitleLine(title: note.title, onChange: { t in store.update(noteID) { $0.title = t } },
                          focusToken: titleFocus) {
                selection = NSRange(location: 0, length: 0)
                notesFocus += 1
            }
            NoteTextView(
                text: note.body,
                selection: $selection,
                focusToken: notesFocus,
                style: NoteTextStyle(typography: typography, tagColors: store.tagColors),
                tagColor: { store.color(for: $0) },
                onChange: { text in store.update(noteID) { $0.body = text } },
                onLiveQuote: { link in liveQuoteJump = LiveQuoteJump(link: link, in: note.transcript) },
                onExitTop: { titleFocus += 1 }
            )
            .liveQuoteJump($liveQuoteJump, actionTitle: { "Go to \($0.line.stamp) in the captions" }) { line in
                annotator.scroll(to: line.id)
            }
        }
        .padding(CNSpace.s4)
        .background(CNColor.bgCanvas)
    }
}
