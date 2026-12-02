//  WidgetGallery.swift
//  DEBUG only (-CNWidgetGallery): the Figma 09 widgets drawn from the live snapshot, at Home Screen sizes,
//  so they can be checked in screenshots without adding them to a Home Screen.

#if DEBUG
import SwiftUI
import CaptionNotesUI

struct WidgetGallery: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let snapshot = WidgetSync.snapshot(of: store.notes)
        let thumb = snapshot.recentPDF.flatMap { pdf -> Image? in
            guard let name = pdf.thumbnailFile, let url = WidgetShared.thumbnailURL(name),
                  let data = try? Data(contentsOf: url) else { return nil }
            #if os(macOS)
            return NSImage(data: data).map { Image(nsImage: $0) }
            #else
            return UIImage(data: data).map { Image(uiImage: $0) }
            #endif
        }
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text("Widgets").cnTextStyle(.h3)
                    Spacer()
                    Button("Done") { dismiss() }
                }
                HStack(alignment: .top, spacing: 20) {
                    tile(.small) { NewNoteWidgetView() }
                    tile(.small) { todo(snapshot, .small) }
                    tile(.small) { todo(.init(todos: snapshot.todos.map { var t = $0; t.checked = true; return t }, openCount: 0, recentPDF: nil), .small) }
                    tile(.small) { todo(.empty, .small) }
                }
                HStack(alignment: .top, spacing: 20) {
                    tile(.medium) { todo(snapshot, .medium) }
                    tile(.medium) {
                        RecentPDFWidgetView(pdf: snapshot.recentPDF, thumbnail: thumb) {
                            HStack(spacing: 8) { WidgetPill("Open", primary: true); WidgetPill("Add to note", primary: false) }
                        }
                    }
                }
            }
            .padding(24)
        }
        .background(CNColor.bgSunken)
    }

    private func todo(_ s: WidgetSnapshot, _ size: WidgetSize) -> some View {
        TodoWidgetView(snapshot: s, size: size,
                       check: { WidgetCheckbox(checked: $0.checked, size: size == .small ? 18 : 20) },
                       row: { _, text in text },
                       addTodo: AnyView(AddTodoLabel()))
    }

    private func tile<V: View>(_ size: WidgetSize, @ViewBuilder _ content: () -> V) -> some View {
        content()
            .padding(16)
            .frame(width: size == .small ? 170 : 364, height: 170)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(CNColor.bgSurface))
    }
}
#endif
