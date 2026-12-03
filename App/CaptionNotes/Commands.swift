//  Commands.swift
//  Menu bar commands (Mac) and the keyboard shortcut list (iPad: hold ⌘). Every shortcut comes from
//  ShortcutStore, so changing one in Settings › Keyboard Shortcuts changes the menu right away.

import SwiftUI

struct AppCommands: Commands {
    let store: NoteStore
    let router: Router
    let shortcuts: ShortcutStore

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            command(.newNote) { router.newNote(in: store) }
            Button("Import Notes…") { router.showsNoteImport = true }
            command(.addPDF) { router.send(.pdf) }
            command(.startLiveSession) { router.showsStartSession = true }
                .disabled(router.liveSessionID != nil)
            #if os(macOS)
            Divider()
            Button("Import from Zotero…") { router.showsZoteroImport = true }
                .keyboardShortcut("i", modifiers: [.command, .shift])
                .disabled(DemoMode.isOn)
            Button("Sync with Zotero") { router.syncZotero(store: store) }
                .disabled(DemoMode.isOn)
            Divider()
            #endif
            Button("Share…") { router.shareRequest = UUID() }
                .disabled(router.openNoteID == nil || router.readingPDF != nil)
            Divider()
            command(.deleteNote) { if let id = router.openNoteID { router.delete(id, in: store) } }
        }
        // ⌘Z / ⇧⌘Z step through the open note's history wherever the cursor is (title, body or nowhere),
        // including toolbar edits the system's own undo can't see. Elsewhere (live session notes, search) they
        // do the system's undo. Both are reserved in ShortcutStore.
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { router.undo() }
                .keyboardShortcut("z", modifiers: .command)
            Button("Redo") { router.undo(redo: true) }
                .keyboardShortcut("z", modifiers: [.command, .shift])
        }
        #if os(iOS)
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { router.showsSettings = true }.keyboardShortcut(",")
        }
        #endif
        CommandGroup(after: .textEditing) {
            command(.search) {
                if router.readingPDF != nil { router.send(ReaderAction.find) } else { router.startSearch() }
            }
        }
        // Replaces the system sidebar item: iPadOS adds its own "Show Sidebar" (⌃⌘S) while the sidebar is hidden,
        // and two commands on one shortcut stop the app.
        CommandGroup(replacing: .sidebar) {
            command(.toggleSidebar) { router.toggleSidebar() }
            command(.toggleToolbar) { router.send(.toggleToolbar) }
            command(.readerNotes) { router.send(ReaderAction.toggleNotes) }
            Divider()
            command(.zoomIn) { router.send(ReaderAction.zoomIn) }
            command(.zoomOut) { router.send(ReaderAction.zoomOut) }
            Divider()
        }
        CommandMenu("Go") {
            command(.back) {
                if router.readingPDF != nil { router.send(ReaderAction.back) } else { router.closeNote() }
            }
            .disabled(router.openNoteID == nil)
            command(.previousAnnotation) { router.send(ReaderAction.previousAnnotation) }
            command(.nextAnnotation) { router.send(ReaderAction.nextAnnotation) }
            Divider()
            ForEach(ShortcutAction.Section.navigation.actions) { action in
                command(action) { if let f = action.filter { router.go(to: f) } }
            }
        }
        CommandMenu("Format") {
            ForEach([ShortcutAction.bold, .italic]) { a in editorCommand(a) }
            Divider()
            ForEach([ShortcutAction.heading1, .heading2, .heading3, .heading4]) { a in editorCommand(a) }
            Divider()
            ForEach([ShortcutAction.checklist, .toggleCheckbox, .tag, .link, .table]) { a in editorCommand(a) }

        }
    }

    private func command(_ action: ShortcutAction, perform: @escaping () -> Void) -> some View {
        Button(action.title, action: perform)
            .keyboardShortcut(shortcuts.shortcut(for: action))
            .disabled((action.needsOpenNote && router.openNoteID == nil) || (action.needsPDF && router.readingPDF == nil))
    }

    private func editorCommand(_ action: ShortcutAction) -> some View {
        command(action) { if let tool = action.editorTool { router.send(tool) } }
    }
}
