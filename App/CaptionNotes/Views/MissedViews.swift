//  MissedViews.swift
//  C4 "What you missed" panel and C5 name alert banner, both at the top of the live captions (Figma page 15).

import SwiftUI
import CaptionNotesUI

/// C4: 1 min / 5 min / Since I left, a few bullet points, Add to notes.
struct MissedPanel: View {
    let transcript: [CaptionLine]
    let markedLineIDs: Set<UUID>
    let now: TimeInterval
    /// Session time the app was last left; nil if it hasn't been.
    let leftAt: TimeInterval?
    @Binding var window: MissedWindow
    let onAdd: (String) -> Void
    let onClose: () -> Void

    @State private var bullets: [String] = []
    @State private var writing = false

    private var start: TimeInterval { MissedSummary.start(of: window, now: now, leftAt: leftAt) }
    private var windows: [MissedWindow] { leftAt == nil ? [.oneMinute, .fiveMinutes] : [.oneMinute, .fiveMinutes, .sinceLeft] }
    /// Re-summarize when the window changes or new lines arrive.
    private var key: String { "\(window.title)-\(Int(start))-\(MissedSummary.lines(transcript, from: start).count)" }

    var body: some View {
        VStack(alignment: .leading, spacing: CNSpace.s3) {
            HStack {
                Text("What you missed").cnTextStyle(.h4).foregroundStyle(CNColor.textPrimary)
                Spacer()
                Button("Close", action: onClose)
                    .buttonStyle(.plain).cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText)
                    .frame(minHeight: CNSpace.minTarget)
                    .keyboardShortcut(.cancelAction)
            }
            Picker("Window", selection: $window) {
                ForEach(windows, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if writing && bullets.isEmpty {
                HStack(spacing: CNSpace.s2) {
                    ProgressView().controlSize(.small)
                    Text("Summarizing on this device…").cnTextStyle(.callout).foregroundStyle(CNColor.textSecondary)
                }
                .frame(minHeight: 44)
            } else if bullets.isEmpty {
                Text("Nothing was said in this stretch.").cnTextStyle(.callout).foregroundStyle(CNColor.textSecondary)
                    .frame(minHeight: 44)
            } else {
                VStack(alignment: .leading, spacing: CNSpace.s2) {
                    ForEach(Array(bullets.enumerated()), id: \.offset) { _, b in
                        HStack(alignment: .firstTextBaseline, spacing: CNSpace.s2) {
                            Text("•").foregroundStyle(CNColor.textSecondary)
                            Text(b).cnTextStyle(.body).foregroundStyle(CNColor.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .textSelection(.enabled)
                Button {
                    onAdd(MissedSummary.noteText(bullets, from: start, to: now))
                } label: {
                    Text("Add to notes").cnTextStyle(.labelButton).foregroundStyle(CNColor.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(RoundedRectangle(cornerRadius: CNRadius.lg).fill(CNColor.bgSurface))
                        .overlay(RoundedRectangle(cornerRadius: CNRadius.lg).strokeBorder(CNColor.borderStrong))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if MissedSummary.canWrite {
                Label("Written on this device. Check it against the captions.", systemImage: "lock")
                    .cnTextStyle(.footnote).foregroundStyle(CNColor.textTertiary)
            }
        }
        .padding(CNSpace.s4)
        .background(RoundedRectangle(cornerRadius: CNRadius.lg).fill(CNColor.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.lg).strokeBorder(CNColor.borderFocus, lineWidth: 2))
        .task(id: key) { await summarize() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("What you missed")
    }

    private func summarize() async {
        let lines = MissedSummary.lines(transcript, from: start)
        let picked = MissedSummary.picked(lines, markedLineIDs: markedLineIDs)
        guard MissedSummary.canWrite, lines.count > 2 else { bullets = picked; return }
        writing = true
        // Show the picked lines straight away if the model takes a moment, then swap in its summary.
        if bullets.isEmpty { bullets = picked }
        if let written = await MissedSummary.written(lines), !Task.isCancelled { bullets = written }
        writing = false
    }
}

/// C5: "“Cole” was said at 17:40 · Show".
struct NameAlertBanner: View {
    let name: String
    let stamp: String
    let onShow: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: CNSpace.s3) {
            Image(systemName: "bell").foregroundStyle(CNColor.accentText)
            Text("“\(name)” was said at \(stamp)").cnTextStyle(.callout).foregroundStyle(CNColor.accentText)
            Spacer()
            Button("Show", action: onShow)
                .buttonStyle(.plain).cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText)
                .frame(minHeight: CNSpace.minTarget)
            Button(action: onClose) {
                Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(CNColor.textTertiary)
                    .frame(width: 32, height: 32).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(.horizontal, CNSpace.s4)
        .frame(minHeight: 52)
        .background(RoundedRectangle(cornerRadius: CNRadius.lg).fill(CNColor.accentSubtle))
        .overlay(alignment: .bottom) {
            RoundedRectangle(cornerRadius: CNRadius.lg).strokeBorder(CNColor.accentDefault.opacity(0.4))
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }
}
