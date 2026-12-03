//  Router.swift
//  Navigation state for one window: sidebar selection, the open note, search, and the toast.

import SwiftUI
import CaptionNotesUI

struct EditorCommand: Equatable {
    let id = UUID()
    let tool: EditorTool
}

/// What the menu bar or a shortcut asks the PDF Reader to do.
enum ReaderAction: Equatable {
    /// Esc: closes Find or the open editor first, then the reader.
    case back, find, toggleNotes, previousAnnotation, nextAnnotation, zoomIn, zoomOut
}

/// Open a note scrolled to a passage, which flashes briefly (from the garden or a tag's passages).
struct TextReveal: Equatable {
    let id = UUID()
    let noteID: Note.ID
    /// UTF-16 range in the note body.
    let range: NSRange
}

struct ReaderCommand: Equatable {
    let id = UUID()
    let action: ReaderAction
}

@MainActor @Observable
final class Router {
    var filter: LibraryFilter = .today {
        didSet { if filter != oldValue { closeNote() } }
    }
    private(set) var openNoteID: Note.ID?
    /// PDF open in the reader, on top of its note.
    private(set) var readingPDF: Attachment.ID?
    /// The PDF that was just added to the open note; the editor shows "Show as" under it.
    var justAdded: Attachment.ID?
    /// S7 Manage sharing sheet: the shared space, and a note to send along with new invites.
    var managingSharing: ManagedSpace?
    /// The note being dragged from a list. The drag carries "[[Title]]" (a link if it lands in text);
    /// sidebar rows use this to know which note it is.
    var draggedNoteID: Note.ID?
    /// C1 Start captions sheet.
    var showsStartSession = false
    /// The live session on screen (C2): captions on the left, its note on the right.
    var liveSessionID: Note.ID?
    /// A saved session open for review: marks · transcript with its recording · notes.
    var reviewingSessionID: Note.ID?
    /// File › Share… (⇧⌘S is Save As on Mac, so it has no shortcut); the open note's editor shows the popover.
    var shareRequest: UUID?
    var isSearching = false
    /// The knowledge garden is on screen (when no note is open). Opening a note from it and closing it comes back here.
    var showsGarden = false
    /// The tag group the garden is narrowed to ("#class"), or nil for every tag.
    var gardenScope: String?
    /// The passage to scroll to when the note opens.
    private(set) var reveal: TextReveal?
    /// Settings was asked for: iPad shows it as a sheet; on Mac, RootView opens the Settings window.
    var showsSettings = false
    /// File › Import from Zotero… (Mac).
    var showsZoteroImport = false
    var showsNoteImport = false
    /// A menu command or shortcut for the open note's editor (Bold, Heading 1…). The editor runs it.
    private(set) var editorCommand: EditorCommand?
    /// A menu command or shortcut for the PDF Reader. The reader runs it.
    private(set) var readerCommand: ReaderCommand?
    /// Bumped by the Show/Hide Sidebar command; RootView owns the sidebar's visibility.
    private(set) var sidebarToggleCount = 0
    var toast: Toast?
    /// Runs when the toast's action button (Undo) is tapped.
    private var toastAction: (() -> Void)?

