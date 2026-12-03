//  LibraryView.swift
//  B1 Library / B2 Tag view: H1 title, then notes as rows separated by dividers.

import SwiftUI
import CaptionNotesUI

struct LibraryView: View {
    let filter: LibraryFilter
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router
    @State private var isDropTargeted = false
    @State private var showsPDFImporter = false
    /// On a tag's page: only the parts of notes tagged with it ("Tagged parts"), instead of whole notes.
    @AppStorage("tag.showsTaggedParts") private var showsTaggedParts = false

    var body: some View {
        let notes = store.notes(in: filter)
        ScrollView {
            ReadingColumn {
                VStack(alignment: .leading, spacing: CNSpace.s2) {
                    HStack(alignment: .center) {
                        LibraryTitle(filter: filter)
                        Spacer()
                        if filter == .all {
                            Button { router.showsNoteImport = true } label: {
                                Label("Import", systemImage: "square.and.arrow.down")
                                    .cnTextStyle(.labelSmall).foregroundStyle(CNColor.textSecondary)
                                    .padding(.horizontal, CNSpace.s3).frame(minHeight: CNSpace.minTarget)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Add notes from Markdown, text or Bear files")
                        }
                        if case .tag(let tag) = filter, !notes.isEmpty {
                            HStack(spacing: CNSpace.s1) {
                                TaggedPartsButton(isOn: $showsTaggedParts, tag: tag)
                                Button { router.showGarden(for: tag) } label: {
                                    Label("Garden", systemImage: "leaf")
                                        .lineLimit(1).fixedSize()
                                        .cnTextStyle(.labelSmall).foregroundStyle(CNColor.textSecondary)
                                        .padding(.horizontal, CNSpace.s3).frame(minHeight: 32)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help("See \(tag) and the tags under it as a garden")
                            }
                        }
                    }
                    if case .space(let space) = filter { SpaceSharingHeader(space: space) }
                    if filter == .trash, !notes.isEmpty { TrashHeader() }
                    if filter == .liveSessions { StartSessionCard() }
                    if notes.isEmpty, filter == .pdfs {
                        // U1: nothing here yet, so the add area is the whole screen's job.
                        AddPDFsBox(isTargeted: isDropTargeted) { showsPDFImporter = true }
                            .padding(.top, CNSpace.s2)
                    } else if notes.isEmpty {
                        EmptyLibrary(filter: filter).padding(.top, CNSpace.s2)
                    } else if case .tag(let tag) = filter, showsTaggedParts {
                        TaggedPartsList(groups: store.passages(taggedWithin: tag), tag: tag)
                    } else {
                        if filter == .pdfs {
                            Text("\(notes.count) PDF\(notes.count == 1 ? "" : "s")  Drop more anywhere on this list")
                                .cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
                        }
                        NoteList(notes: notes)
                    }
                }
                .padding(.top, Layout.columnTop)
                .padding(.bottom, CNSpace.s12)
            }
        }
        .overlay {
            // With PDFs already listed, dropping works on top of them; the empty PDFs view highlights its box instead.
            if isDropTargeted, !(filter == .pdfs && notes.isEmpty) {
                DropHighlight(message: filter == .pdfs ? "Drop to add  they’ll go to the top of this list"
                                                       : "Drop to make a note for each PDF")
            }
        }
        .cnAnimation(CNMotion.standard(), value: isDropTargeted)
        .environment(\.tagScope, openTag)
        .pdfDropTarget(isTargeted: $isDropTargeted, router: router, onImport: added)
        .pdfImporter(isPresented: $showsPDFImporter, router: router, onImport: added)
    }

    /// The tag whose page this is.
    private var openTag: String? { if case .tag(let tag) = filter { tag } else { nil } }

    private func added(_ added: [Attachment]) {
        // A PDF dropped on the library becomes its own note, filed where you dropped it.
        let target: LibraryFilter? = switch filter { case .tag, .space: filter; default: nil }
        let ids = added.map { store.createNote(with: $0, in: target) }
        // In the PDFs list, stay put: the new ones show at the top. Elsewhere a single PDF opens.
        if filter != .pdfs, ids.count == 1, let id = ids.first {
            router.open(id, store: store)
            router.justAdded = added.first?.id
        }
        router.showToast(Toast(.success, ids.count == 1 ? "PDF added  \(added[0].title)" : "\(ids.count) PDFs added"))
    }
}

/// U1 "Add PDFs" area (empty PDFs view): drop here or choose from Files. Turns blue while a PDF is over it (U2).
struct AddPDFsBox: View {
    let isTargeted: Bool
    let choose: () -> Void

    var body: some View {
        HStack(spacing: CNSpace.s3) {
            Image(systemName: isTargeted ? "arrow.down" : "doc.badge.plus")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(isTargeted ? CNColor.textOnAccent : CNColor.accentDefault)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: CNRadius.md)
                    .fill(isTargeted ? CNColor.accentDefault : CNColor.bgSurface))
            VStack(alignment: .leading, spacing: 2) {
                Text(isTargeted ? "Drop to add PDFs" : "Add PDFs")
                    .cnTextStyle(.bodyEmphasis)
                    .foregroundStyle(isTargeted ? CNColor.accentText : CNColor.textPrimary)
                Text(isTargeted ? "Each one becomes a note in this list" : "Drag PDFs here, or choose from Files")
                    .cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
            }
            Spacer()
            if !isTargeted {
                Button("Choose", action: choose)
                    .buttonStyle(.plain)
                    .cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText)
                    .padding(.horizontal, CNSpace.s4).frame(minHeight: CNSpace.minTarget)
                    .background(RoundedRectangle(cornerRadius: CNRadius.md).fill(CNColor.bgSurface))
                    .overlay(RoundedRectangle(cornerRadius: CNRadius.md).strokeBorder(CNColor.borderDefault, lineWidth: 1))
                    .accessibilityLabel("Choose PDFs from Files")
            }
        }
        .padding(CNSpace.s4)
        .frame(minHeight: 96)
        .background(RoundedRectangle(cornerRadius: CNRadius.lg, style: .continuous)
            .fill(isTargeted ? CNColor.accentSubtle : CNColor.bgSubtle))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.lg, style: .continuous)
            .strokeBorder(isTargeted ? CNColor.borderFocus : CNColor.borderStrong,
                          style: StrokeStyle(lineWidth: isTargeted ? 2 : 1.5, dash: [6, 5])))
        .cnAnimation(CNMotion.standard(), value: isTargeted)
        .accessibilityElement(children: .contain)
    }
}

