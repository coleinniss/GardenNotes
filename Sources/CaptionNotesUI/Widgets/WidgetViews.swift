//  WidgetViews.swift
//  Figma 09 Widgets: New note (small) · To-do (small / medium) · Most recent upload (medium).
//  Plain SwiftUI, so the widget extension and the app's preview gallery draw the same thing.
//  The widget adds the background (containerBackground) and the links and buttons.

import SwiftUI

public enum WidgetSize: Sendable { case small, medium }

// MARK: - New note

public struct NewNoteWidgetView: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(systemName: "plus")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(CNColor.accentDefault))
                .accessibilityHidden(true)
            Spacer(minLength: 8)
            Text("New note")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(CNColor.textPrimary)
            Text("Opens empty, ready to type")
                .font(.system(size: 12))
                .foregroundStyle(CNColor.textSecondary)
                .lineLimit(2)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("New note")
        .accessibilityHint("Opens an empty note, ready to type")
    }
}

// MARK: - To-do

public struct WidgetCheckbox: View {
    let checked: Bool
    let size: CGFloat
    public init(checked: Bool, size: CGFloat = 18) { self.checked = checked; self.size = size }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                .fill(checked ? CNColor.accentDefault : Color.clear)
            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                .strokeBorder(checked ? CNColor.accentDefault : CNColor.borderStrong, lineWidth: 1.5)
            if checked {
                Image(systemName: "checkmark").font(.system(size: size * 0.6, weight: .bold)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
    }
}

public struct TodoWidgetView<Check: View, Row: View>: View {
    let snapshot: WidgetSnapshot
    let size: WidgetSize
    /// The checkbox: a Button(intent:) in the widget, a plain glyph in previews.
    let check: (WidgetTodo) -> Check
    /// Wraps a row's text (a Link to its note in the medium widget).
    let row: (WidgetTodo, AnyView) -> Row
    let addTodo: AnyView?

    public init(snapshot: WidgetSnapshot, size: WidgetSize,
                @ViewBuilder check: @escaping (WidgetTodo) -> Check,
                @ViewBuilder row: @escaping (WidgetTodo, AnyView) -> Row,
                addTodo: AnyView? = nil) {
        self.snapshot = snapshot
        self.size = size
        self.check = check
        self.row = row
        self.addTodo = addTodo
    }

    private var rows: Int { 3 }
    private var textSize: CGFloat { size == .small ? 12 : 14 }
    private var allDone: Bool { snapshot.openCount == 0 && !snapshot.todos.contains { !$0.checked } }

    public var body: some View {
        VStack(alignment: .leading, spacing: size == .small ? 8 : 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("To-do").font(.system(size: 14, weight: .semibold)).foregroundStyle(CNColor.accentText)
                Spacer()
                Text(snapshot.todos.isEmpty ? "" : "\(snapshot.openCount) left")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(CNColor.textSecondary)
                    .monospacedDigit()
            }
            if snapshot.todos.isEmpty {
                message(title: "No to-dos", detail: "Add a checkbox in any note", done: false)
            } else if allDone {
                message(title: "All done", detail: nil, done: true)
            } else {
                ForEach(snapshot.todos.prefix(rows)) { todo in
                    HStack(spacing: size == .small ? 8 : 10) {
                        check(todo)
                        row(todo, AnyView(
                            Text(todo.label)
                                .font(.system(size: textSize))
                                .strikethrough(todo.checked, color: CNColor.textTertiary)
                                .foregroundStyle(todo.checked ? CNColor.textTertiary : CNColor.textPrimary)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        ))
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(todo.label), \(todo.checked ? "done" : "not done"), in \(todo.noteTitle)")
                }
                if size == .medium, let addTodo {
                    addTodo
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func message(title: String, detail: String?, done: Bool) -> some View {
        VStack(spacing: 4) {
            if done {
                Image(systemName: "checkmark").font(.system(size: 18, weight: .semibold)).foregroundStyle(CNColor.successText)
            }
            Text(title).font(.system(size: 13, weight: .medium))
                .foregroundStyle(done ? CNColor.successText : CNColor.textPrimary)
            if let detail {
                Text(detail).font(.system(size: 10)).foregroundStyle(CNColor.textSecondary)
                    .multilineTextAlignment(.center).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(done ? CNColor.successBg : CNColor.bgSubtle))
    }
}

/// "+ Add to-do" (medium To-do widget).
public struct AddTodoLabel: View {
    public init() {}
    public var body: some View {
        Label("Add to-do", systemImage: "plus")
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(CNColor.accentText)
    }
}

// MARK: - Most recent upload

public struct RecentPDFWidgetView<Actions: View>: View {
    let pdf: WidgetPDF?
    let thumbnail: Image?
    let actions: Actions

    public init(pdf: WidgetPDF?, thumbnail: Image?, @ViewBuilder actions: () -> Actions) {
        self.pdf = pdf
        self.thumbnail = thumbnail
        self.actions = actions()
    }

    public var body: some View {
        HStack(spacing: 14) {
            Group {
                if let thumbnail {
                    thumbnail.resizable().aspectRatio(contentMode: .fill)
                } else {
                    ZStack {
                        CNColor.bgSubtle
                        Image(systemName: "doc.richtext").font(.system(size: 28)).foregroundStyle(CNColor.textTertiary)
                    }
                }
            }
            .frame(width: 92)
            .frame(maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(CNColor.borderDefault))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text("MOST RECENT  PDF").font(.system(size: 10, weight: .medium)).tracking(0.4)
                    .foregroundStyle(CNColor.textSecondary)
                if let pdf {
                    Text(pdf.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(CNColor.textPrimary)
                        .lineLimit(2)
                    Text("Added \(Self.added(pdf.added))  \(pdf.pageCount) \(pdf.pageCount == 1 ? "page" : "pages")")
                        .font(.system(size: 12)).foregroundStyle(CNColor.textSecondary).lineLimit(1)
                    Spacer(minLength: 6)
                    actions
                } else {
                    Text("No PDFs yet").font(.system(size: 15, weight: .semibold)).foregroundStyle(CNColor.textPrimary)
                    Text("Drop a PDF on any note and it shows up here.")
                        .font(.system(size: 12)).foregroundStyle(CNColor.textSecondary).lineLimit(2)
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// "9:41" today, "Mon" this week, otherwise "Nov 3".
    static func added(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
        if let days = cal.dateComponents([.day], from: date, to: .now).day, days < 7 {
            return date.formatted(.dateTime.weekday(.abbreviated))
        }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }
}

/// "Open" / "Add to note" pills.
public struct WidgetPill: View {
    let title: String
    let primary: Bool
    public init(_ title: String, primary: Bool) { self.title = title; self.primary = primary }
    public var body: some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(primary ? Color.white : CNColor.textPrimary)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(Capsule().fill(primary ? CNColor.accentDefault : CNColor.bgSubtle))
    }
}