    /// N1: open the app and you're typing.
    private var didLaunch = false
    func launch(store: NoteStore) {
        guard !didLaunch else { return }
        didLaunch = true
        #if DEBUG
        // `-CNStartIn all|untagged` opens a library view instead of a new note (screenshots, UI tests).
        let args = ProcessInfo.processInfo.arguments
        // `-CNDemoPassage` adds a long note with a tagged paragraph near the end, then reveals it.
        if args.contains("-CNDemoPassage") {
            let id = store.create()
            let filler = (1...30).map { "Paragraph \($0) about cell structure, membranes and transport." }.joined(separator: "\n\n")
            store.update(id) { $0.title = "Long lecture notes"; $0.body = filler + "\n\nMitochondria fold their inner membrane into cristae to fit more ATP synthase. #class/bio/energy\n\nMore notes after." }
        }
        // `-CNDemoSynthesis` writes a synthesis for #class/bio, so its plant flowers.
        if args.contains("-CNDemoSynthesis") {
            if let group = store.passages(taggedWithin: "#class/bio").first, let passage = group.passages.first {
                store.quote(passage, from: group.note, inSynthesisOf: "#class/bio")
            }
            let id = store.synthesisID(for: "#class/bio")
            store.update(id) { $0.body += "Cells run on ATP; mitochondria are where most of it is made, and the folds are what make that efficient." }
        }
        // `-CNMockLive` (with `-CNMockData`) opens the mock library's live session. `-CNMockCaptions` streams its
        // captions into any session started from the Start captions sheet instead of listening to the mic.
        if args.contains("-CNMockLive"), let live = MockLibrary.current?.liveSession {
            self.store = store
            startLiveSession(named: live.title, tags: live.tags, in: store)
            return
        }
        if let i = args.firstIndex(of: "-CNLiveSession"), i + 1 < args.count {
            self.store = store
            startLiveSession(named: args[i + 1], tags: "#class/bio", in: store)
            return
        }
        // `-CNOpenTag <#tag>` opens that tag's page.
        if let i = args.firstIndex(of: "-CNOpenTag"), i + 1 < args.count { self.store = store; filter = .tag(args[i + 1]); return }
        // `-CNSettingsMic` opens Settings › Microphone.
        if args.contains("-CNSettingsMic") { showsSettings = true }
        if let i = args.firstIndex(of: "-CNTrashNote"), i + 1 < args.count,
           let note = store.notes.first(where: { $0.title == args[i + 1] }) { store.moveToTrash(note.id) }
        if let i = args.firstIndex(of: "-CNStartIn"), i + 1 < args.count {
            self.store = store
            let start = args[i + 1]
            filter = switch start { case "untagged": .untagged; case "pdfs": .pdfs; case "live": .liveSessions; case "trash": .trash; default: start.hasPrefix("#") ? .tag(start) : .all }
            showsGarden = start == "garden" || start.hasPrefix("garden#")
            if start.hasPrefix("garden#") { gardenScope = String(start.dropFirst("garden".count)) }
            return
        }
        // `-CNReviewSession "Title"` opens a saved session for review.
        if let i = args.firstIndex(of: "-CNReviewSession"), i + 1 < args.count,
           let note = store.notes.first(where: { $0.title == args[i + 1] }) {
            self.store = store
            if args.contains("-CNDemoMarks"), note.captionMarks.isEmpty, note.transcript.count >= 3 {
                let t = note.transcript
                store.updateMarks(note.id) { marks in
                    marks.append(CaptionMark(kind: .highlight, lineID: t[0].id, time: t[0].start, color: .peach, comment: "Dr. Reyes said this is on the midterm"))
                    marks.append(CaptionMark(kind: .moment, lineID: t[1].id, time: t[1].start, color: .yellow))
                    marks.append(CaptionMark(kind: .highlight, lineID: t[2].id, time: t[2].start,
                                             range: .init(location: 39, length: 12), color: .blue))
                }
            }
            reviewingSessionID = note.id
            return
        }
        // `-CNRevealPassage "#tag"` opens the tag's first passage, scrolled to and highlighted.
        if let i = args.firstIndex(of: "-CNRevealPassage"), i + 1 < args.count,
           let group = store.passages(taggedWithin: args[i + 1]).first(where: { $0.passages.contains { $0.scope != .note } }),
           let passage = group.passages.first(where: { $0.scope != .note }) {
            filter = .tag(args[i + 1])
            open(group.note.id, store: store, revealing: passage.range)
            return
        }
        if DemoMode.isOn { self.store = store; filter = .all; return }
        // `-CNOpenNote "Title"` opens that note.
        if let i = args.firstIndex(of: "-CNOpenNote"), i + 1 < args.count,
           let note = store.notes.first(where: { $0.title == args[i + 1] }) {
            filter = .all
            open(note.id, store: store)
            // `-CNOpenPDF` also opens its first PDF in the reader.
            if args.contains("-CNOpenPDF"), let pdf = note.attachments.first { openPDF(pdf.id, in: note.id) }
            return
        }
        #endif
        newNote(in: store)
    }