/// H1 title. Tag views show the tag's name with its (colored) icon instead of "#name".
struct LibraryTitle: View {
    let filter: LibraryFilter
    @Environment(NoteStore.self) private var store

    var body: some View {
        HStack(spacing: CNSpace.s2) {
            if case .tag(let tag) = filter {
                Image(systemName: filter.symbol)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(store.color(for: tag)?.color ?? CNColor.textTertiary)
                    .accessibilityHidden(true)
                // The icon is the "#".
                Text(TagLabel.short(tag, within: tag).dropFirst()).cnTextStyle(.h1).foregroundStyle(CNColor.textPrimary)
                    .help(tag)
            } else {
                Text(filter.title).cnTextStyle(.h1).foregroundStyle(CNColor.textPrimary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(filter.accessibilityTitle)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Notes as full-width rows with a hairline divider between them.
struct NoteList: View {
    let notes: [Note]

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(notes) { note in
                NoteCellButton(note: note)
                if note.id != notes.last?.id {
                    Rectangle().fill(CNColor.borderDefault).frame(height: 1)
                }
            }
        }
    }
}

/// Note Cell row with press feedback (scale 0.98, 100ms), open on tap and a context menu.
/// The menu offers the same commands as the keyboard (with their shortcuts), not a long list of extras.
struct NoteCellButton: View {
    let note: Note
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(ShortcutStore.self) private var shortcuts

    var body: some View {
        Button { router.open(note.id, store: store) } label: {
            NoteCell(note.cellModel(color: store.color(for:)), style: .row)
        }
        .buttonStyle(PressScaleStyle())
        .draggable(dragPayload()) {
            // A small plain card while dragging, not the highlighted row.
            Label(note.displayTitle, systemImage: "note.text")
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(CNColor.textPrimary)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8).fill(CNColor.bgSurface))
        }
        .contextMenu {
            Button("Open") { router.open(note.id, store: store) }
                .keyboardShortcut(.return, modifiers: [])
            Button("Copy") {
                Pasteboard.copy(NoteExport.markdown(note))
                router.showToast(Toast(.success, "Copied “\(note.displayTitle)”"))
            }
            .keyboardShortcut("c")
            Divider()
            if note.trashed != nil {
                Button("Put Back") { router.putBack(note.id, in: store) }
                Button("Delete Immediately", role: .destructive) { router.delete(note.id, in: store) }
                    .keyboardShortcut(shortcuts.shortcut(for: .deleteNote))
            } else {
                Button("Move to Trash", role: .destructive) { router.delete(note.id, in: store) }
                    .keyboardShortcut(shortcuts.shortcut(for: .deleteNote))
            }
        }
        .accessibilityHint("Opens the note")
    }
}

extension NoteCellButton {
    /// Runs when the drag starts: remembers the note for sidebar drops, and carries a link for text drops.
    private func dragPayload() -> String {
        router.draggedNoteID = note.id
        return "[[\(note.displayTitle)]]"
    }
}

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? CNColor.bgSubtle : .clear)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .cnAnimation(.easeOut(duration: CNMotion.instant), value: configuration.isPressed)
    }
}

