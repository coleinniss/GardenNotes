//  MicrophoneViews.swift
//  Choosing and checking the microphone:
//  - Voice panel: the mic button in a live session's top bar (which mic is listening, its level, switch to another).
//  - Settings › Microphone: permissions, the mic to use, and a test that shows the level and the words heard.

import SwiftUI
import CaptionNotesUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// MARK: - Level meter

/// A row of soft bars that sway with the voice, like grass in wind.
struct MicLevelMeter: View {
    /// Read on every frame (the engine's level isn't observed).
    let level: () -> Float
    var bars = 14
    var height: CGFloat = 18

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24)) { _ in
            let value = CGFloat(level())
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(0..<bars, id: \.self) { i in
                    let on = value > CGFloat(i) / CGFloat(bars)
                    Capsule()
                        .fill(on ? CNColor.successBorder : CNColor.borderDefault)
                        .frame(width: 4, height: height * (0.45 + 0.55 * CGFloat(i + 1) / CGFloat(bars)))
                }
            }
            .frame(height: height, alignment: .bottom)
            .animation(.easeOut(duration: 0.12), value: value)
        }
        .accessibilityElement()
        .accessibilityLabel("Input level")
        .accessibilityValue(level() > 0.15 ? "Hearing sound" : "Quiet")
    }
}

// MARK: - Mic list

/// "System default" plus each connected mic; the one in use has a check.
struct MicrophoneList: View {
    var mics = Microphones.shared

    var body: some View {
        VStack(spacing: 0) {
            row(id: nil, name: "System default", detail: mics.systemDefault.map { "Now: \($0.name)" } ?? "None connected",
                symbol: "gearshape")
            ForEach(mics.available) { mic in
                Rectangle().fill(CNColor.borderDefault).frame(height: 1).padding(.leading, 44)
                row(id: mic.id, name: mic.name, detail: mic.detail + (mic.id == mics.systemDefaultID ? "  system default" : ""),
                    symbol: mic.symbol)
            }
            if mics.chosenIsMissing {
                Rectangle().fill(CNColor.borderDefault).frame(height: 1)
                Label("The mic you chose isn’t connected, so Garden is using the system default.", systemImage: "exclamationmark.triangle")
                    .cnTextStyle(.footnote).foregroundStyle(CNColor.warningText)
                    .padding(CNSpace.s3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(RoundedRectangle(cornerRadius: CNRadius.lg).fill(CNColor.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.lg).strokeBorder(CNColor.borderDefault))
        .onAppear { mics.refresh() }
    }

    private func row(id: String?, name: String, detail: String, symbol: String) -> some View {
        let selected = mics.chosenID == id || (id == nil && mics.chosenIsMissing)
        return Button { mics.choose(id) } label: {
            HStack(spacing: CNSpace.s3) {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium))
                    .foregroundStyle(CNColor.textSecondary).frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).cnTextStyle(.body).foregroundStyle(CNColor.textPrimary).lineLimit(1)
                    Text(detail).cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary).lineLimit(1)
                }
                Spacer(minLength: CNSpace.s2)
                if selected {
                    Image(systemName: "checkmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(CNColor.accentText)
                }
            }
            .padding(.horizontal, CNSpace.s3).frame(minHeight: CNSpace.minTarget + 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Voice panel (live session)

/// The top-bar button: which mic is listening, with a small level meter. Opens the Voice panel.
struct VoiceButton: View {
    let engine: CaptionEngine
    @State private var open = false

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: engine.noAudio || engine.noSound ? "mic.badge.xmark" : "mic.fill")
                    .foregroundStyle(engine.noAudio || engine.noSound ? CNColor.warningText : CNColor.textPrimary)
                // The name goes first when the bar is tight (iPad upright): the icon and meter are enough.
                ViewThatFits(in: .horizontal) {
                    Text(engine.micName ?? Microphones.shared.active?.name ?? "Voice")
                        .lineLimit(1).frame(minWidth: 60, maxWidth: 150, alignment: .leading)
                    Color.clear.frame(width: 0, height: 1)
                }
                MicLevelMeter(level: { engine.level }, bars: 5, height: 12)
            }
            .cnTextStyle(.labelSmall).foregroundStyle(CNColor.textPrimary)
            .padding(.horizontal, CNSpace.s3).frame(minHeight: 36)
            .background(RoundedRectangle(cornerRadius: CNRadius.md).fill(CNColor.bgSubtle))
        }
        .buttonStyle(.plain)
        .help("Voice: choose the microphone")
        .accessibilityLabel("Voice. Listening with \(engine.micName ?? "the default microphone")")
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VoicePanel(engine: engine).frame(width: 340)
        }
    }
}

struct VoicePanel: View {
    let engine: CaptionEngine