    // A store reference so closing a note can clean up empty ones.
    private weak var store: NoteStore?

    func newNote(in store: NoteStore) {
        self.store = store
        isSearching = false
        let target: LibraryFilter? = switch filter {
        case .tag, .space: filter
        default: nil
        }
        open(store.create(in: target), store: store)
    }

    func open(_ id: Note.ID, store: NoteStore) {
        self.store = store
        if let current = openNoteID, current != id {
            finishRename(of: current, in: store)
            store.discardIfEmpty(current)
        }
        if openNoteID != id { openedTitle = store.note(id)?.title ?? "" }
        openNoteID = id
        readingPDF = nil
        justAdded = nil
        if reviewingSessionID != id { reviewingSessionID = nil }
    }

    /// Open a note scrolled to `range` of its body, highlighted for a moment.
    func open(_ id: Note.ID, store: NoteStore, revealing range: NSRange) {
        open(id, store: store)
        reveal = TextReveal(noteID: id, range: range)
    }

    func closeNote() {
        if let id = openNoteID, let store {
            finishRename(of: id, in: store)
            store.discardIfEmpty(id)
        }
        openNoteID = nil
        readingPDF = nil
        justAdded = nil
        reviewingSessionID = nil
    }

    /// The page to open the next PDF at (a caption's "p. 12" link), used once by the reader.
    var pdfStartPage: Int?
    /// The session time to show when a session's review opens (a page's "said at the same time" link).
    var reviewStartTime: TimeInterval?

    func openPDF(_ attachmentID: Attachment.ID, in noteID: Note.ID, page: Int) {
        pdfStartPage = page
        reviewingSessionID = nil
        liveSessionID = nil
        openPDF(attachmentID, in: noteID)
    }

    /// Open a session's review at a moment.
    func openSession(_ id: Note.ID, at time: TimeInterval) {
        reviewStartTime = time
        readingPDF = nil
        if let store { open(id, store: store) }
        reviewingSessionID = id
    }

    func openPDF(_ attachmentID: Attachment.ID, in noteID: Note.ID) {
        if openNoteID != noteID, let store { open(noteID, store: store) }
        readingPDF = attachmentID
        justAdded = nil
    }

    func closePDF() { readingPDF = nil }

    /// Removing a PDF from a note is reversible, so it uses Undo instead of a confirm dialog.
    func removeAttachment(_ attachmentID: Attachment.ID, from noteID: Note.ID, in store: NoteStore) {
        guard let (removed, index) = store.removeAttachment(attachmentID, from: noteID) else { return }
        if justAdded == attachmentID { justAdded = nil }
        showToast(Toast(.undo, "PDF removed", actionTitle: "Undo")) { [weak store] in
            store?.restoreAttachment(removed, at: index, in: noteID)
        }
    }

    func send(_ tool: EditorTool) {
        guard openNoteID != nil else { return }
        editorCommand = EditorCommand(tool: tool)
    }

    func send(_ action: ReaderAction) {
        guard readingPDF != nil else { return }
        readerCommand = ReaderCommand(action: action)
    }

    func toggleSidebar() { sidebarToggleCount += 1 }

    /// The note editor is on screen (not a live session, session review or the PDF reader on top of it).
    var isEditingNote: Bool {
        openNoteID != nil && readingPDF == nil && liveSessionID == nil && reviewingSessionID == nil
    }

    /// ⌘Z / ⇧⌘Z: the open note's history in the editor; anywhere else, the system's undo for the focused text.
    func undo(redo: Bool = false) {
        if isEditingNote { send(redo ? .redo : .undo); return }
        let action = Selector(redo ? "redo:" : "undo:")
        #if os(macOS)
        NSApp.sendAction(action, to: nil, from: nil)
        #else
        UIApplication.shared.sendAction(action, to: nil, from: nil, for: nil)
        #endif
    }

    /// The knowledge garden: every tag, or only `tag` and the tags under it.
    func showGarden(for tag: String? = nil) {
        isSearching = false
        closeNote()
        gardenScope = tag
        showsGarden = true
    }

