//  LiveSessionViews.swift
//  Figma 15 "Captions + annotations" (iPad + Mac):
//  C1 Start captions (sheet) → C2 Live: captions on the left, the session's note on the right → C6 Session saved.

import SwiftUI
import AVFoundation
import CaptionNotesUI
#if os(macOS)
import AppKit
#endif
#if os(iOS)
import UIKit
#endif

// MARK: - C1 Start captions

struct StartSessionView: View {
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var name = "Live session  " + Date.now.formatted(.dateTime.month(.abbreviated).day())
    @State private var tags = ""
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: CNSpace.s3) {
            HStack {
                Button("Cancel") { dismiss() }
                    .buttonStyle(.plain).cnTextStyle(.labelButton).foregroundStyle(CNColor.accentDefault)
                    .frame(minHeight: CNSpace.minTarget)
                Spacer()
            }
            Text("Start captions").cnTextStyle(.h1).foregroundStyle(CNColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
            field("Session name", text: $name, prompt: "Bio 101  Lecture 10").focused($nameFocused)
            field("Tags", text: $tags, prompt: "#class/bio")
            micField
            HStack(alignment: .top, spacing: CNSpace.s3) {
                Image(systemName: "info.circle").foregroundStyle(CNColor.accentText).padding(.top, 2)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Captions work best close to the speaker").cnTextStyle(.bodyEmphasis).foregroundStyle(CNColor.accentText)
                    Text("Put this device near them, or connect a room mic. Captions appear on the left and your notes on the right. The captions and an audio recording are saved with the note.")
                        .cnTextStyle(.footnote).foregroundStyle(CNColor.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(CNSpace.s4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: CNRadius.lg).fill(CNColor.accentSubtle))
            .overlay(RoundedRectangle(cornerRadius: CNRadius.lg).strokeBorder(CNColor.borderFocus.opacity(0.4), lineWidth: 1))
            CNButton("Start captions", style: .primary, action: start)
            Spacer(minLength: 0)
        }
        .padding(CNSpace.s6)
        .frame(minWidth: 420, idealWidth: 480, minHeight: 440)
        .background(CNColor.bgCanvas)
        .onAppear { nameFocused = true }
    }

    private func field(_ label: String, text: Binding<String>, prompt: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
            TextField(prompt, text: text)
                .textFieldStyle(.plain).cnTextStyle(.callout)
                .padding(.horizontal, CNSpace.s3).frame(minHeight: CNSpace.minTarget)
                .background(RoundedRectangle(cornerRadius: CNRadius.md).fill(CNColor.bgSurface))
                .overlay(RoundedRectangle(cornerRadius: CNRadius.md).strokeBorder(CNColor.borderDefault))
                .onSubmit(start)
        }
    }

    /// Which mic will listen; switch here before starting (or later from the Voice button).
    private var micField: some View {
        let mics = Microphones.shared
        return VStack(alignment: .leading, spacing: 6) {
            Text("Microphone").cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
            Menu {
                Picker("Microphone", selection: Binding(get: { mics.chosenIsMissing ? nil : mics.chosenID },
                                                        set: { mics.choose($0) })) {
                    Text("System default" + (mics.systemDefault.map { " (\($0.name))" } ?? "")).tag(String?.none)
                    ForEach(mics.available) { mic in Text("\(mic.name)  \(mic.detail)").tag(Optional(mic.id)) }
                }
                .pickerStyle(.inline)
            } label: {
                HStack(spacing: CNSpace.s2) {
                    Image(systemName: mics.active?.symbol ?? "mic.slash").foregroundStyle(CNColor.textSecondary)
                    Text(mics.active?.name ?? "No microphone connected").cnTextStyle(.callout)
                        .foregroundStyle(CNColor.textPrimary).lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(CNColor.textTertiary)
                }
                .padding(.horizontal, CNSpace.s3).frame(minHeight: CNSpace.minTarget)
                .background(RoundedRectangle(cornerRadius: CNRadius.md).fill(CNColor.bgSurface))
                .overlay(RoundedRectangle(cornerRadius: CNRadius.md).strokeBorder(CNColor.borderDefault))
                .contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .accessibilityLabel("Microphone, \(mics.active?.name ?? "none")")
        }
        .onAppear { mics.refresh() }
    }

    private func start() {
        let tagText = tags.split(whereSeparator: { $0 == " " || $0 == "," })
            .map { $0.hasPrefix("#") ? String($0) : "#" + $0 }.joined(separator: " ")
        let id = router.startLiveSession(named: name, tags: tagText, in: store)
        dismiss()
        _ = id
    }
}

// MARK: - C2 Live: captions + notes

struct LiveSessionScreen: View {
    /// The redesign (Nov 29) starts from just two panels: captions with times, and the notes.
    /// The PDF pane, "What you missed", name alerts, the marks sidebar, quick marks and tap-to-annotate
    /// stay in the code behind this switch and come back one at a time.
    static let showsExtras = false