    var body: some View {
        VStack(alignment: .leading, spacing: CNSpace.s3) {
            Text("Voice").cnTextStyle(.h3).foregroundStyle(CNColor.textPrimary).accessibilityAddTraits(.isHeader)
            HStack(spacing: CNSpace.s3) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("LISTENING WITH").cnTextStyle(.meta).foregroundStyle(CNColor.textTertiary)
                    Text(engine.micName ?? Microphones.shared.active?.name ?? "No microphone")
                        .cnTextStyle(.bodyEmphasis).foregroundStyle(CNColor.textPrimary).lineLimit(1)
                }
                Spacer()
                MicLevelMeter(level: { engine.level })
            }
            if let hint = MicHint(engine: engine) { hint }
            Text("MICROPHONE").cnTextStyle(.meta).foregroundStyle(CNColor.textTertiary)
            MicrophoneList()
            Text("Switching keeps the session going; captions and the recording continue with the new mic.")
                .cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(CNSpace.s4)
        .background(CNColor.bgCanvas)
    }
}

/// Says what's wrong when the mic is silent (nil when all is well).
struct MicHint: View {
    let engine: CaptionEngine

    init?(engine: CaptionEngine) {
        guard engine.state == .live, engine.noAudio || engine.noSound else { return nil }
        self.engine = engine
    }

    var body: some View {
        let name = engine.micName ?? "the microphone"
        Label(engine.noAudio
              ? "No audio is coming from \(name). It may be muted, unplugged, or in use by another app. Try another mic below."
              : "It’s very quiet on \(name). If you’re speaking, it may be the wrong mic. Choose the one you’re talking into.",
              systemImage: "wind")
            .cnTextStyle(.footnote).foregroundStyle(CNColor.warningText)
            .fixedSize(horizontal: false, vertical: true)
            .padding(CNSpace.s3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: CNRadius.md).fill(CNColor.warningBg))
            .overlay(RoundedRectangle(cornerRadius: CNRadius.md).strokeBorder(CNColor.warningBorder))
    }
}

// MARK: - Settings › Microphone

