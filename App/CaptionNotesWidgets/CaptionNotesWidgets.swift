//  CaptionNotesWidgets.swift
//  Figma 09 Widgets, for the iPad Home Screen and the Mac desktop / Notification Center.
//  Reads the snapshot the app writes (WidgetShared); checking a to-do here updates the note in the app.

import WidgetKit
import SwiftUI
import AppIntents
import CaptionNotesUI

@main
struct CaptionNotesWidgetBundle: WidgetBundle {
    var body: some Widget {
        NewNoteWidget()
        TodoWidget()
        RecentPDFWidget()
    }
}

// MARK: - Timeline

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    /// No snapshot yet: the app hasn't run since the widget was added.
    var needsApp = false
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry { SnapshotEntry(date: .now, snapshot: .sample) }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(context.isPreview && WidgetShared.readSnapshot() == nil ? placeholder(in: context) : entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        // The app reloads timelines whenever notes change; refresh hourly anyway so "Added 9:41" stays right.
        completion(Timeline(entries: [entry()], policy: .after(.now.addingTimeInterval(3600))))
    }

    private func entry() -> SnapshotEntry {
        if let snapshot = WidgetShared.readSnapshot() { return SnapshotEntry(date: .now, snapshot: snapshot) }
        return SnapshotEntry(date: .now, snapshot: .empty, needsApp: true)
    }
}

/// Shown until the app has written its first snapshot.
struct OpenAppView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Garden").font(.system(size: 14, weight: .semibold)).foregroundStyle(CNColor.accentText)
            Spacer()
            Text("Open Garden once to show your notes here.")
                .font(.system(size: 12)).foregroundStyle(CNColor.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - New note (small)

struct NewNoteWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetShared.widgetKind.newNote, provider: SnapshotProvider()) { _ in
            NewNoteWidgetView()
                .widgetURL(WidgetLink.newNote)
                .containerBackground(CNColor.bgSurface, for: .widget)
        }
        .configurationDisplayName("New Note")
        .description("Start a note in one tap. It opens empty, ready to type.")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: - To-do (small, medium)

struct TodoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetShared.widgetKind.todo, provider: SnapshotProvider()) { entry in
            TodoWidgetEntryView(entry: entry)
                .containerBackground(CNColor.bgSurface, for: .widget)
        }
        .configurationDisplayName("To-do")
        .description("Check off to-dos from any note. Checking one here checks it in the note.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct TodoWidgetEntryView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if entry.needsApp {
            OpenAppView().widgetURL(WidgetLink.todos)
        } else {
            let size: WidgetSize = family == .systemSmall ? .small : .medium
            TodoWidgetView(
                snapshot: entry.snapshot, size: size,
                check: { todo in
                    Button(intent: ToggleTodoIntent(todoID: todo.id, checked: !todo.checked)) {
                        WidgetCheckbox(checked: todo.checked, size: size == .small ? 18 : 20)
                            .padding(4).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(-4)
                    .accessibilityLabel(todo.checked ? "Uncheck \(todo.label)" : "Check off \(todo.label)")
                },
                row: { todo, text in
                    if size == .medium { Link(destination: WidgetLink.note(todo.noteID)) { text } } else { text }
                },
                addTodo: AnyView(Link(destination: WidgetLink.newTodo) { AddTodoLabel() }))
            .widgetURL(WidgetLink.todos)
        }
    }
}

/// Checks a to-do off (or back on) without opening the app.
struct ToggleTodoIntent: AppIntent {
    static let title: LocalizedStringResource = "Check Off To-do"
    static let isDiscoverable = false

    @Parameter(title: "To-do") var todoID: String
    @Parameter(title: "Checked") var checked: Bool

    init() {}
    init(todoID: String, checked: Bool) {
        self.todoID = todoID
        self.checked = checked
    }

    func perform() async throws -> some IntentResult {
        WidgetShared.setChecked(todoID, checked)
        return .result()
    }
}

// MARK: - Most recent upload (medium)

struct RecentPDFWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetShared.widgetKind.recentPDF, provider: SnapshotProvider()) { entry in
            RecentPDFEntryView(entry: entry)
                .containerBackground(CNColor.bgSurface, for: .widget)
        }
        .configurationDisplayName("Most Recent PDF")
        .description("The last PDF you added. Open it, or add it to a new note.")
        .supportedFamilies([.systemMedium])
    }
}

struct RecentPDFEntryView: View {
    let entry: SnapshotEntry

    var body: some View {
        if entry.needsApp {
            OpenAppView().widgetURL(WidgetLink.pdfs)
        } else {
            let pdf = entry.snapshot.recentPDF
            RecentPDFWidgetView(pdf: pdf, thumbnail: thumbnail(pdf)) {
                if let pdf {
                    HStack(spacing: 8) {
                        Link(destination: WidgetLink.openPDF(pdf)) { WidgetPill("Open", primary: true) }
                        Link(destination: WidgetLink.addPDFToNote(pdf)) { WidgetPill("Add to note", primary: false) }
                    }
                }
            }
            .widgetURL(pdf.map(WidgetLink.openPDF) ?? WidgetLink.pdfs)
        }
    }

    private func thumbnail(_ pdf: WidgetPDF?) -> Image? {
        guard let name = pdf?.thumbnailFile, let url = WidgetShared.thumbnailURL(name),
              let data = try? Data(contentsOf: url) else { return nil }
        #if os(macOS)
        return NSImage(data: data).map { Image(nsImage: $0) }
        #else
        return UIImage(data: data).map { Image(uiImage: $0) }
        #endif
    }
}