struct EmptyLibrary: View {
    let filter: LibraryFilter
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router

    private var message: (title: String, body: String) {
        switch filter {
        case .today: ("Nothing yet today", "Start a note and it shows up here.")
        case .annotations: ("No annotations yet", "Highlights from PDFs and captions will collect here.")
        case .liveSessions: ("No live sessions yet", "Start one above. Captions are saved with the session’s note.")
        case .pdfs: ("No PDFs yet", "Paste or drop a PDF into a note to add it.")
        case .todos: ("No open to-dos", "Type [ ] in any note to add one.")
        case .tag(let t): ("Nothing tagged \(TagLabel.short(t))", "Add \(t) anywhere in a note to file it here.")
        case .trash: ("Trash is empty", "Deleted notes stay here for \(NoteStore.trashDays) days, so you can put them back.")
        default: ("No notes yet", "Start a note to fill your library. Add a #tag anywhere to file it.")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CNSpace.s3) {
            Text(message.title).cnTextStyle(.h4).foregroundStyle(CNColor.textPrimary)
            Text(message.body).cnTextStyle(.callout).foregroundStyle(CNColor.textSecondary)
            if filter != .trash && filter != .liveSessions {
                CNButton("New note", style: .secondary) { router.newNote(in: store) }
                    .frame(maxWidth: 240)
            }
        }
        .padding(.vertical, CNSpace.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension LibraryFilter {
    var accessibilityTitle: String {
        if case .tag(let tag) = self { "Tag \(tag.dropFirst())" } else { title }
    }
}

/// Under a shared space's title: who it's shared with, and Manage sharing (S3).
struct SpaceSharingHeader: View {
    let space: String
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        if let sharing = store.spaceSharing[space] {
            HStack(spacing: CNSpace.s3) {
                AvatarStack(sharing.people.prefix(5).map(\.participant))
                Text("Shared  \(sharing.people.count) people").cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
                Spacer()
                Button("Manage sharing") { router.managingSharing = ManagedSpace(space: space) }
                    .buttonStyle(.plain).cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText)
                    .frame(minHeight: CNSpace.minTarget)
            }
            .padding(.bottom, CNSpace.s2)
        }
    }
}

/// Top of the Trash: how long notes stay, and Empty Trash.
struct TrashHeader: View {
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        HStack(spacing: CNSpace.s3) {
            Text("Notes here are deleted after \(NoteStore.trashDays) days. \(InputWords.secondaryClick.prefix(1).uppercased() + InputWords.secondaryClick.dropFirst()) one to put it back.")
                .cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
            Spacer()
            Button("Empty Trash", role: .destructive) { router.emptyTrash(in: store) }
                .buttonStyle(.plain).cnTextStyle(.labelSmall).foregroundStyle(CNColor.errorText)
                .frame(minHeight: CNSpace.minTarget)
        }
        .padding(.bottom, CNSpace.s2)
    }
}