    let noteID: Note.ID
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.readerSettings) private var reader
    @Environment(\.typography) private var typography
    @State private var engine = CaptionEngine()
    /// The cursor in the notes: where coded quotes land (step 4). Starts at the top, where typing starts.
    @State private var selection = NSRange(location: 0, length: 0)
    /// Bumped to put the keyboard in the notes after a quote lands, so you can type under it.
    @State private var notesFocus = 0
    /// Bumped to put the caret in the notes' title line.
    @State private var titleFocus = 0
    /// Your codebooks and the one the code toolbar shows (step 5).
    @State private var codebooks = CodebookLibrary.load()
    @State private var showsCodebooks = false
    /// The notes panel: shown or hidden, and its share of the window's width (dragging the divider; saved).
    @State private var showsNotes = true
    @AppStorage("liveNotesFraction") private var notesFraction = 0.44
    /// While the divider is being dragged: the notes' share so far.
    @State private var dragFraction: Double?
    /// Dragging the notes narrower than this hides them.
    static let notesHideBelow = 0.25
    static let notesMaxFraction = 0.7
    @State private var captionSize: CGFloat = 22
    @State private var saved: SavedSummary?
    @State private var followLive = true
    #if os(macOS)
    @State private var awake: NSObjectProtocol?
    #endif
    @State private var recordingName: String?
    @State private var annotator: CaptionAnnotator
    @State private var showsMarks = false
    /// Lines that arrived while scrolled back (the "Jump to live" pill counts them).
    @State private var missed = 0
    /// C4 "What you missed".
    @State private var showsMissed = false
    @State private var missedWindow: MissedWindow = .oneMinute
    /// Session time the app was last left (another app, Home Screen), for "Since I left".
    @State private var leftAt: TimeInterval?
    @State private var appActive = true
    /// C5: the latest time a watched name was said.
    @State private var nameAlert: NameAlert?
    struct NameAlert: Equatable { var name: String; var lineID: UUID; var stamp: String }
    /// A PDF read beside the captions, and whether it or the notes show in the right pane.
    @State private var pdf: LivePDF?
    @State private var showsPDF = false
    @State private var pdfPage = 0
    @State private var pdfGoTo: (page: Int, token: Int)?
    @State private var pageRecorder = PageVisitRecorder()

    init(noteID: Note.ID) {
        self.noteID = noteID
        _annotator = State(initialValue: CaptionAnnotator(noteID: noteID))
    }

    struct SavedSummary: Equatable { var minutes: Int; var lines: Int; var clips: Int }

    var body: some View {
        if let note = store.note(noteID) {
            VStack(spacing: 0) {
                topBar(note)
                Rectangle().fill(CNColor.borderDefault).frame(height: 1)
                if let saved {
                    SessionSavedView(note: note, summary: saved)
                } else {
                    panes(note)
                }
            }
            .background(CNColor.bgCanvas)
            .sheet(isPresented: $showsCodebooks) { CodebookEditor(library: $codebooks) }
            .onChange(of: codebooks) { codebooks.save() }
            .task {
                annotator.store = store
                annotator.router = router
                if !Self.showsExtras { annotator.sendCoded = { mark, code in sendToNotes(mark, code) } }
                pageRecorder = PageVisitRecorder(visits: note.pageVisits)
                #if DEBUG
                // `-CNShowMissed <seconds>` opens "What you missed" after that long.
                let args = ProcessInfo.processInfo.arguments
                // `-CNLivePDF` reads the library's first PDF beside the captions.
                if args.contains("-CNLivePDF"), let first = store.allPDFs.first {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { choose(first) }
                }
                // `-CNQuickMark <n>` presses Question n times, a second apart.
                if let i = args.firstIndex(of: "-CNQuickMark"), i + 1 < args.count, let n = Int(args[i + 1]) {
                    for k in 0..<n {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 4 + Double(k) * 0.3) {
                            if let note = store.note(noteID) { markNow(.yellow, note: note) }
                        }
                    }
                }
                // `-CNShowCodebooks` opens the codebook editor.
                if args.contains("-CNShowCodebooks") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { showsCodebooks = true }
                }
                // `-CNChooseWords` selects the first caption and chooses two of its words.
                if args.contains("-CNChooseWords") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                        guard let line = store.note(noteID)?.transcript.first else { return }
                        annotator.select(line.id)
                        annotator.chooseWords(NSRange(location: 6, length: 9), in: line.text)
                    }
                    // `-CNCodeChosen` then codes it as Idea, as if its chip were clicked (step 4's quote to notes).
                    if args.contains("-CNCodeChosen") {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { annotator.applyCode(Codebook.sixColors.codes[2]) }
                    }
                }
                if let i = args.firstIndex(of: "-CNShowMissed"), i + 1 < args.count, let delay = Double(args[i + 1]) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { showsMissed = true }
                }
                #endif
                await begin()
            }
            .onDisappear {
                if saved == nil { finishSession() } // left without pressing Stop: keep the recording and length
                setIdleTimer(disabled: false)
            }
            #if os(macOS)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in appBecameActive(false) }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in appBecameActive(true) }
            #else
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in appBecameActive(false) }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in appBecameActive(true) }
            #endif
        }
    }

    // MARK: Top bar

    private func topBar(_ note: Note) -> some View {
        HStack(spacing: CNSpace.s3) {
            statusPill
            Text(note.displayTitle).cnTextStyle(.bodyEmphasis).foregroundStyle(CNColor.textPrimary).lineLimit(1)
            Spacer()
            if saved == nil {
                VoiceButton(engine: engine)
                if Self.showsExtras { pdfMenu }
                if Self.showsExtras { Button {
                    withAnimation(CNMotion.standard()) { showsMissed.toggle() }
                } label: {
                    Text("Missed?").cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText)
                        .padding(.horizontal, CNSpace.s3).frame(minHeight: 36)
                        .background(RoundedRectangle(cornerRadius: CNRadius.md).fill(showsMissed ? CNColor.accentSubtle : .clear))
                        .overlay(RoundedRectangle(cornerRadius: CNRadius.md).strokeBorder(CNColor.accentDefault, lineWidth: 1.5))
                }
                .buttonStyle(.plain)
                .keyboardShortcut("y", modifiers: [.command, .shift])
                .help("What did I miss? (⇧⌘Y)")
                .accessibilityLabel("What did I miss?") }
                barButton(showsNotes ? "Hide notes" : "Notes", symbol: "sidebar.right") {
                    withAnimation(CNMotion.standard()) { showsNotes.toggle() }
                }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .help(showsNotes ? "Hide the notes (⌥⌘N)" : "Show the notes (⌥⌘N)")
                if !Self.showsExtras {
                    // Which codebook the code toolbar shows, and the editor.
                    Menu {
                        Picker("Codebook", selection: $codebooks.selectedName) {
                            ForEach(codebooks.all) { Text($0.name).tag($0.name) }
                        }
                        .pickerStyle(.inline)
                        Divider()
                        Button("Edit codebooks…") { showsCodebooks = true }
                    } label: {
                        Label(codebooks.selected.name, systemImage: "book.closed")
                            .cnTextStyle(.labelSmall).foregroundStyle(CNColor.textPrimary)
                            .padding(.horizontal, CNSpace.s3).frame(height: 36)
                            .background(RoundedRectangle(cornerRadius: CNRadius.md).strokeBorder(CNColor.borderDefault))
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                    .help("Codebook for coding highlights")
                    .accessibilityLabel("Codebook: \(codebooks.selected.name)")
                }
                Menu {
                    Picker("Caption size", selection: $captionSize) {
                        Text("Small").tag(CGFloat(18)); Text("Medium").tag(CGFloat(22))
                        Text("Large").tag(CGFloat(28)); Text("Extra large").tag(CGFloat(34))
                    }
                    .pickerStyle(.inline)
                } label: {
                    Text("Aa").cnTextStyle(.labelSmall).foregroundStyle(CNColor.textPrimary)
                        .frame(width: CNSpace.minTarget, height: 36)
                        .background(RoundedRectangle(cornerRadius: CNRadius.md).strokeBorder(CNColor.borderDefault))
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Caption size")
                if Self.showsExtras {
                    barButton(showsMarks ? "Hide Marks" : "Marks\(note.captionMarks.isEmpty ? "" : "  \(note.captionMarks.count)")",
                              symbol: "list.bullet.rectangle") { withAnimation(CNMotion.standard()) { showsMarks.toggle() } }
                        .keyboardShortcut("m", modifiers: [.command, .shift])
                }
                if engine.state == .live || engine.state == .paused {
                    barButton(engine.state == .paused ? "Resume" : "Pause",
                              symbol: engine.state == .paused ? "play.fill" : "pause.fill") {
                        engine.state == .paused ? engine.resume() : engine.pause()
                        recordPage()
                    }
                }
                barButton("Stop", symbol: "stop.fill", destructive: true, action: stop)
                    .keyboardShortcut(".", modifiers: .command)
            } else {
                barButton("Done", symbol: "checkmark") { router.liveSessionID = nil }
            }
        }
        .padding(.horizontal, CNSpace.s4)
        .frame(minHeight: 56)
        .background(CNColor.bgSurface)
    }

    /// Read a PDF beside the captions; each caption remembers the page that was open.
    /// Before a PDF is chosen, the button opens the list; after, it switches Notes ↔ PDF (hold for the list).
    @ViewBuilder private var pdfMenu: some View {
        let label = Label(showsPDF ? "Notes" : "PDF", systemImage: showsPDF ? "note.text" : "doc.richtext")
            .cnTextStyle(.labelSmall).foregroundStyle(CNColor.textPrimary)
            .padding(.horizontal, CNSpace.s3).frame(minHeight: 36)
            .background(RoundedRectangle(cornerRadius: CNRadius.md).fill(CNColor.bgSubtle))
        Group {
            if pdf == nil {
                Menu { pdfMenuItems } label: { label }
            } else {
                Menu { pdfMenuItems } label: { label } primaryAction: { setShowsPDF(!showsPDF) }
            }
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help(pdf == nil ? "Read a PDF beside the captions" : "Switch between the PDF and your notes (hold for other PDFs)")
        .accessibilityLabel(showsPDF ? "Show notes" : "Read a PDF beside the captions")
    }

    @ViewBuilder private var pdfMenuItems: some View {
        let pdfs = store.allPDFs
        if pdfs.isEmpty { Text("No PDFs in your library yet") }
        Section("Read beside the captions") {
            ForEach(pdfs.prefix(12), id: \.attachmentID) { item in
                Button(item.title, systemImage: item.attachmentID == pdf?.attachmentID ? "checkmark" : "doc.richtext") { choose(item) }
            }
        }
    }

    private func choose(_ item: LivePDF) {
        pdf = item
        pdfPage = 0
        setShowsPDF(true)
    }

    private func setShowsPDF(_ on: Bool) {
        withAnimation(CNMotion.standard()) { showsPDF = on }
        recordPage()
    }

    /// The page on screen now (nil when the notes show instead), saved with the session.
    private func recordPage() {
        let showing = showsPDF ? pdf.map { (noteID: $0.noteID, attachmentID: $0.attachmentID, page: pdfPage) } : nil
        pageRecorder.show(engine.state == .live ? showing : nil, at: engine.elapsed)
        let visits = pageRecorder.visits
        if store.note(noteID)?.pageVisits != visits { store.update(noteID, touch: false) { $0.pageVisits = visits } }
    }

    /// A caption's "p. 12": show that page beside the captions.
    private func openPage(_ visit: PageVisit) {
        if pdf?.attachmentID != visit.attachmentID, let item = store.allPDFs.first(where: { $0.attachmentID == visit.attachmentID }) {
            pdf = item
        }
        pdfGoTo = (visit.page, (pdfGoTo?.token ?? 0) + 1)
        setShowsPDF(true)
    }

    @ViewBuilder private var statusPill: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let live = engine.state == .live
            HStack(spacing: 6) {
                Circle().fill(live ? CNColor.errorSolid : CNColor.textTertiary).frame(width: 8, height: 8)
                Text(statusText).cnTextStyle(.labelSmall).monospacedDigit().lineLimit(1).fixedSize()
            }
            .foregroundStyle(live ? CNColor.errorText : CNColor.textSecondary)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Capsule().fill(live ? CNColor.errorBg : CNColor.bgSubtle))
            .accessibilityElement(children: .combine)
        }
    }

    private var statusText: String {
        switch engine.state {
        case .live: "LIVE \(CaptionLine.stamp(engine.elapsed))"
        case .paused: "PAUSED \(CaptionLine.stamp(engine.elapsed))"
        case .starting: "STARTING"
        case .failed: "NOT LISTENING"
        case .idle: saved == nil ? "READY" : "SAVED"
        }
    }

    private func barButton(_ title: String, symbol: String, destructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).cnTextStyle(.labelSmall).lineLimit(1).fixedSize()
                .foregroundStyle(destructive ? CNColor.textOnAccent : CNColor.textPrimary)
                .padding(.horizontal, CNSpace.s3).frame(minHeight: 36)
                .background(RoundedRectangle(cornerRadius: CNRadius.md)
                    .fill(destructive ? CNColor.errorSolid : CNColor.bgSubtle))
        }
        .buttonStyle(.plain)
    }

    // MARK: Panes

    @ViewBuilder private func panes(_ note: Note) -> some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 760
            let _ = updateWide(wide)
            let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                if showsMarks, wide {
                    CaptionMarksSidebar(note: note, annotator: annotator, selectsOnTap: Self.showsExtras)
                        .frame(width: 280)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    Rectangle().fill(CNColor.borderDefault).frame(width: 1)
                }
                captions(note)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(CNColor.bgSurface)
                if showsNotes {
                    if wide {
                        notesDivider(width: geo.size.width)
                    } else {
                        Rectangle().fill(CNColor.borderDefault).frame(height: 1)
                    }
                    let fraction = dragFraction ?? notesFraction
                    Group {
                        if showsPDF, let pdf {
                            LivePDFPane(pdf: pdf, goTo: pdfGoTo) { page in
                                pdfPage = page
                                recordPage()
                            }
                        } else {
                            notes(note)
                        }
                    }
                    .frame(width: wide ? geo.size.width * max(fraction, Self.notesHideBelow) : nil)
                    .frame(maxHeight: wide ? .infinity : geo.size.height * 0.45)
                    // Dragged past the point where it hides: fade, so letting go there is expected.
                    .opacity(fraction < Self.notesHideBelow ? 0.35 : 1)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .coordinateSpace(name: "panes")
        }
    }

    /// The line between captions and notes: drag it to resize the notes. Narrower than a quarter of the
    /// window hides them (the last width is kept for when they come back).
    private func notesDivider(width: CGFloat) -> some View {
        Rectangle().fill(dragFraction == nil ? CNColor.borderDefault : CNColor.accentDefault)
            .frame(width: dragFraction == nil ? 1 : 2)
            .frame(width: 9)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .named("panes"))
                    .onChanged { value in
                        guard width > 0 else { return }
                        dragFraction = min(Self.notesMaxFraction, max(0.05, (width - value.location.x) / width))
                    }
                    .onEnded { _ in
                        guard let f = dragFraction else { return }
                        dragFraction = nil
                        if f < Self.notesHideBelow {
                            withAnimation(CNMotion.standard()) { showsNotes = false }
                        } else {
                            notesFraction = f
                        }
                    }
            )
            #if os(macOS)
            .onHover { inside in if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
            #else
            .hoverEffect(.highlight)
            #endif
            .accessibilityLabel("Resize notes")
            .accessibilityHint("Drag to make the notes wider or narrower. Narrower than a quarter of the window hides them.")
    }

    private func captions(_ note: Note) -> some View {
        VStack(spacing: 0) {
            if Self.showsExtras, nameAlert != nil || showsMissed {
                VStack(spacing: CNSpace.s3) {
                    if let alert = nameAlert {
                        NameAlertBanner(name: alert.name, stamp: alert.stamp, onShow: {
                            annotator.select(alert.lineID)
                            annotator.scroll(to: alert.lineID)
                            withAnimation(CNMotion.standard()) { nameAlert = nil }
                        }, onClose: { withAnimation(CNMotion.standard()) { nameAlert = nil } })
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    if showsMissed {
                        MissedPanel(transcript: note.transcript, markedLineIDs: Set(note.captionMarks.map(\.lineID)),
                                    now: engine.elapsed, leftAt: leftAt, window: $missedWindow,
                                    onAdd: { text in
                                        store.appendToNote(text, noteID: noteID)
                                        router.showToast(Toast(.success, "Added to notes"))
                                        withAnimation(CNMotion.standard()) { showsMissed = false }
                                    },
                                    onClose: { withAnimation(CNMotion.standard()) { showsMissed = false } })
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .padding([.horizontal, .top], CNSpace.s6)
                .background(CNColor.bgSurface)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: CNSpace.s4) {
                        if case .failed(let message) = engine.state { failure(message) }
                        if let what = engine.waitingFor { waitingCard(what) }
                        if let hint = MicHint(engine: engine) { hint }
                        if showsMarks, !wideHint { CaptionMarksSidebar(note: note, annotator: annotator, selectsOnTap: Self.showsExtras).frame(height: 260) }
                        CaptionTranscriptView(
                            note: note, annotator: annotator, captionSize: captionSize,
                            interactive: Self.showsExtras, highlights: !Self.showsExtras,
                            codebook: codebooks.selected, onEditCodebook: { showsCodebooks = true },
                            pageVisits: pageRecorder.current(at: engine.elapsed), onOpenPage: openPage,
                            partial: (engine.partialID, engine.partialStart, engine.partial),
                            emptyText: engine.state == .live ? "Listening… captions appear here as people speak." : nil)
                    }
                    .padding(CNSpace.s6)
                }
                // Scrolling back stops following the live edge; captions keep coming (Figma C3).
                .onScrollGeometryChange(for: Bool.self) { g in
                    g.contentOffset.y + g.containerSize.height >= g.contentSize.height - 80
                } action: { _, atEnd in
                    if atEnd { followLive = true; missed = 0 } else if annotator.selectedLineID != nil || !followLive { followLive = false }
                }
                .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in followLive = false })
                .onChange(of: engine.partial) { if followLive { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("end", anchor: .bottom) } } }
                .onChange(of: note.transcript.count) {
                    if followLive { proxy.scrollTo("end", anchor: .bottom) } else { missed += 1 }
                }
                // A highlight in progress holds the captions still, so the line can't scroll away mid-choice.
                .onChange(of: annotator.selectedLineID) { _, id in if id != nil { followLive = false } }
                .onChange(of: annotator.scrollTarget?.token) {
                    guard let id = annotator.scrollTarget?.id else { return }
                    followLive = false
                    withAnimation(CNMotion.standard()) { proxy.scrollTo(id, anchor: .center) }
                }
                .overlay(alignment: .bottom) {
                    if !followLive, engine.state == .live || engine.state == .paused {
                        Button {
                            followLive = true
                            missed = 0
                            annotator.clearSelection()
                            withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo("end", anchor: .bottom) }
                        } label: {
                            Label(missed > 0 ? "Jump to live  \(missed) new" : "Jump to live", systemImage: "arrow.down")
                                .cnTextStyle(.labelSmall).foregroundStyle(CNColor.textOnAccent)
                                .padding(.horizontal, CNSpace.s4).frame(minHeight: 36)
                                .background(Capsule().fill(CNColor.accentDefault))
                                .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
                        }
                        .buttonStyle(.plain)
                        .padding(.bottom, CNSpace.s3)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                }
                .background {
                    // Esc lets go of the highlight in progress.
                    if annotator.selectedLineID != nil {
                        Button("Clear highlight") { annotator.clearSelection() }
                            .keyboardShortcut(.cancelAction).opacity(0).allowsHitTesting(false)
                    }
                }
                .accessibilityLabel("Live captions")
            }
            if Self.showsExtras, engine.state == .live || engine.state == .paused {
                Rectangle().fill(CNColor.borderDefault).frame(height: 1)
                QuickMarkBar(annotator: annotator) { color in markNow(color, note: note) }
            }
        }
    }

    private func updateWide(_ wide: Bool) {
        if wideHint != wide { DispatchQueue.main.async { wideHint = wide } }
    }

    /// Narrow windows have no room for the sidebar column, so it sits above the captions.
    @State private var wideHint = true

    /// Quick mark: the line being heard, or the last line if there's a pause.
    private func markNow(_ color: HighlightColor, note: Note) {
        if !engine.partial.isEmpty {
            annotator.markMoment(color, lineID: engine.partialID, time: engine.partialStart, inline: true)
        } else if let last = note.transcript.last {
            annotator.markMoment(color, lineID: last.id, time: last.start, inline: true)
        } else {
            annotator.markMoment(color, lineID: engine.partialID, time: engine.elapsed, inline: true)
        }
    }

    private func captionLine(_ stamp: String, _ text: String, done: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(stamp).cnTextStyle(.meta).foregroundStyle(CNColor.accentText).monospacedDigit()
            Text(text)
                .font(.system(size: captionSize, weight: done ? .medium : .regular, design: .rounded))
                .foregroundStyle(done ? CNColor.textPrimary : CNColor.textSecondary)
                .lineSpacing(captionSize * 0.25)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(done ? "Adds it to your notes" : "Still being heard")
    }

    private func failure(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: CNSpace.s2) {
            Label("Captions stopped", systemImage: "exclamationmark.triangle").cnTextStyle(.bodyEmphasis)
                .foregroundStyle(CNColor.errorText)
            Text(message).cnTextStyle(.footnote).foregroundStyle(CNColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: CNSpace.s4) {
                Button("Try again") { Task { await engine.start() } }
                if engine.permissionOff { Button("Open Privacy Settings") { openPrivacy() } }
            }
            .buttonStyle(.plain).cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText)
            .frame(minHeight: CNSpace.minTarget)
        }
        .padding(CNSpace.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: CNRadius.lg).fill(CNColor.errorBg))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.lg).strokeBorder(CNColor.errorBorder))
    }

    /// The system's permission prompt is up but unanswered (it may be behind a window or on another desktop).
    private func waitingCard(_ what: String) -> some View {
        VStack(alignment: .leading, spacing: CNSpace.s2) {
            Label("Waiting for permission", systemImage: "hand.raised").cnTextStyle(.bodyEmphasis)
                .foregroundStyle(CNColor.textPrimary)
            Text("Garden is asking to use \(what == "Microphone" ? "the microphone" : "speech recognition"). Look for the prompt and choose Allow. If you don’t see it, turn on Garden in \(CaptionEngine.privacyPlace) › \(what).")
                .cnTextStyle(.footnote).foregroundStyle(CNColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Open Privacy Settings") { openPrivacy(what) }
                .buttonStyle(.plain).cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText)
                .frame(minHeight: CNSpace.minTarget)
        }
        .padding(CNSpace.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: CNRadius.lg).fill(CNColor.bgSubtle))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.lg).strokeBorder(CNColor.borderDefault))
        .accessibilityElement(children: .combine)
    }

    private func openPrivacy(_ what: String? = nil) {
        #if os(macOS)
        let pane = (what ?? (engine.state.failedMessage?.contains("Speech") == true ? "Speech Recognition" : "Microphone")) == "Microphone"
            ? "Privacy_Microphone" : "Privacy_SpeechRecognition"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") { NSWorkspace.shared.open(url) }
        #else
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        #endif
    }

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
                // The notes are the list of marks: one click on a coded quote's words jumps the captions to its line.
                liveQuoteClicks: 1,
                onLiveQuote: { link in
                    if let line = LiveQuote.line(forLink: link, in: store.note(noteID)?.transcript ?? []) {
                        annotator.scroll(to: line.id)
                    }
                },
                onExitTop: { titleFocus += 1 }
            )
            .overlay(alignment: .topLeading) {
                if note.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || note.body.hasPrefix("\n\n#") && note.body.split(separator: "\n").count == 1 {
                    Text(Self.showsExtras ? "Type notes here. \(InputWords.doubleClick) a caption (or \(InputWords.secondaryClick) › Add to Notes) to quote it." : "Type notes here while the captions run.")
                        .font(.system(size: reader.fontSize, design: .rounded))
                        .foregroundStyle(CNColor.textTertiary)
                        .padding(.top, NoteTextView.textOrigin.y).padding(.leading, NoteTextView.textOrigin.x)
                        .allowsHitTesting(false)
                }
            }
        }
        .padding(CNSpace.s4)
        .background(CNColor.bgCanvas)
    }

    // MARK: Actions

    /// Step 4: a coded highlight's quote goes in the notes at the cursor, and the cursor lands on the line
    /// under it. Returns the Undo that takes the quote back out.
    private func sendToNotes(_ mark: CaptionMark, _ code: Code) -> (() -> Void)? {
        guard let note = store.note(noteID), let line = note.captionLine(mark.lineID) else { return nil }
        let quote = LiveQuote.quote(mark.text(in: line), stamp: line.stamp, code: code)
        let put = LiveQuote.insert(quote, into: note.body, at: NSMaxRange(selection))
        store.update(noteID) { $0.body = put.body }
        selection = NSRange(location: put.cursor, length: 0)
        notesFocus += 1
        return { [store, noteID] in
            guard let body = store.note(noteID)?.body, let undone = LiveQuote.remove(put, from: body) else { return }
            store.update(noteID) { $0.body = undone }
        }
    }

    private func begin() async {
        engine.onLine = { line in
            store.update(noteID) { $0.transcript.append(line) }
            checkNames(line)
        }
        engine.onPunctuationFix = { lineID, fix in store.applyPunctuationFix(lineID, fix, in: noteID) }
        setIdleTimer(disabled: true)
        // The audio is saved next to the note's PDFs; resuming a session would start a new file, so only the first start records.
        if store.note(noteID)?.recording == nil, let file = SessionRecording.newFileURL() {
            engine.recordingURL = file.url
            recordingName = file.name
        }
        #if DEBUG
        if let script = MockLibrary.current?.liveSession?.captions, DemoMode.isOn || ProcessInfo.processInfo.arguments.contains(where: { $0 == "-CNMockLive" || $0 == "-CNMockCaptions" }) {
            engine.startDemo(script)
            return
        }
        if ProcessInfo.processInfo.arguments.contains("-CNDemoCaptions") {
            engine.startDemo(["The mitochondria make most of the cell’s usable energy.",
                              "Does that happen in plant cells too?",
                              "Yes, plant cells have mitochondria and chloroplasts.",
                              "So the two organelles work together on energy."])
            return
        }
        #endif
        await engine.start()
    }

    /// C5: a watched name in this line → peach highlight tagged #mentioned, the banner, and a notification if you're away.
    private func checkNames(_ line: CaptionLine) {
        guard Self.showsExtras, NameAlerts.isEnabled, let hit = NameAlerts.match(in: line.text, names: NameAlerts.names) else { return }
        let mark = CaptionMark(kind: .highlight, lineID: line.id, time: line.start, color: .peach, tags: [NameAlerts.tag])
        store.updateMarks(noteID) { $0.append(mark) }
        withAnimation(CNMotion.standard()) { nameAlert = NameAlert(name: hit.name, lineID: line.id, stamp: line.stamp) }
        if !appActive {
            NameAlerts.notify(name: hit.name, line: line.text, stamp: line.stamp, session: store.note(noteID)?.displayTitle ?? "Live session")
        }
    }

    /// Leaving the app remembers when; coming back after a minute or more opens "What you missed" since then.
    private func appBecameActive(_ active: Bool) {
        appActive = active
        guard engine.state == .live || engine.state == .paused else { return }
        if !active {
            leftAt = engine.elapsed
        } else if Self.showsExtras, let left = leftAt, engine.elapsed - left >= 60 {
            missedWindow = .sinceLeft
            withAnimation(CNMotion.standard()) { showsMissed = true }
        }
    }

    /// Quote a caption into the notes as a card: "> “text”" + "> — Live, 14:02".
    private func clip(_ line: CaptionLine) {
        store.appendToNote("> “\(line.text)”\n> — Live, \(line.stamp)", noteID: noteID)
        router.showToast(Toast(.success, "Added to notes"))
    }

    @discardableResult private func finishSession() -> Int {
        pageRecorder.close(at: engine.elapsed)
        if !pageRecorder.visits.isEmpty { let visits = pageRecorder.visits; store.update(noteID, touch: false) { $0.pageVisits = visits } }
        engine.stop()
        setIdleTimer(disabled: false)
        let minutes = max(1, Int((engine.elapsed / 60).rounded()))
        let seconds = engine.recordedSeconds
        store.update(noteID) { note in
            note.kind = .liveSession(minutes: minutes)
            if let name = recordingName, seconds > 0.5 { note.recording = SessionRecording(fileName: name, duration: seconds) }
        }
        if let name = recordingName, seconds <= 0.5, let url = AttachmentStore.directory?.appendingPathComponent(name) {
            try? FileManager.default.removeItem(at: url) // nothing was heard
        }
        return minutes
    }

    private func stop() {
        let minutes = finishSession()
        guard let note = store.note(noteID) else { return }
        let clips = note.body.components(separatedBy: "> — Live, ").count - 1
        withAnimation(CNMotion.standard()) {
            saved = SavedSummary(minutes: minutes, lines: note.transcript.count, clips: clips)
        }
    }

    /// The screen stays on while captions run (iPad: no auto-lock; Mac: no display sleep).
    private func setIdleTimer(disabled: Bool) {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = disabled
        #else
        if disabled, awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .userInitiated],
                                                          reason: "Showing live captions")
        } else if !disabled, let token = awake {
            ProcessInfo.processInfo.endActivity(token)
            awake = nil
        }
        #endif
    }
}

