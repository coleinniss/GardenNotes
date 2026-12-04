//  StorageSettings.swift
//  Settings › Storage: what Garden takes up on this device, and how long recordings and PDFs stay here (StorageCare).

import SwiftUI
import CaptionNotesUI

struct StorageSettings: View {
    @Environment(NoteStore.self) private var store
    @AppStorage(StorageCare.recordingsKey) private var recordings: RecordingKeep = .forever
    @AppStorage(StorageCare.pdfsKey) private var pdfs: PDFKeep = .device
    @State private var usage: StorageUsage?
    /// "Keep 30 days" deletes audio, so it's confirmed first.
    @State private var confirming30Days = false
    @State private var confirmingUnused = false
    @State private var working = false

    private var cloudOn: Bool { store.cloud?.isOn == true }

    var body: some View {
        Form {
            Section {
                if let usage {
                    row("Recordings", usage.recordings)
                    row("PDFs", usage.pdfs)
                    row("Pictures", usage.pictures)
                    LabeledContent("Notes and captions", value: size(usage.notes))
                    LabeledContent("Caption models", value: usage.models > 0 ? size(usage.models) : "Not downloaded")
                    if usage.unused.count > 0 {
                        LabeledContent {
                            HStack(spacing: CNSpace.s3) {
                                Text(size(usage.unused.bytes))
                                Button("Remove…") { confirmingUnused = true }
                            }
                        } label: {
                            label("Files no note uses", "\(usage.unused.count) left from notes deleted from the Trash")
                        }
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            } header: {
                HStack {
                    Text("On this device")
                    Spacer()
                    if let usage { Text(size(usage.total)).monospacedDigit() }
                }
            }

            Section {
                Picker("Recordings", selection: Binding(get: { recordings }, set: { choice in
                    if choice == .days30, recordings != .days30, expiredCount > 0 { confirming30Days = true } else { recordings = choice }
                })) {
                    ForEach(RecordingKeep.allCases) { Text($0.label).tag($0) }
                }
                Picker("PDFs", selection: $pdfs) {
                    ForEach(PDFKeep.allCases) { Text($0.label).tag($0) }
                }
            } header: {
                Text("Keep")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Recordings are saved as mono audio, about 14 MB an hour.")
                    switch recordings {
                    case .days30: Text("Keep 30 days: a session’s audio is deleted 30 days after it was recorded, here and in iCloud. Its captions, highlights and notes stay.")
                    case .forever: Text("Forever: every recording stays on this device.")
                    case .iCloud: Text("Save in iCloud: recordings you haven’t played here for 30 days are kept only in iCloud and download when you open them.")
                    }
                    if pdfs == .iCloud { Text("PDFs you haven’t opened here for 30 days are kept only in iCloud and download when you open them.") }
                    if (recordings == .iCloud || pdfs == .iCloud) && !cloudOn {
                        Label("Nothing is removed until iCloud sync is on (Settings › iCloud).", systemImage: "icloud.slash")
                    }
                    Text("The same PDF added to more than one note is stored once.")
                }
                .font(.system(size: 12)).foregroundStyle(CNColor.textSecondary)
            }

            if let usage, !usage.onlyInCloud.isEmpty {
                Section {
                    LabeledContent {
                        if let cloud = store.cloud, cloud.isOn {
                            Button(working ? "Downloading…" : "Download All") { downloadAll(usage.onlyInCloud) }
                                .disabled(working)
                        }
                    } label: {
                        label("Only in iCloud", "\(usage.onlyInCloud.count) file\(usage.onlyInCloud.count == 1 ? "" : "s"), downloaded when you open them")
                    }
                } footer: {
                    if !cloudOn {
                        Text("Turn on iCloud sync to open these again.")
                            .font(.system(size: 12)).foregroundStyle(CNColor.textSecondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .task { await refresh() }
        .onChange(of: recordings) { Task { await StorageCare.tidy(store); await refresh() } }
        .onChange(of: pdfs) { Task { await StorageCare.tidy(store); await refresh() } }
        .alert("Delete older recordings?", isPresented: $confirming30Days) {
            Button("Delete \(expiredCount) Recording\(expiredCount == 1 ? "" : "s")", role: .destructive) { recordings = .days30 }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(expiredCount) recording\(expiredCount == 1 ? " is" : "s are") older than 30 days. The audio will be deleted from this device and iCloud. Captions, highlights and notes stay.")
        }
        .alert("Remove files no note uses?", isPresented: $confirmingUnused) {
            Button("Remove", role: .destructive) {
                if let usage { StorageCare.removeUnused(usage.unusedNames, store: store) }
                Task { await refresh() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("They were left behind by notes deleted from the Trash. Files added in the last day are kept.")
        }
    }

    private var expiredCount: Int {
        let cutoff = StorageCare.cutoff(.now)
        return store.notes.filter { $0.recording != nil && $0.created < cutoff }.count
    }

    private func refresh() async { usage = await StorageCare.measure(store) }

    private func downloadAll(_ names: [String]) {
        guard let cloud = store.cloud, cloud.isOn else { return }
        working = true
        Task {
            for name in names { await cloud.files.download(name) }
            working = false
            await refresh()
        }
    }

    private func row(_ title: String, _ bucket: StorageBucket) -> some View {
        LabeledContent {
            Text(size(bucket.bytes)).monospacedDigit()
        } label: {
            label(title, bucket.count == 0 ? "None" : "\(bucket.count) file\(bucket.count == 1 ? "" : "s")")
        }
    }

    private func label(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(.system(size: 12)).foregroundStyle(CNColor.textSecondary)
        }
    }

    private func size(_ bytes: Int64) -> String {
        bytes == 0 ? "Zero KB" : ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
