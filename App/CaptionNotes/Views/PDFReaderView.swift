//  PDFReaderView.swift
//  The PDF Reader (Figma page 17 "PDF Reader · iPad + Mac", RD1–RD7): a three-pane reader.
//  Left: Pages, Outline, Annotations (and Search while finding). Middle: the page with the tools.
//  Right: the linked reading note. Panes can be hidden for focus and hide themselves when there isn't room.

import SwiftUI
import CaptionNotesUI

struct PDFReaderView: View {
    let noteID: Note.ID
    let attachmentID: Attachment.ID
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router
    @State private var model: ReaderModel?

    var body: some View {
        Group {
            if let model {
                ReaderScreen(model: model).id(ObjectIdentifier(model))
            } else {
                Color.clear
            }
        }
        // The PDF came down from iCloud while its page was open.
        .onChange(of: store.cloud?.files.arrivals) {
            guard let name = model?.attachment?.fileName, model?.document == nil, CloudFiles.isHere(name) else { return }
            model = ReaderModel(noteID: noteID, attachmentID: attachmentID, store: store, router: router)
        }
        .task {
            guard let cloud = store.cloud, cloud.isOn,
                  let name = store.note(noteID)?.attachments.first(where: { $0.id == attachmentID })?.fileName else { return }
            await cloud.files.download(name)
        }
        .onAppear {
            if let name = store.note(noteID)?.attachments.first(where: { $0.id == attachmentID })?.fileName {
                StorageCare.markUsed(name)
            }
            if model == nil { model = ReaderModel(noteID: noteID, attachmentID: attachmentID, store: store, router: router) }
            // Opened from a caption's "p. 12": go to that page once the PDF view is up.
            if let page = router.pdfStartPage {
                router.pdfStartPage = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { model?.go(toPage: page) }
            }
        }
    }
}

private struct ReaderScreen: View {
    @Bindable var model: ReaderModel
    @Environment(Router.self) private var router
    @Environment(NoteStore.self) private var store
    @State private var width: CGFloat = 1200
    /// The notes' share of the window, dragged with the line beside them (as in a live session).
    @AppStorage("readerNotesFraction") private var notesFraction = 0.3
    @State private var dragFraction: Double?

    static let sidebarWidth: CGFloat = 260
    static let minNotesWidth: CGFloat = 260
    static let minPageWidth: CGFloat = 420
    /// Dragged narrower than this share of the window, the notes hide.
    static let notesHideBelow = 0.25
    static let notesMaxFraction = 0.6

    private var sidebarShown: Bool { model.showsSidebar && width - Self.sidebarWidth >= Self.minPageWidth }
    private var notesShown: Bool {
        model.showsNotes && width - (sidebarShown ? Self.sidebarWidth : 0) - Self.minNotesWidth >= Self.minPageWidth + 60
    }
    /// How wide the notes are: their share of the window, leaving the page room.
    private var notesWidth: CGFloat {
        let fraction = max(dragFraction ?? notesFraction, Self.notesHideBelow)
        let room = width - (sidebarShown ? Self.sidebarWidth : 0) - Self.minPageWidth
        return max(Self.minNotesWidth, min(width * fraction, room))
    }