// MARK: - C6 Session saved

struct SessionSavedView: View {
    let note: Note
    let summary: LiveSessionScreen.SavedSummary
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CNSpace.s4) {
                Label("Session saved  \(summary.minutes) min", systemImage: "checkmark")
                    .cnTextStyle(.bodyEmphasis).foregroundStyle(CNColor.successText)
                    .padding(CNSpace.s4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: CNRadius.lg).fill(CNColor.successBg))
                    .overlay(RoundedRectangle(cornerRadius: CNRadius.lg).strokeBorder(CNColor.successBorder))
                Text(note.displayTitle).cnTextStyle(.h1).foregroundStyle(CNColor.textPrimary)
                HStack(spacing: CNSpace.s3) {
                    stat(summary.lines, "caption lines")
                    stat(summary.clips, "clips in notes")
                    stat(summary.minutes, note.recording == nil ? "minutes" : "minutes recorded")
                }
                CNButton("Open session note", style: .primary) {
                    router.liveSessionID = nil
                    router.open(note.id, store: store)
                }
                CNButton("Back to Live sessions", style: .secondary) {
                    router.liveSessionID = nil
                    router.closeNote()
                    router.filter = .liveSessions
                }
            }
            .padding(CNSpace.s6)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .padding(.top, CNSpace.s8)
        }
    }

    private func stat(_ value: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)").cnTextStyle(.h2).foregroundStyle(CNColor.textPrimary)
            Text(label).cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
        }
        .padding(CNSpace.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: CNRadius.lg).fill(CNColor.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.lg).strokeBorder(CNColor.borderDefault))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Library + note pieces

