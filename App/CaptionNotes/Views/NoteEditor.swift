//  NoteEditor.swift
//  N1 Opens to a new note / N4 Toolbar hidden / N5 formatted note.
//  Back link + ••• menu, date, H1 title, PDFs, body, floating accessory bar.
//  Tags aren't repeated at the top: they stay where you type them in the text, as bubbles (NoteTextView).

import SwiftUI
import PhotosUI
import CaptionNotesUI

struct NoteEditor: View {
    let noteID: Note.ID
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.readerSettings) private var reader
    @Environment(\.typography) private var typography
    @Environment(ShortcutStore.self) private var shortcuts

    private enum Field: Hashable { case title }
    @FocusState private var focus: Field?
    /// Body selection in UTF-16 offsets (what the toolbar edits act on).
    @State private var bodySelection = NSRange(location: NSNotFound, length: 0)
    @State private var bodyFocusToken = 0
    /// A coded live quote double-clicked: offer to go to that moment in the session.
    @State private var liveQuoteJump: LiveQuoteJump?
    /// Bump to put the caret in the title (iPad's TitleTextView).
    @State private var titleFocusToken = 0
    @State private var bodyFocused = false
    @AppStorage("editor.toolbarHidden") private var toolbarHidden = false
    @State private var showsAllTools = false
    @State private var isDropTargeted = false
    @State private var showsPDFImporter = false
    /// L4/L5 images: the selected one, and the ways to add one.
    @State private var selectedImage: String?
    @State private var showsImageSources = false
    @State private var showsImageImporter = false
    @State private var showsPhotos = false
    @State private var showsCamera = false
    @State private var photoItem: PhotosPickerItem?
    @State private var addingImage = false
    @State private var readingImage = false
    @State private var showsShare = false
    @State private var player = RecordingPlayer()
    /// The #tag or [[link]] being typed, for the suggestion pop-up at the caret.
    @State private var autocomplete: Autocomplete?
    /// The highlighted suggestion (↑ / ↓ move it; Tab or Return takes it).
    @State private var suggestionIndex = 0
    /// Whether ↑ / ↓ were used, so Return in a tag picks a suggestion only when one was chosen on purpose.
    @State private var suggestionMoved = false
    /// S2: people just invited, shown in the green banner until dismissed.
    @State private var justShared: [SharedPerson] = []
    /// Undo and redo while this note is open.
    @State private var history = NoteHistory()

    var body: some View {
        if let note = store.note(noteID) {
            VStack(alignment: .leading, spacing: 14) {
                navBar
                if note.trashed != nil { trashBar }
                if !justShared.isEmpty {
                    SharedBanner(people: justShared, onManage: { manageSharing(note) }, onClose: { justShared = [] })
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                dateLine(note)
                let backlinks = store.backlinks(to: noteID)
                if !backlinks.isEmpty {
                    BacklinksButton(noteID: noteID, backlinks: backlinks)
                        .padding(.top, -14)
                }
                if let space = note.space, let sharing = store.spaceSharing[space] {
                    SharedMeta(space: space, sharing: sharing) { manageSharing(note) }
                        .padding(.top, -10)
                }
                titleField
                attachments(note)
                if let recording = note.recording { RecordingCard(recording: recording, player: player) }
                if !note.transcript.isEmpty {
                    TranscriptSection(transcript: note.transcript, marks: note.captionMarks.count,
                                      onReview: { player.stop(); router.reviewingSessionID = note.id },
                                      player: note.recording == nil ? nil : player)
                }
                bodyEditor(note)
            }
            .frame(maxWidth: typography.columnWidth, alignment: .leading)
            .padding(.horizontal, Layout.gutter)
            .padding(.top, Layout.columnTop)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .bottom) {
                VStack(spacing: CNSpace.s2) {
                if let name = selectedImage {
                    ImageActionBar(reading: readingImage,
                                   onCopy: { copyImage(name) },
                                   onText: { readText(in: name) },
                                   onDelete: { deleteImage(name) },
                                   onDone: { selectedImage = nil })
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                } else if addingImage {
                    Label("Adding image…", systemImage: "photo").cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
                        .padding(.horizontal, CNSpace.s3).padding(.vertical, CNSpace.s2)
                        .background(Capsule().fill(CNColor.bgSurface)).overlay(Capsule().stroke(CNColor.borderDefault))
                }
                AccessoryBar(isHidden: $toolbarHidden, showsAllTools: $showsAllTools,
                             headingLevel: currentHeadingLevel(note.body), onTool: apply)
                    .padding(.horizontal, Layout.gutter)
                    .padding(.bottom, CNSpace.s4)
                }
            }
            .onChange(of: router.editorCommand) { _, command in
                if let command { run(command.tool) }
            }
            .overlay { if isDropTargeted { DropHighlight(message: "Drop to add the PDF to this note") } }
            .cnAnimation(CNMotion.standard(), value: isDropTargeted)
            .pdfDropTarget(isTargeted: $isDropTargeted, router: router, onImport: addPDFs)
            .pdfImporter(isPresented: $showsPDFImporter, router: router, onImport: addPDFs)
            .cnAnimation(CNMotion.standard(), value: selectedImage)
            .confirmationDialog("Add an image", isPresented: $showsImageSources) {
                #if os(iOS)
                if CameraPicker.isAvailable { Button("Camera") { showsCamera = true } }
                Button("Photos") { showsPhotos = true }
                #endif
                Button("Files") { showsImageImporter = true }
                if PasteboardReader.hasImage { Button("Paste") { pasteImage() } }
            }
            .photosPicker(isPresented: $showsPhotos, selection: $photoItem, matching: .images)
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                photoItem = nil
                addingImage = true
                Task {
                    let data = try? await item.loadTransferable(type: Data.self)
                    if let data { addImage(data) } else { addingImage = false; router.showToast(Toast(.error, NoteImageError.unreadable.localizedDescription)) }
                }
            }
            .fileImporter(isPresented: $showsImageImporter, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
                guard case .success(let urls) = result else { return }
                for url in urls {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url) { addImage(data) }
                    else { router.showToast(Toast(.error, NoteImageError.unreadable.localizedDescription)) }
                }
            }
            #if os(iOS)
            .fullScreenCover(isPresented: $showsCamera) {
                CameraPicker { data in if let data { addImage(data) } }.ignoresSafeArea()
            }
            #endif
            .onAppear {
                if note.isEmpty { focus = .title; titleFocusToken += 1 }
                #if DEBUG
                let args = ProcessInfo.processInfo.arguments
                if args.contains("-CNAllTools") { showsAllTools = true }
                if let i = args.firstIndex(of: "-CNAddImage"), i + 1 < args.count,
                   let data = FileManager.default.contents(atPath: args[i + 1]) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                        addImage(data)
                        if args.contains("-CNSelectImage") {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                                selectedImage = store.note(noteID).flatMap { NoteImages.images(in: $0.body).first?.fileName }
                            }
                        }
                    }
                }
                if args.contains("-CNShare") { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { showsShare = true } }
                if args.contains("-CNManageSharing") { manageSharing(note) }
                if let i = args.firstIndex(of: "-CNType"), i + 1 < args.count {
                    let typed = args[i + 1]
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                        store.update(noteID) { $0.body += "\n\n" + typed }
                        let end = ((store.note(noteID)?.body ?? "") as NSString).length
                        bodySelection = NSRange(location: end, length: 0)
                        bodyFocusToken += 1
                    }
                }
                if let i = args.firstIndex(of: "-CNShareWith"), i + 1 < args.count,
                   let r = store.share(noteID, with: SpaceSharing.parse(args[i + 1]), as: .canEdit) { justShared = r.added }
                #endif
            }
            .cnAnimation(CNMotion.standard(), value: justShared)
            .onChange(of: router.shareRequest) { _, request in
                if request != nil { showsShare = true; router.shareRequest = nil }
            }
        }
    }

    // MARK: Tag + link suggestions (N2, L1)

    /// Tags that start with what's typed, or notes whose title contains it. A link can also make a new note.
    private var suggestions: [String] {
        guard let ac = autocomplete else { return [] }
        switch ac.kind {
        case .tag:
            let q = ac.query.lowercased()
            return Array(store.allTags.filter { $0.lowercased().hasPrefix(q) && $0.lowercased() != q }.prefix(6))
        case .link:
            let q = ac.query.trimmingCharacters(in: .whitespaces)
            var seen = Set<String>()
            let titles = store.liveNotes.filter { $0.id != noteID }.sorted { $0.modified > $1.modified }.map(\.displayTitle)
                .filter { seen.insert($0.lowercased()).inserted }
            var result = q.isEmpty ? Array(titles.prefix(5))
                                   : Array(titles.filter { $0.localizedCaseInsensitiveContains(q) }.prefix(5))
            if !q.isEmpty, !result.contains(where: { $0.caseInsensitiveCompare(q) == .orderedSame }) { result.append(q) }
            return result
        }
    }

    private func suggestionPopup(_ ac: Autocomplete) -> some View {
        let existingTitles = Set(store.liveNotes.map { $0.displayTitle.lowercased() })
        let current = min(suggestionIndex, max(suggestions.count - 1, 0))
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(suggestions.enumerated()), id: \.offset) { i, item in
                Button { accept(item) } label: {
                    HStack(spacing: CNSpace.s2) {
                        switch ac.kind {
                        case .tag:
                            Image(systemName: "number").foregroundStyle(store.color(for: item)?.color ?? CNColor.textTertiary)
                                .frame(width: 18)
                            Text(item).cnTextStyle(.callout).foregroundStyle(CNColor.textPrimary)
                        case .link:
                            let exists = existingTitles.contains(item.lowercased())
                            Image(systemName: exists ? "note.text" : "plus").foregroundStyle(CNColor.accentDefault).frame(width: 18)
                            Text(exists ? item : "New note “\(item)”").cnTextStyle(.callout)
                                .foregroundStyle(CNColor.textPrimary).lineLimit(1)
                        }
                        Spacer(minLength: CNSpace.s3)
                        if i == current {
                            Text(suggestionMoved || ac.kind == .link ? "return" : "tab")
                                .cnTextStyle(.footnote).foregroundStyle(CNColor.textTertiary)
                        }
                    }
                    .padding(.horizontal, CNSpace.s3).frame(minHeight: 34)
                    .background(i == current ? CNColor.accentSubtle : .clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
        .frame(minWidth: 200, maxWidth: 320, alignment: .leading)
        .fixedSize()
        .background(RoundedRectangle(cornerRadius: CNRadius.md).fill(CNColor.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.md).strokeBorder(CNColor.borderDefault))
        .clipShape(RoundedRectangle(cornerRadius: CNRadius.md))
        .cnElevation(.floating)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ac.kind == .tag ? "Tag suggestions. Arrow keys choose, Tab picks." : "Note suggestions. Arrow keys choose, Tab or Return picks.")
    }

    /// Complete the tag (adds a space so it becomes a bubble) or the link (caret goes after "]]").
    private func accept(_ item: String) {
        guard let ac = autocomplete, let text = store.note(noteID)?.body else { return }
        let sel = NSRange(location: bodySelection.location == NSNotFound ? 0 : bodySelection.location, length: 0)
        let ns = text as NSString
        switch ac.kind {
        case .tag:
            guard let range = NoteMarkup.activeTag(in: text, selection: sel) else { return }
            let after = NSMaxRange(range) < ns.length ? ns.substring(with: NSRange(location: NSMaxRange(range), length: 1)) : ""
            let insert = item + (after == " " ? "" : " ")
            let end = range.location + (insert as NSString).length + (after == " " ? 1 : 0)
            autocomplete = nil
            commit(TextEdit(text: ns.replacingCharacters(in: range, with: insert), selection: end..<end))
        case .link:
            guard let link = NoteMarkup.activeLink(in: text, selection: sel) else { return }
            let end = link.full.location + 2 + (item as NSString).length + 2
            autocomplete = nil
            commit(TextEdit(text: ns.replacingCharacters(in: link.inner, with: item + (link.closed ? "" : "]]")), selection: end..<end))
        }
    }

    /// Formatting commands for the text's right-click menu, with the person's own shortcuts.
    private var formatMenu: [TextMenuItem] {
        let items: [(ShortcutAction, String)] = [(.bold, "bold"), (.italic, "italic"), (.heading1, "textformat.size.larger"),
                                                 (.heading2, "textformat.size"), (.checklist, "checklist"),
                                                 (.tag, "number"), (.link, "link")]
        return items.compactMap { action, symbol in
            action.editorTool.map { TextMenuItem(title: action.title, symbol: symbol, combo: shortcuts.combo(for: action), tool: $0) }
        }
    }

    /// Shown on a note opened from the Trash.
    private var trashBar: some View {
        HStack(spacing: CNSpace.s3) {
            Image(systemName: "trash").foregroundStyle(CNColor.textSecondary)
            Text("This note is in the Trash.").cnTextStyle(.callout).foregroundStyle(CNColor.textPrimary)
            Spacer()
            Button("Put Back") { router.putBack(noteID, in: store) }
                .buttonStyle(.plain).cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText)
                .frame(minHeight: CNSpace.minTarget)
        }
        .padding(.horizontal, CNSpace.s4)
        .background(RoundedRectangle(cornerRadius: CNRadius.lg).fill(CNColor.bgSubtle))
    }

    private func manageSharing(_ note: Note) {
        showsShare = false
        guard let space = note.space else { return }
        router.managingSharing = ManagedSpace(space: space, noteID: note.id)
    }

    // MARK: Header

    /// Undo / Redo, for when there's no keyboard shortcut at hand (always visible, dimmed when there's nothing to do).
    private var undoButtons: some View {
        HStack(spacing: 0) {
            historyButton("Undo", symbol: "arrow.uturn.backward", enabled: history.canUndo) { history.undo() }
            historyButton("Redo", symbol: "arrow.uturn.forward", enabled: history.canRedo) { history.redo() }
        }
        .onAppear(perform: startHistory)
    }

    private func historyButton(_ title: String, symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
                .foregroundStyle(enabled ? CNColor.accentDefault : CNColor.textTertiary.opacity(0.5))
                .frame(width: CNSpace.minTarget, height: CNSpace.minTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(title)
        .help(title == "Undo" ? "Undo (⌘Z)" : "Redo (⇧⌘Z)")
    }

    /// The history starts from the note as it is when opened, and puts snapshots back through the store.
    private func startHistory() {
        guard history.apply == nil, let note = store.note(noteID) else { return }
        history.record(note.body, selection: NSRange(location: (note.body as NSString).length, length: 0), title: note.title)
        history.apply = { [store, noteID] snapshot in
            store.update(noteID) { $0.body = snapshot.text; $0.title = snapshot.title }
            bodySelection = snapshot.selection
        }
    }

    private var navBar: some View {
        HStack(spacing: CNSpace.s4) {
            BackLink(title: router.showsGarden ? "Knowledge garden" : router.filter.shortTitle) { router.closeNote() }
            Spacer()
            if let note = store.note(noteID), let sharing = store.sharing(for: note) {
                Button { manageSharing(note) } label: { AvatarStack(sharing.people.prefix(4).map(\.participant)) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Shared with \(sharing.people.count) people")
                    .accessibilityHint("Opens sharing settings")
            }
            undoButtons
            Button { showsShare = true } label: {
                Image(systemName: "square.and.arrow.up").font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(CNColor.accentDefault)
                    .frame(width: CNSpace.minTarget, height: CNSpace.minTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Share")
            .popover(isPresented: $showsShare, arrowEdge: .top) {
                SharePopover(noteID: noteID, onShared: { _, added in
                    justShared = added
                }, onManage: { if let note = store.note(noteID) { manageSharing(note) } })
                .presentationCompactAdaptation(.popover)
            }
            Menu {
                Button("New Note", systemImage: "square.and.pencil") { router.newNote(in: store) }
                Button("Add PDF…", systemImage: "doc.badge.plus") { showsPDFImporter = true }
                Divider()
                Button("Share…", systemImage: "square.and.arrow.up") { showsShare = true }
                if let note = store.note(noteID), note.space != nil, store.sharing(for: note) != nil {
                    Button("Manage Sharing…", systemImage: "person.2") { manageSharing(note) }
                }
                Divider()
                Button(store.note(noteID)?.trashed == nil ? "Move to Trash" : "Delete Immediately",
                       systemImage: "trash", role: .destructive) { router.delete(noteID, in: store) }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(CNColor.accentDefault)
                    .frame(width: CNSpace.minTarget, height: CNSpace.minTarget)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("More")
        }
    }

    private func dateLine(_ note: Note) -> some View {
        Text(note.created.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
             + "  " + note.created.formatted(date: .omitted, time: .shortened))
            .cnTextStyle(.footnote).foregroundStyle(CNColor.textTertiary)
            .frame(minHeight: 22)
    }

    // MARK: Title + body

    @ViewBuilder private var titleField: some View {
        #if os(iOS)
        TitleTextView(text: store.note(noteID)?.title ?? "", onChange: { titleBinding.wrappedValue = $0 },
                      focusToken: titleFocusToken, undoManager: history.undoManager, design: typography.headingFont) {
            bodyFocusToken += 1
        }
        #else
        TextField("Title", text: titleBinding, axis: .vertical)
            .textFieldStyle(.plain)
            .cnTextStyle(.h1)
            .fontDesign(typography.headingFont.design)
            .foregroundStyle(CNColor.textPrimary)
            .focused($focus, equals: .title)
            .onSubmit { focus = nil; bodyFocusToken += 1 }
            // The title field would otherwise undo only its own typing.
            .onKeyPress(characters: ["z", "Z"], phases: .down) { press in
                guard press.modifiers.contains(.command) else { return .ignored }
                if press.modifiers.contains(.shift) { history.redo() } else { history.undo() }
                return .handled
            }
            .accessibilityLabel("Title")
        #endif
    }

    private func bodyEditor(_ note: Note) -> some View {
        NoteTextView(
            text: note.body,
            selection: $bodySelection,
            focusToken: bodyFocusToken,
            reveal: router.reveal?.noteID == noteID ? router.reveal : nil,
            undoManager: history.undoManager,
            style: NoteTextStyle(typography: typography, tagColors: store.tagColors),
            tagColor: { store.color(for: $0) },
            quoteColor: { store.note(noteID)?.highlightColor(forQuote: $0) },
            onChange: { text in
                store.update(noteID) { $0.body = text }
                history.record(text, selection: bodySelection, title: store.note(noteID)?.title ?? "")
            },
            onFocusChange: { bodyFocused = $0 },
            onPDFTargeted: { isDropTargeted = $0 },
            onDropPDFProviders: { PDFImport.providers($0, router: router, onImport: addPDFs) },
            onDropPDFFiles: { PDFImport.files($0, router: router, onImport: addPDFs) },
            formatMenu: formatMenu,
            onTool: apply,
            onAutocomplete: { ac in
                if ac?.query != autocomplete?.query || ac?.kind != autocomplete?.kind { suggestionIndex = 0; suggestionMoved = false }
                autocomplete = ac
            },
            onAutocompleteAccept: {
                guard !suggestions.isEmpty else { return false }
                accept(suggestions[min(suggestionIndex, suggestions.count - 1)])
                return true
            },
            onAutocompleteMove: { delta in
                let count = suggestions.count
                guard count > 0 else { return false }
                suggestionIndex = (min(suggestionIndex, count - 1) + delta + count) % count
                suggestionMoved = true
                return true
            },
            onAutocompleteReturn: {
                guard suggestionMoved, !suggestions.isEmpty else { return false }
                accept(suggestions[min(suggestionIndex, suggestions.count - 1)])
                return true
            },
            onOpenLink: { link in
                if let cite = Synthesis.parseCitationLink(link) { openSource(title: cite.title, quote: cite.quote) }
                else { router.openLink(title: link, from: noteID, in: store) }
            },
            onLiveQuote: { link in
                if let jump = LiveQuoteJump(link: link, in: store.note(noteID)?.transcript ?? []) { liveQuoteJump = jump }
                else if let place = LiveQuote.page(forLink: link) {
                    // A coded PDF quote: open its PDF at that page.
                    let pdfs = store.note(noteID)?.attachments ?? []
                    if let pdf = pdfs.first(where: { ($0.zotero?.citation ?? $0.title) == place.source }) ?? (pdfs.count == 1 ? pdfs.first : nil) {
                        router.openPDF(pdf.id, in: noteID, page: place.page)
                    } else {
                        router.showToast(Toast(.neutral, "“\(place.source)” isn't attached to this note"))
                    }
                }
                else { router.showToast(Toast(.neutral, "This quote's session isn't this note")) }
            },
            // ↑ on the first line, or Delete at the very start, goes back up into the title.
            onExitTop: { focus = .title; titleFocusToken += 1 },
            selectedImage: selectedImage,
            onImage: { name in
                selectedImage = name
                if name != nil { showsAllTools = false }
            },
            onPasteImage: addImage
        )
        .liveQuoteJump($liveQuoteJump) { line in router.openSession(noteID, at: line.start) }
        .overlay(alignment: .topLeading) {
            if note.body.isEmpty {
                Text("Start typing. Add a #tag anywhere to file this note.")
                    .font(.system(size: reader.fontSize, design: .rounded))
                    .foregroundStyle(CNColor.textTertiary)
                    .padding(.top, NoteTextView.textOrigin.y).padding(.leading, NoteTextView.textOrigin.x)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, -9) // line fragment padding + inset leave room for tag chips; keep text aligned with the title
        .overlay(alignment: .topLeading) {
            if let ac = autocomplete, !suggestions.isEmpty {
                suggestionPopup(ac)
                    .offset(x: max(0, ac.caret.minX - 12), y: ac.caret.maxY + 6)
                    .transition(.opacity)
            }
        }
    }

    // MARK: Attachments (L2)

    @ViewBuilder private func attachments(_ note: Note) -> some View {
        if !note.attachments.isEmpty {
            VStack(alignment: .leading, spacing: CNSpace.s3) {
                ForEach(note.attachments) { attachment in
                    AttachmentView(attachment: attachment, noteID: noteID, showsChoice: router.justAdded == attachment.id)
                }
            }
            .cnAnimation(CNMotion.standard(), value: router.justAdded)
            .cnAnimation(CNMotion.standard(), value: note.attachments)
        }
    }

    private func addPDFs(_ added: [Attachment]) {
        store.attach(added, to: noteID)
        router.justAdded = added.last?.id
        let message = added.count == 1 ? "PDF added  \(added[0].title)" : "\(added.count) PDFs added"
        router.showToast(Toast(.success, message))
    }

    /// Title edits go into the note's undo history.
    /// The title is read here, while the editor draws, so SwiftUI redraws the title field when undo changes it.
    private var titleBinding: Binding<String> {
        let title = store.note(noteID)?.title ?? ""
        return Binding(
            get: { title },
            set: { value in
                if PasteMarkdown.hasLineBreak(value) { return pasteIntoTitle(value) }
                store.update(noteID) { $0.title = value }
                if let body = store.note(noteID)?.body { history.record(body, selection: bodySelection, title: value) }
            }
        )
    }

    /// A quote's source was clicked: open that note at the quoted passage.
    private func openSource(title: String, quote: String) {
        guard let source = Synthesis.source(ofQuote: quote, citation: title, in: store) else {
            router.showToast(Toast(.neutral, "Couldn't find “\(title)”"))
            return
        }
        if let range = source.range { router.open(source.note, store: store, revealing: range) }
        else { router.open(source.note, store: store) }
    }

    /// Several lines pasted into the title: the first line is the title, the rest goes at the top of the note
    /// (as Markdown, so headings and tables keep their shape) with the caret after it.
    private func pasteIntoTitle(_ value: String) {
        let split = PasteMarkdown.splitTitle(value)
        var rest = PasteMarkdown.tableize(PasteMarkdown.normalizeTables(split.rest))
        // The title field only gets plain text; if the clipboard has rich text for the same words, use that.
        if let plain = PasteboardReader.plainString().map(PasteMarkdown.normalizeNewlines),
           PasteMarkdown.normalizeNewlines(value).contains(plain.trimmingCharacters(in: .whitespacesAndNewlines)),
           let markdown = PasteboardReader.markdown() {
            rest = PasteMarkdown.splitTitle(markdown).rest
        }
        let oldBody = store.note(noteID)?.body ?? ""
        let body = rest.isEmpty ? oldBody : oldBody.isEmpty ? rest : rest + "\n\n" + oldBody
        store.update(noteID) { $0.title = split.title; $0.body = body }
        bodySelection = NSRange(location: (rest as NSString).length, length: 0)
        history.record(body, selection: bodySelection, title: split.title, newStep: true)
        #if os(macOS)
        focus = nil
        #endif
        bodyFocusToken += 1
    }

    private func binding(_ keyPath: WritableKeyPath<Note, String>) -> Binding<String> {
        Binding(
            get: { store.note(noteID)?[keyPath: keyPath] ?? "" },
            set: { value in store.update(noteID) { $0[keyPath: keyPath] = value } }
        )
    }

    // MARK: Tools

    /// Current body selection as UTF-16 offsets; the end of the text when there's none yet.
    private func selectedRange(in text: String) -> Range<Int> {
        let count = text.utf16.count
        guard bodySelection.location != NSNotFound else { return count..<count }
        let lower = min(max(0, bodySelection.location), count)
        let upper = min(max(lower, bodySelection.location + bodySelection.length), count)
        return lower..<upper
    }

    private func currentHeadingLevel(_ text: String) -> Int? {
        guard bodyFocused else { return nil }
        return TextEditing.headingLevel(in: text, at: selectedRange(in: text).lowerBound)
    }

    /// A menu command or keyboard shortcut (see Commands.swift).
    private func run(_ tool: EditorTool) {
        switch tool {
        case .toggleCheckbox: toggleCheckbox()
        case .toggleToolbar: toolbarHidden.toggle(); showsAllTools = false
        case .undo: history.undo()
        case .redo: history.redo()
        default: apply(tool)
        }
    }

    private func apply(_ tool: EditorTool) {
        guard let text = store.note(noteID)?.body else { return }
        let range = selectedRange(in: text)
        let edit: TextEdit?
        switch tool {
        case .heading(let level):
            let current = TextEditing.headingLevel(in: text, at: range.lowerBound)
            let target = level ?? current
            edit = target.map { TextEditing.setLinePrefix(TextEditing.headingPrefixes[$0 - 1], in: text, selection: range) }
        case .bold: edit = TextEditing.wrap(text, selection: range, marker: "**")
        case .italic: edit = TextEditing.wrap(text, selection: range, marker: "_")
        case .checklist: edit = TextEditing.setLinePrefix("- [ ] ", in: text, selection: range)
        case .underline: edit = TextEditing.wrap(text, selection: range, marker: "++")
        case .strikethrough: edit = TextEditing.wrap(text, selection: range, marker: "~~")
        case .highlight: edit = TextEditing.wrap(text, selection: range, marker: "==")
        case .code: edit = TextEditing.wrap(text, selection: range, marker: "`")
        case .bulletList: edit = TextEditing.setLinePrefix("- ", in: text, selection: range)
        case .numberedList: edit = TextEditing.setLinePrefix(TextEditing.numberedPrefix(in: text, selection: range), in: text, selection: range)
        case .quote: edit = TextEditing.setLinePrefix("> ", in: text, selection: range)
        case .date: edit = TextEditing.insert(Date.now.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()), in: text, selection: range)
        case .webLink:
            // "[selected words](|)": the caret waits where the address goes.
            let ns = text as NSString
            let label = range.isEmpty ? "link" : ns.substring(with: NSRange(range))
            let insert = "[\(label)]()"
            var e = TextEditing.insert(insert, in: text, selection: range)
            e.selection = (e.selection.lowerBound - 1)..<(e.selection.lowerBound - 1)
            edit = e
        case .tag:
            let needsSpace = range.lowerBound > 0
                && !((text as NSString).substring(with: NSRange(location: range.lowerBound - 1, length: 1))
                     .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            edit = TextEditing.insert(needsSpace ? " #" : "#", in: text, selection: range)
        case .link:
            var e = TextEditing.insert("[[]]", in: text, selection: range)
            e.selection = (e.selection.lowerBound - 2)..<(e.selection.lowerBound - 2)
            edit = e
        case .table:
            let lead = range.lowerBound == 0 ? "" : "\n\n"
            edit = TextEditing.insert(lead + "| Column | Column |\n| --- | --- |\n|  |  |\n", in: text, selection: range)
        case .pdf:
            showsPDFImporter = true
            edit = nil
        case .toggleCheckbox, .toggleToolbar, .undo, .redo:
            run(tool)
            edit = nil
        case .captions:
            if router.liveSessionID == nil { router.showsStartSession = true }
            edit = nil
        case .image:
            #if os(macOS)
            if PasteboardReader.hasImage { showsImageSources = true } else { showsImageImporter = true }
            #else
            showsImageSources = true
            #endif
            edit = nil
        }
        if let edit { commit(edit) }
    }

    // MARK: Images (L4, L5)

    /// Saves the picture (scaled down) and puts it on its own line at the caret.
    private func addImage(_ data: Data) {
        addingImage = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { Result { try NoteImages.save(data) } }.value
            addingImage = false
            switch result {
            case .success(let name):
                guard let text = store.note(noteID)?.body else { return }
                commit(NoteImages.insert(name, in: text, selection: selectedRange(in: text)))
                router.showToast(Toast(.success, "Image added"))
            case .failure(let error):
                router.showToast(Toast(.error, (error as? NoteImageError)?.localizedDescription ?? NoteImageError.unreadable.localizedDescription))
            }
        }
    }

    private func pasteImage() {
        if let data = PasteboardReader.imageData() { addImage(data) }
    }

    private func copyImage(_ name: String) {
        guard let url = NoteImages.url(name), let data = try? Data(contentsOf: url) else { return }
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(data, forType: name.hasSuffix(".png") ? .png : .init("public.jpeg"))
        #else
        UIPasteboard.general.setData(data, forPasteboardType: name.hasSuffix(".png") ? "public.png" : "public.jpeg")
        #endif
        router.showToast(Toast(.success, "Image copied"))
    }

    /// Text (OCR): the words in the picture go under it, as plain lines you can edit.
    private func readText(in name: String) {
        readingImage = true
        Task {
            let lines = await NoteImages.recognizeText(name)
            readingImage = false
            guard !lines.isEmpty else { router.showToast(Toast(.neutral, "No text found in this image")); return }
            guard let text = store.note(noteID)?.body, let out = NoteImages.insertBelow(name, lines: lines, in: text) else { return }
            commit(TextEdit(text: out, selection: selectedRange(in: text)))
            selectedImage = nil
            router.showToast(Toast(.success, "Added \(lines.count) line\(lines.count == 1 ? "" : "s") of text"))
        }
    }

    /// Takes the image out of the note (undo brings it back; the file stays until the note is deleted).
    private func deleteImage(_ name: String) {
        guard let text = store.note(noteID)?.body, let out = NoteImages.remove(name, from: text) else { return }
        selectedImage = nil
        let caret = min(selectedRange(in: text).lowerBound, (out as NSString).length)
        commit(TextEdit(text: out, selection: caret..<caret))
    }

    private func toggleCheckbox() {
        guard let text = store.note(noteID)?.body else { return }
        let range = selectedRange(in: text)
        if let out = TextEditing.toggleCheckbox(in: text, at: range.lowerBound) {
            commit(TextEdit(text: out, selection: range))
        }
    }

    private func commit(_ edit: TextEdit) {
        store.update(noteID) { $0.body = edit.text }
        bodySelection = NSRange(location: edit.selection.lowerBound, length: edit.selection.count)
        history.record(edit.text, selection: bodySelection, title: store.note(noteID)?.title ?? "", newStep: true)
        focus = nil
        bodyFocusToken += 1
    }
}