    var body: some View {
        let note = model.note
        let attachment = model.attachment
        let backTitle = note?.displayTitle ?? "Note"
        VStack(spacing: 0) {
            ReaderToolbar(
                model: model,
                backTitle: backTitle,
                title: attachment.map { $0.title == backTitle ? "" : $0.title } ?? "",
                sidebarShown: sidebarShown,
                notesShown: notesShown,
                onBack: { router.closePDF() },
                onToggleSidebar: { model.showsSidebar = !sidebarShown },
                onToggleNotes: toggleNotes
            )
            HStack(spacing: 0) {
                if sidebarShown {
                    ReaderSidebar(model: model)
                        .frame(width: Self.sidebarWidth)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                pageArea
                if notesShown {
                    notesDivider
                    ReadingNotesPane(model: model)
                        .frame(width: notesWidth)
                        .opacity((dragFraction ?? 1) < Self.notesHideBelow ? 0.35 : 1)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .coordinateSpace(.named("readerPanes"))
            .cnAnimation(CNMotion.standard(), value: sidebarShown)
            .cnAnimation(CNMotion.standard(), value: notesShown)
        }
        .background(CNColor.bgSunken)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .sheet(isPresented: $model.showsCodebooks) { CodebookEditor(library: $model.codebooks) }
        .onChange(of: router.readerCommand) { _, command in
            guard let command else { return }
            if command.action == .toggleNotes { toggleNotes() } else { model.handle(command.action) }
        }
    }

    /// The line between the page and the notes: drag to resize them; narrower than a quarter of the window
    /// (they fade while dragging) and they hide when you let go.
    private var notesDivider: some View {
        Rectangle().fill(dragFraction == nil ? CNColor.borderDefault : CNColor.accentDefault)
            .frame(width: dragFraction == nil ? 1 : 2)
            .frame(width: 9)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .named("readerPanes"))
                    .onChanged { value in
                        guard width > 0 else { return }
                        dragFraction = min(Self.notesMaxFraction, max(0.05, (width - value.location.x) / width))
                    }
                    .onEnded { _ in
                        guard let f = dragFraction else { return }
                        dragFraction = nil
                        if f < Self.notesHideBelow {
                            withAnimation(CNMotion.standard()) { model.showsNotes = false }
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

    /// If the notes don't fit next to the page, make room by hiding the left pane.
    private func toggleNotes() {
        if notesShown { model.showsNotes = false; return }
        model.showsNotes = true
        if !notesShown { model.showsSidebar = false }
    }

    @ViewBuilder private var pageArea: some View {
        if model.document != nil {
            VStack(spacing: 0) {
                PageTitle(model: model, title: model.attachment.map { $0.title == (model.note?.displayTitle ?? "") ? "" : $0.title } ?? "")
                pageView
            }
        } else {
            missing
        }
    }

    @ViewBuilder private var pageView: some View {
            ReaderPage(model: model, annotations: model.annotations, focusedID: model.focusedID, tool: model.tool)
                .overlay { OverPage(model: model) }
                .overlay(alignment: .top) {
                    if model.tool == .ink { InkBar(model: model).padding(.top, CNSpace.s3).transition(.opacity) }
                }
                .overlay(alignment: .bottomLeading) {
                    SaidAtSameTime(attachmentID: model.attachmentID, page: model.pageIndex)
                        .padding(CNSpace.s4)
                }
                .overlay(alignment: .bottom) {
                    if model.filter.isActive, !model.visibleAnnotations.isEmpty {
                        FilterNavigator(model: model).padding(.bottom, CNSpace.s4).transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Page \(model.pageIndex + 1) of \(model.pageCount)")
    }

    private var missing: some View {
            VStack {
                if let cloud = store.cloud, cloud.isOn, let name = model.attachment?.fileName {
                    CloudFileStatus(files: cloud.files, name: name, kind: "PDF").frame(maxWidth: 480).padding(Layout.gutter)
                } else {
                Banner(.error, title: "This PDF is missing",
                       message: "The file was removed from this device. Add it to the note again to read it.")
                    .frame(maxWidth: 480)
                    .padding(Layout.gutter)
                }
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The PDF's section title ("Ch. 7 Cellular respiration") just above the page, starting where the page starts,
/// so it reads as the paper's heading. It follows the page as it zooms.
private struct PageTitle: View {
    let model: ReaderModel
    let title: String

    var body: some View {
        if !title.isEmpty {
            let box = model.document?.page(at: model.pageIndex)?.bounds(for: .cropBox) ?? .zero
            let left = model.viewRect(page: model.pageIndex, rect: box)?.minX ?? CNSpace.s6
            Text(title).cnTextStyle(.bodyEmphasis).foregroundStyle(CNColor.textPrimary)
                .lineLimit(1).truncationMode(.tail)
                .padding(.leading, max(left, CNSpace.s3))
                .padding(.trailing, CNSpace.s3)
                .padding(.top, CNSpace.s3).padding(.bottom, CNSpace.s2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// The Selection Menu and the sticky note, placed next to what they belong to and following the page as it scrolls.
private struct OverPage: View {
    let model: ReaderModel

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            if let p = model.pending,
               let r = model.viewRect(page: p.page, rect: p.rects.reduce(CGRect.null) { $0.union($1) }),
               r.maxY > 0, r.minY < size.height {
                let below = r.maxY + 40 < size.height - 8
                SelectionMenu(model: model)
                    .position(x: min(max(r.midX, 250), max(size.width - 250, 250)),
                              y: below ? r.maxY + 36 : max(r.minY - 36, 32))
                    .transition(.opacity)
            }
            if model.pending == nil, model.stickyID == nil, let id = model.menuID, let a = model.annotation(id),
               let r = model.viewRect(page: a.page, rect: a.bounds), r.maxY > 0, r.minY < size.height {
                let below = r.maxY + 48 < size.height - 8
                AnnotationMenu(codes: model.codebooks.selected.codes,
                               current: a.kind == .ink ? nil : model.codeTag(of: a),
                               onCode: { model.recode(id, to: $0) },
                               onRemove: { model.delete(id) })
                    .position(x: min(max(r.midX, 220), max(size.width - 220, 220)),
                              y: below ? r.maxY + 34 : max(r.minY - 34, 30))
                    .transition(.opacity)
                    .id(id)
            }
            if let id = model.stickyID, let a = model.annotation(id), let r = model.viewRect(page: a.page, rect: a.bounds),
               r.maxY > 0, r.minY < size.height {
                // Below the words it's about (the highlight made with it, else the note's own icon), so they stay
                // readable; above them when there's no room below.
                let words = model.annotations.first { $0.id != a.id && $0.kind != .note && $0.page == a.page && !a.quote.isEmpty && $0.quote == a.quote }
                    .flatMap { model.viewRect(page: $0.page, rect: $0.bounds) } ?? r
                let height: CGFloat = 110
                let below = words.maxY + 8 + height < size.height
                StickyEditor(model: model, annotation: a)
                    .position(x: min(max(words.minX + 110, 118), size.width - 118),
                              y: below ? words.maxY + 8 + height / 2 : max(words.minY - 8 - height / 2, height / 2))
                    .id(id)
            }
        }
    }
}

/// "Said at the same time" (Figma M5): the live sessions that had this page open, and when. Tap to hear that moment.
private struct SaidAtSameTime: View {
    let attachmentID: Attachment.ID
    let page: Int
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        let links = store.sessions(showing: attachmentID, page: page)
        if let first = links.first {
            Menu {
                Section("Said while p. \(page + 1) was open") {
                    ForEach(Array(links.enumerated()), id: \.offset) { _, link in
                        Button("\(link.session.displayTitle)  \(link.visit.timeRange)", systemImage: "captions.bubble") {
                            router.openSession(link.session.id, at: link.visit.start)
                        }
                    }
                }
            } label: {
                HStack(spacing: CNSpace.s2) {
                    Image(systemName: "captions.bubble").foregroundStyle(CNColor.errorText)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("SAID AT THE SAME TIME").cnTextStyle(.meta).foregroundStyle(CNColor.textTertiary)
                        Text("\(first.session.displayTitle)  \(first.visit.timeRange)" + (links.count > 1 ? "  +\(links.count - 1)" : ""))
                            .cnTextStyle(.labelSmall).foregroundStyle(CNColor.textPrimary).lineLimit(1)
                    }
                }
                .padding(.horizontal, CNSpace.s3).padding(.vertical, CNSpace.s2)
                .background(RoundedRectangle(cornerRadius: CNRadius.lg).fill(CNColor.bgSurface))
                .overlay(RoundedRectangle(cornerRadius: CNRadius.lg).strokeBorder(CNColor.borderDefault))
                .cnElevation(.floating)
            } primaryAction: {
                router.openSession(first.session.id, at: first.visit.start)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .frame(maxWidth: 360, alignment: .leading)
            .accessibilityLabel("Said at the same time: \(first.session.displayTitle) from \(first.visit.timeRange). Opens that moment.")
            .transition(.opacity)
        }
    }
}