/// Top of the Live sessions list: start a new one.
struct StartSessionCard: View {
    @Environment(Router.self) private var router

    var body: some View {
        HStack(spacing: CNSpace.s3) {
            Image(systemName: "captions.bubble.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(CNColor.textOnAccent)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: CNRadius.md).fill(CNColor.accentDefault))
            VStack(alignment: .leading, spacing: 2) {
                Text("Start a recording session").cnTextStyle(.bodyEmphasis).foregroundStyle(CNColor.textPrimary)
                Text("Live captions on the left, your notes on the right.")
                    .cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
            }
            Spacer()
            Button { router.showsStartSession = true } label: {
                Label("Start", systemImage: "record.circle").cnTextStyle(.labelSmall)
                    .foregroundStyle(CNColor.textOnAccent)
                    .padding(.horizontal, CNSpace.s4).frame(minHeight: CNSpace.minTarget)
                    .background(Capsule().fill(CNColor.accentDefault))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Start a recording session")
        }
        .padding(CNSpace.s4)
        .background(RoundedRectangle(cornerRadius: CNRadius.lg).fill(CNColor.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.lg).strokeBorder(CNColor.borderDefault))
        .padding(.bottom, CNSpace.s2)
    }
}

/// Plays a session's recording; the transcript uses it to jump to a line.
@MainActor @Observable
final class RecordingPlayer {
    private(set) var isPlaying = false
    private(set) var current: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var failed = false
    private var player: AVAudioPlayer?
    private var timer: Timer?

    func load(_ recording: SessionRecording) {
        guard player == nil else { return }
        StorageCare.markUsed(recording.fileName)
        guard let url = recording.fileURL, let p = try? AVAudioPlayer(contentsOf: url) else { failed = true; return }
        p.prepareToPlay()
        player = p
        failed = false
        duration = p.duration > 0 ? p.duration : recording.duration
    }

    func toggle() { isPlaying ? pause() : play() }

    func play() {
        guard let player else { return }
        #if os(iOS)
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            failed = true
            return
        }
        #endif
        if player.currentTime >= player.duration - 0.05 { player.currentTime = 0 }
        guard player.play() else { failed = true; return }
        isPlaying = true
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func pause() {
        player?.pause()
        isPlaying = false
        timer?.invalidate()
        tick()
    }

    func seek(_ t: TimeInterval, play start: Bool = false) {
        guard let player else { return }
        player.currentTime = min(max(0, t), player.duration)
        current = player.currentTime
        if start, !isPlaying { play() }
    }

    func stop() { pause(); player = nil }

    private func tick() {
        guard let player else { return }
        current = player.currentTime
        if !player.isPlaying, isPlaying { isPlaying = false; timer?.invalidate() }
    }
}

/// The session's audio on its note: play/pause, scrubber, time, ±15 s.
struct RecordingCard: View {
    let recording: SessionRecording
    let player: RecordingPlayer
    @Environment(NoteStore.self) private var store

    var body: some View {
        if let cloud = store.cloud, cloud.isOn, player.failed, !CloudFiles.isHere(recording.fileName) {
            CloudFileStatus(files: cloud.files, name: recording.fileName, kind: "recording")
                .onChange(of: cloud.files.arrivals) { player.load(recording) }
        } else {
            card
        }
    }

    private var card: some View {
        HStack(spacing: CNSpace.s3) {
            Button { player.toggle() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(CNColor.textOnAccent)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(CNColor.accentDefault))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.space, modifiers: [.option])
            .accessibilityLabel(player.isPlaying ? "Pause recording" : "Play recording")
            .disabled(player.failed)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(player.failed ? "Recording can’t be played" : "Session recording")
                        .cnTextStyle(.labelSmall).foregroundStyle(CNColor.textPrimary)
                    Spacer()
                    Text("\(CaptionLine.stamp(player.current)) / \(CaptionLine.stamp(player.duration))")
                        .cnTextStyle(.footnote).monospacedDigit().foregroundStyle(CNColor.textSecondary)
                }
                Slider(value: Binding(get: { player.current }, set: { player.seek($0) }),
                       in: 0...max(1, player.duration))
                    .tint(CNColor.accentDefault)
                    .accessibilityLabel("Position")
                    .accessibilityValue(CaptionLine.stamp(player.current))
            }
            Button { player.seek(player.current - 15) } label: { Image(systemName: "gobackward.15") }
                .buttonStyle(.plain).foregroundStyle(CNColor.textSecondary).accessibilityLabel("Back 15 seconds")
            Button { player.seek(player.current + 15) } label: { Image(systemName: "goforward.15") }
                .buttonStyle(.plain).foregroundStyle(CNColor.textSecondary).accessibilityLabel("Forward 15 seconds")
        }
        .font(.system(size: 17, weight: .medium))
        .padding(CNSpace.s3)
        .background(RoundedRectangle(cornerRadius: CNRadius.lg).fill(CNColor.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.lg).strokeBorder(CNColor.borderDefault))
        .onAppear { player.load(recording) }
        .onDisappear { player.stop() }
    }
}