    /// Go to a library view from the menu or a shortcut (⌘1…⌘7).
    func go(to destination: LibraryFilter) {
        isSearching = false
        showsGarden = false
        if filter == destination { closeNote() } else { filter = destination }
    }

    func startSearch() {
        closeNote()
        showsGarden = false
        if case .all = filter {} else { filter = .all }
        isSearching = true
    }

    func showToast(_ toast: Toast, action: (() -> Void)? = nil) {
        self.toast = toast
        toastAction = action
    }

    func runToastAction() {
        toastAction?()
        toastAction = nil
    }

    /// Destructive actions use Undo instead of a confirm dialog (inline-first rule set).
    /// Delete Note moves it to the Trash (Undo puts it back). Notes already in the Trash are deleted for good.
    func delete(_ id: Note.ID, in store: NoteStore) {
        if openNoteID == id { openNoteID = nil; readingPDF = nil }
        if reviewingSessionID == id { reviewingSessionID = nil }
        if store.note(id)?.trashed != nil {
            guard let removed = store.delete(id) else { return }
            showToast(Toast(.undo, "Note deleted", actionTitle: "Undo")) { [weak store] in store?.restore(removed) }
            return
        }
        store.moveToTrash(id)
        showToast(Toast(.undo, "Moved to Trash", actionTitle: "Undo")) { [weak store] in store?.putBack(id) }
    }

    /// C1 → C2: make the session's note and show captions + notes.
    @discardableResult
    func startLiveSession(named name: String, tags: String, in store: NoteStore) -> Note.ID {
        let id = store.create()
        store.update(id) {
            $0.title = name.trimmingCharacters(in: .whitespaces).isEmpty ? "Live session" : name
            $0.kind = .liveSession(minutes: 0)
            if !tags.isEmpty { $0.body = "\n\n" + tags }
        }
        isSearching = false
        liveSessionID = id
        return id
    }

    /// Links from the widgets (Figma 09): captionnotes://new · todos · todo/new · pdfs · note/<id> · pdf/<note>/<pdf> · pdf-add/<note>/<pdf>
    func handle(url: URL, store: NoteStore) {
        guard url.scheme == WidgetLink.scheme, let host = url.host() else { return }
        self.store = store
        let parts = url.pathComponents.filter { $0 != "/" }
        let ids = parts.compactMap(UUID.init(uuidString:))
        isSearching = false
        switch host {
        case "new":
            if let open = openNoteID, store.note(open)?.isEmpty == true { return } // already on an empty note
            closeNote()
            go(to: .all)
            open(store.create(), store: store)
        case "todos":
            closeNote()
            go(to: .todos)
        case "todo" where parts.first == "new":
            closeNote()
            let id = store.create()
            store.update(id) { $0.body = "- [ ] " }
            open(id, store: store)
        case "pdfs":
            closeNote()
            go(to: .pdfs)
        case "note":
            guard let id = ids.first, store.note(id) != nil else { return showToast(Toast(.neutral, "That note isn’t here anymore")) }
            open(id, store: store)
        case "pdf", "pdf-add":
            guard ids.count == 2, let note = store.note(ids[0]),
                  let attachment = note.attachments.first(where: { $0.id == ids[1] }) else {
                return showToast(Toast(.neutral, "That PDF isn’t here anymore"))
            }
            if host == "pdf" {
                open(note.id, store: store)
                openPDF(attachment.id, in: note.id)
            } else {
                // "Add to note": a new note with the PDF as a preview card (L3), ready to write in.
                var copy = attachment
                copy.id = UUID()
                copy.display = .preview
                copy.annotations = []
                let id = store.createNote(with: copy)
                open(id, store: store)
                justAdded = copy.id
            }
        default:
            break
        }
    }

    /// The open note's title when it was opened, to tell on leaving whether it was renamed.
    private var openedTitle = ""