struct MicrophoneSettings: View {
    @State private var tester = CaptionEngine()
    @State private var heard: [String] = []
    @State private var mic = CaptionEngine.micPermission
    @State private var speech = CaptionEngine.speechPermission
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CNSpace.s6) {
                VStack(alignment: .leading, spacing: CNSpace.s2) {
                    #if os(macOS)
                    Text("Microphone").cnTextStyle(.h2).foregroundStyle(CNColor.textPrimary).accessibilityAddTraits(.isHeader)
                    #endif
                    Text("Choose the mic Garden listens with for live captions, and check that it hears you.")
                        .cnTextStyle(.callout).foregroundStyle(CNColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                section("PERMISSIONS") {
                    permissionRow("Microphone", symbol: "mic", status: mic, pane: "Privacy_Microphone") {
                        _ = await CaptionEngine.micAllowed()
                    }
                    Rectangle().fill(CNColor.borderDefault).frame(height: 1).padding(.leading, 44)
                    permissionRow("Speech Recognition", symbol: "waveform", status: speech, pane: "Privacy_SpeechRecognition") {
                        _ = await CaptionEngine.speechAllowed()
                    }
                }
                captionModelSection
                VStack(alignment: .leading, spacing: CNSpace.s2) {
                    Text("MICROPHONE").cnTextStyle(.meta).foregroundStyle(CNColor.textTertiary).padding(.leading, CNSpace.s1)
                    MicrophoneList()
                    Text("You can also switch mics during a session from the Voice button at the top of the captions.")
                        .cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary).padding(.leading, CNSpace.s1)
                }
                testSection
            }
            .padding(CNSpace.s6)
        }
        .background(CNColor.bgCanvas)
        .onDisappear { tester.stop() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { refreshPermissions() } }
        #if os(macOS)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refreshPermissions() }
        #endif
    }

    private var testSection: some View {
        let running = tester.state == .live || tester.state == .starting
        return section("CHECK") {
            VStack(alignment: .leading, spacing: CNSpace.s3) {
                HStack(spacing: CNSpace.s3) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(running ? "Say something…" : "Test microphone").cnTextStyle(.bodyEmphasis).foregroundStyle(CNColor.textPrimary)
                        Text(running ? "Listening with \(tester.micName ?? "the microphone")"
                                     : "The bars move when it hears you, and your words appear below.")
                            .cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
                    }
                    Spacer()
                    if running { MicLevelMeter(level: { tester.level }) }
                    Button(running ? "Stop" : "Start test") {
                        if running { tester.stop() } else { startTest() }
                    }
                    .buttonStyle(CNButtonStyle(style: running ? .secondary : .primary))
                    .frame(width: 120)
                }
                if tester.waitingFor != nil {
                    Text("Waiting for you to allow \(tester.waitingFor ?? "") in the system prompt…")
                        .cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
                }
                if let hint = MicHint(engine: tester) { hint }
                if let message = tester.state.failedMessage {
                    Label(message, systemImage: "exclamationmark.triangle").cnTextStyle(.footnote)
                        .foregroundStyle(CNColor.errorText).fixedSize(horizontal: false, vertical: true)
                }
                if running || !heard.isEmpty {
                    let text = (heard + [tester.partial]).filter { !$0.isEmpty }.joined(separator: " ")
                    Text(text.isEmpty ? "Words you say show up here." : text)
                        .cnTextStyle(.callout)
                        .foregroundStyle(text.isEmpty ? CNColor.textTertiary : CNColor.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading)
                        .padding(CNSpace.s3)
                        .background(RoundedRectangle(cornerRadius: CNRadius.md).fill(CNColor.bgSubtle))
                }
            }
            .padding(CNSpace.s3)
        }
    }

    private func startTest() {
        heard = []
        tester.recordingURL = nil
        tester.onLine = { line in heard.append(line.text) }
        Task {
            await tester.start()
            refreshPermissions()
        }
    }

    /// The open caption model (Nemotron, plus Parakeet for the punctuation check): on/off, download and status.
    private var captionModelSection: some View {
        @Bindable var models = SpeechModels.shared
        return section("CAPTION MODEL") {
            VStack(alignment: .leading, spacing: CNSpace.s2) {
                Toggle(isOn: $models.enabled) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Open caption model").cnTextStyle(.body).foregroundStyle(CNColor.textPrimary)
                        Text("Better commas and periods. Runs on this device; nothing is sent anywhere.")
                            .cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .disabled(models.status == .unsupported)
                HStack(spacing: CNSpace.s3) {
                    Text(captionModelStatus(models.status)).cnTextStyle(.footnote)
                        .foregroundStyle(models.status == .ready ? CNColor.successText : CNColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if models.enabled, models.status.canPrepare {
                        Button(SpeechModels.isOnDisk ? "Load" : "Download") { models.prepare() }
                            .buttonStyle(CNButtonStyle(style: .secondary)).frame(width: 120)
                    }
                }
            }
            .padding(CNSpace.s3)
        }
    }

    private func captionModelStatus(_ status: SpeechModels.Status) -> String {
        switch status {
        case .unsupported: "Needs a Mac with Apple silicon. Garden uses Apple’s captions here."
        case .notDownloaded: SpeechModels.isOnDisk ? "Downloaded. It loads when a session starts."
                                                   : "Not downloaded yet (about 1 GB). Until then, Garden uses Apple’s captions."
        case .loading(let p): "Getting ready… \(Int(p * 100))%"
        case .ready: "Ready. Live sessions use it."
        case .failed(let message): "Couldn’t load it: \(message) Garden uses Apple’s captions meanwhile."
        }
    }

    private func refreshPermissions() {
        mic = CaptionEngine.micPermission
        speech = CaptionEngine.speechPermission
        Microphones.shared.refresh()
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: CNSpace.s2) {
            Text(title).cnTextStyle(.meta).foregroundStyle(CNColor.textTertiary).padding(.leading, CNSpace.s1)
            VStack(spacing: 0) { content() }
                .background(RoundedRectangle(cornerRadius: CNRadius.lg).fill(CNColor.bgSurface))
                .overlay(RoundedRectangle(cornerRadius: CNRadius.lg).strokeBorder(CNColor.borderDefault))
        }
    }

    private func permissionRow(_ title: String, symbol: String, status: CaptionEngine.Permission, pane: String,
                               ask: @escaping () async -> Void) -> some View {
        HStack(spacing: CNSpace.s3) {
            Image(systemName: symbol).font(.system(size: 15, weight: .medium))
                .foregroundStyle(CNColor.textSecondary).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).cnTextStyle(.body).foregroundStyle(CNColor.textPrimary)
                Text(status == .allowed ? "Allowed" : status == .notAsked ? "Not allowed yet" : "Turned off")
                    .cnTextStyle(.footnote)
                    .foregroundStyle(status == .allowed ? CNColor.successText : status == .notAsked ? CNColor.textSecondary : CNColor.errorText)
            }
            Spacer()
            switch status {
            case .allowed:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(CNColor.successBorder)
            case .notAsked:
                Button("Allow") {
                    Task {
                        #if os(macOS)
                        NSApplication.shared.activate()
                        #endif
                        await ask()
                        refreshPermissions()
                    }
                }
                .buttonStyle(CNButtonStyle(style: .primary)).frame(width: 100)
            case .off:
                Button("Open Settings") { openPrivacy(pane) }
                    .buttonStyle(CNButtonStyle(style: .secondary)).frame(width: 140)
            }
        }
        .padding(.horizontal, CNSpace.s3).frame(minHeight: CNSpace.minTarget + 8)
    }

    private func openPrivacy(_ pane: String) {
        #if os(macOS)
        openURL(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
        #else
        openURL(URL(string: UIApplication.openSettingsURLString)!)
        #endif
    }
}