/// A saved session's captions, under the note's title.
struct TranscriptSection: View {
    let transcript: [CaptionLine]
    var marks = 0
    var onReview: (() -> Void)?
    /// With a recording, each line plays from its time.
    var player: RecordingPlayer?
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: CNSpace.s2) {
            HStack {
                Text("TRANSCRIPT  \(transcript.count) LINES\(marks > 0 ? "  \(marks) MARKS" : "")")
                    .cnTextStyle(.meta).foregroundStyle(CNColor.textTertiary)
                Spacer()
                if let onReview {
                    Button(action: onReview) { Label("Review & Annotate", systemImage: "highlighter") }
                        .buttonStyle(.plain).cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText)
                        .frame(minHeight: CNSpace.minTarget)
                }
            }
            ForEach(expanded ? transcript : Array(transcript.prefix(3))) { line in
                let playing = player.map { p in p.isPlaying && p.current >= line.start
                    && p.current < (transcript.first { $0.start > line.start }?.start ?? .infinity) } ?? false
                HStack(alignment: .firstTextBaseline, spacing: CNSpace.s3) {
                    if let player {
                        Button { player.seek(line.start, play: true) } label: {
                            Label(line.stamp, systemImage: "play.fill").labelStyle(StampLabel())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Play from \(line.stamp)")
                        .frame(width: 60, alignment: .leading)
                    } else {
                        Text(line.stamp).cnTextStyle(.meta).foregroundStyle(CNColor.accentText).monospacedDigit()
                            .frame(width: 48, alignment: .leading)
                    }
                    Text(line.text).cnTextStyle(.callout)
                        .foregroundStyle(CNColor.textPrimary).textSelection(.enabled)
                        .padding(.horizontal, playing ? 4 : 0)
                        .background(RoundedRectangle(cornerRadius: 4).fill(playing ? CNColor.accentSubtle : .clear))
                }
            }
            if transcript.count > 3 {
                Button(expanded ? "Show less" : "Show all \(transcript.count) lines") { expanded.toggle() }
                    .buttonStyle(.plain).cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText)
                    .frame(minHeight: CNSpace.minTarget)
            }
        }
        .padding(CNSpace.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: CNRadius.lg).fill(CNColor.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.lg).strokeBorder(CNColor.borderDefault))
    }
}

/// "▶ 14:02" in the transcript.
private struct StampLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.font(.system(size: 8, weight: .bold))
            configuration.title.monospacedDigit()
        }
        .cnTextStyle(.meta).foregroundStyle(CNColor.accentText)
    }
}