    /// Leaving a renamed note: links and quote sources that named its old title now name the new one.
    /// Skipped if another note still has the old title (the links may mean that one).
    func finishRename(of id: Note.ID, in store: NoteStore) {
        let old = openedTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        openedTitle = ""
        guard let note = store.note(id), note.trashed == nil else { return }
        let new = note.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !old.isEmpty, !new.isEmpty, old != new,
              !store.liveNotes.contains(where: { $0.id != id && $0.displayTitle.caseInsensitiveCompare(old) == .orderedSame })
        else { return }
        let changed = store.renameLinks(from: old, to: new, except: id)
        if changed > 0 { showToast(Toast(.success, "Updated links in \(changed) note\(changed == 1 ? "" : "s")")) }
    }

    /// The note a "[[Title]]" link names. The whole text first (a title can have "/" in it), then without
    /// "|nickname" or "/heading".
    func linkedNote(title: String, from source: Note.ID?, in store: NoteStore) -> Note? {
        NoteMarkup.linkCandidates(title).lazy.compactMap { name in
            store.liveNotes.first { $0.displayTitle.caseInsensitiveCompare(name) == .orderedSame && $0.id != source }
        }.first
    }

    /// Follow a "[[Title]]" link: open the note with that title, or make it if there isn't one.
    func openLink(title: String, from source: Note.ID?, in store: NoteStore) {
        let t = title.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        if let target = linkedNote(title: t, from: source, in: store) {
            open(target.id, store: store)
        } else {
            let id = store.create()
            let title = NoteMarkup.linkTitle(t)
            store.update(id) { $0.title = title }
            open(id, store: store)
            showToast(Toast(.success, "New note  \(title)"))
        }
    }

    /// Can a dragged note be dropped on this sidebar row?
    func canMove(to filter: LibraryFilter) -> Bool {
        switch filter { case .all, .tag, .space, .trash: true; default: false }
    }

    /// Drop a dragged note on a sidebar row: a tag tags it, a shared space moves it there, Trash trashes it,
    /// Notes puts it back from the Trash or out of a shared space. Undo restores it.
    @discardableResult
    func move(_ id: Note.ID, to filter: LibraryFilter, in store: NoteStore) -> Bool {
        guard let before = store.note(id) else { return false }
        let message: String
        switch filter {
        case .tag(let tag):
            guard before.trashed == nil, !before.tags.contains(where: { TagParser.tag($0, isWithin: tag) }) else { return false }
            store.addTag(tag, to: id)
            message = "Tagged \(tag)"
        case .space(let space):
            guard before.space != space else { return false }
            store.update(id, touch: false) { $0.space = space; $0.trashed = nil }
            message = "Moved to \(space)"
        case .trash:
            guard before.trashed == nil else { return false }
            if openNoteID == id { openNoteID = nil }
            store.moveToTrash(id)
            message = "Moved to Trash"
        case .all:
            if before.trashed != nil {
                store.putBack(id)
                message = "Put back"
            } else if let space = before.space {
                store.update(id, touch: false) { $0.space = nil }
                message = "Moved out of \(space)"
            } else {
                return false
            }
        default:
            return false
        }
        let moved = store.note(id)?.body
        showToast(Toast(.undo, "\(message)  \(before.displayTitle)", actionTitle: "Undo")) { [weak store] in
            // Only what the move changed, so anything typed since stays.
            store?.update(id, touch: false) { note in
                note.space = before.space
                note.trashed = before.trashed
                if let moved, note.body == moved { note.body = before.body }
            }
        }
        return true
    }

    func putBack(_ id: Note.ID, in store: NoteStore) {
        store.putBack(id)
        showToast(Toast(.success, "Put back  \(store.note(id)?.displayTitle ?? "Note")"))
    }

    func emptyTrash(in store: NoteStore) {
        if let id = openNoteID, store.note(id)?.trashed != nil { openNoteID = nil }
        let removed = store.emptyTrash()
        guard !removed.isEmpty else { return }
        showToast(Toast(.undo, "Trash emptied", actionTitle: "Undo")) { [weak store] in removed.forEach { store?.restore($0) } }
    }
}

struct ManagedSpace: Identifiable, Equatable {
    var space: String
    var noteID: Note.ID?
    var id: String { space }
}
