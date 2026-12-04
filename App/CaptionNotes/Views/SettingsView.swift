//  SettingsView.swift
//  Settings › Keyboard Shortcuts, Microphone (MicrophoneViews.swift), Storage (StorageSettings.swift), Reminders.
//  Keyboard Shortcuts: every command with its shortcut. Click a shortcut and press new keys to change it.
//  Keys that another command or the system already uses are refused, with a message saying which one.
//  Mac: the Settings window (⌘,). iPad: a sheet from the gear in the sidebar (⌘, too).

import SwiftUI
import CaptionNotesUI
#if os(macOS)
import AppKit
#endif

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    #if os(iOS)
    @State private var showsMicrophone = ProcessInfo.processInfo.arguments.contains("-CNSettingsMic")
    #endif

    var body: some View {
        #if os(macOS)
        TabView {
            TypographySettings()
                .tabItem { Label("Typography", systemImage: "textformat") }
            KeyboardShortcutsSettings()
                .tabItem { Label("Keyboard Shortcuts", systemImage: "keyboard") }
            MicrophoneSettings()
                .tabItem { Label("Microphone", systemImage: "mic") }
            CaptionSettings()
                .tabItem { Label("Captions", systemImage: "captions.bubble") }
            CloudSettings()
                .tabItem { Label("iCloud", systemImage: "icloud") }
            StorageSettings()
                .tabItem { Label("Storage", systemImage: "internaldrive") }
            RemindersSettings()
                .tabItem { Label("Reminders", systemImage: "checklist") }
            #if DEBUG
            DemoSettings()
                .tabItem { Label("Demo", systemImage: "play.rectangle") }
            #endif
        }
        .frame(width: 660, height: 640)
        #else
        NavigationStack {
            List {
                NavigationLink { TypographySettings().navigationTitle("Typography") } label: {
                    Label("Typography", systemImage: "textformat")
                }
                NavigationLink { KeyboardShortcutsSettings().navigationTitle("Keyboard Shortcuts") } label: {
                    Label("Keyboard Shortcuts", systemImage: "keyboard")
                }
                NavigationLink { MicrophoneSettings().navigationTitle("Microphone") } label: {
                    Label("Microphone", systemImage: "mic")
                }
                NavigationLink { CaptionSettings().navigationTitle("Captions") } label: {
                    Label("Captions", systemImage: "captions.bubble")
                }
                NavigationLink { CloudSettings().navigationTitle("iCloud") } label: {
                    Label("iCloud", systemImage: "icloud")
                }
                NavigationLink { StorageSettings().navigationTitle("Storage") } label: {
                    Label("Storage", systemImage: "internaldrive")
                }
                NavigationLink { RemindersSettings().navigationTitle("Reminders") } label: {
                    Label("Reminders", systemImage: "checklist")
                }
                #if DEBUG
                NavigationLink { DemoSettings().navigationTitle("Demo") } label: {
                    Label("Demo", systemImage: "play.rectangle")
                }
                #endif
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $showsMicrophone) { MicrophoneSettings().navigationTitle("Microphone") }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        #endif
    }
}

/// B5 Settings › Typography: fonts, size and spacing for notes, with a live preview.
struct TypographySettings: View {
    @AppStorage("typography") private var t = Typography()

    var body: some View {
        Form {
            Section {
                preview
            }
            Section("Fonts") {
                Picker("Text font", selection: $t.textFont) { fontOptions }
                Picker("Headings font", selection: $t.headingFont) { fontOptions }
                Picker("Code font", selection: $t.codeFont) { fontOptions }
            }
            Section("Font size") {
                HStack(spacing: CNSpace.s3) {
                    Slider(value: $t.fontSize, in: Typography.fontSizes, step: 1)
                        .accessibilityLabel("Font size")
                        .accessibilityValue("\(Int(t.fontSize)) points")
                    Text("\(Int(t.fontSize)) pt").monospacedDigit().foregroundStyle(CNColor.textSecondary)
                        .frame(width: 48, alignment: .trailing)
                }
            }
            Section {
                stepper("Line height", value: $t.lineHeight, in: Typography.lineHeights, step: 0.1)
                stepper("Line width", value: $t.lineWidth, in: Typography.lineWidths, step: 4)
                stepper("Paragraph spacing", value: $t.paragraphSpacing, in: Typography.paragraphSpacings, step: 0.25)
                stepper("Paragraph indent", value: $t.paragraphIndent, in: Typography.paragraphIndents, step: 0.5)
            } header: {
                Text("Spacing")
            } footer: {
                Text("Line height, paragraph spacing and indent are based on the font size.")
            }
            Section {
                Button("Restore Defaults") { t = Typography() }
                    .disabled(t == Typography())
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var fontOptions: some View {
        ForEach(FontChoice.allCases) { f in
            Text(f.name).font(.system(size: 15, design: f.design)).tag(f)
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: t.fontSize * t.paragraphSpacing) {
            Text("Cell energy")
                .font(.system(size: t.fontSize * 1.25, weight: .semibold, design: t.headingFont.design))
            Text("Mitochondria produce most of the cell’s usable energy through oxidative phosphorylation.")
                .font(.system(size: t.fontSize, design: t.textFont.design))
                .lineSpacing(max(0, t.fontSize * t.lineHeight - t.fontSize * 1.19))
                .padding(.leading, t.fontSize * t.paragraphIndent)
            (Text("ATP synthase: ") + Text("ADP + Pi → ATP").font(.system(size: t.fontSize * 0.92, design: t.codeFont.design)))
                .font(.system(size: t.fontSize, design: t.textFont.design))
        }
        .foregroundStyle(CNColor.textPrimary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, CNSpace.s2)
        .animation(CNMotion.standard(), value: t)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Preview")
    }

    private func stepper(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double) -> some View {
        Stepper(value: value, in: range, step: step) {
            HStack {
                Text(title)
                Spacer()
                Text(Typography.em(value.wrappedValue)).monospacedDigit().foregroundStyle(CNColor.textSecondary)
            }
        }
    }
}

/// C5 name alerts: the names (or any words) to listen for in live sessions.
struct CaptionSettings: View {
    @State private var enabled = NameAlerts.isEnabled
    @State private var names = NameAlerts.names.joined(separator: ", ")

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $enabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tell me when my name is said")
                        Text("The caption is highlighted in peach and tagged \(NameAlerts.tag).")
                            .font(.system(size: 12)).foregroundStyle(CNColor.textSecondary)
                    }
                }
                TextField("Names", text: $names, prompt: Text("Cole, Mr. Inniss"))
                    .disabled(!enabled)
            } header: {
                Text("Name alerts")
            } footer: {
                Text("Separate names with commas. Add nicknames, your last name, or any word you want to catch, like “exam”. If you’re in another app when it’s said, you get a notification.")
            }
        }
        .formStyle(.grouped)
        .onChange(of: enabled) { _, on in
            NameAlerts.isEnabled = on
            if on { NameAlerts.requestPermission() }
        }
        .onChange(of: names) { _, text in
            NameAlerts.names = NameAlerts.parse(text)
            if enabled, !NameAlerts.names.isEmpty { NameAlerts.requestPermission() }
        }
    }
}

/// Settings › iCloud: the same notes on your devices.
struct CloudSettings: View {
    @Environment(NoteStore.self) private var store
    @AppStorage(RemindersSync.enabledKey) private var reminders = false
    @State private var changing = false

    var body: some View {
        Form {
            if let cloud = store.cloud {
                Section {
                    Toggle(isOn: Binding(get: { cloud.isOn }, set: { on in
                        changing = true
                        Task { await cloud.setOn(on); changing = false }
                    })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Sync with iCloud")
                            Text("The same notes on your Mac and iPad.")
                                .font(.system(size: 12)).foregroundStyle(CNColor.textSecondary)
                        }
                    }
                    .disabled(changing)
                    LabeledContent("Status", value: status(cloud.status))
                    if cloud.files.uploadsLeft > 0 { LabeledContent("Files left to send", value: "\(cloud.files.uploadsLeft)") }
                    if cloud.isOn, let problem = cloud.files.problem { LabeledContent("Files", value: problem) }
                    if cloud.isOn { Button("Sync Now") { cloud.syncNow() } }
                } footer: {
                    Text("Notes are kept in your private iCloud storage. Pictures come down by themselves; PDFs and recordings download when you open them. If a note was changed on both devices, Garden keeps both versions. Turning this off keeps every note on this device.")
                }
                if reminders {
                    Section {
                        Label("Reminders sync is on here. Turn it on for only one of your devices, or you’ll get every reminder twice.",
                              systemImage: "exclamationmark.triangle")
                            .font(.system(size: 12)).foregroundStyle(CNColor.textSecondary)
                    }
                }
            } else {
                Text("iCloud sync isn’t available for this library.")
            }
        }
        .formStyle(.grouped)
    }

    private func status(_ status: CloudSync.Status) -> String {
        switch status {
        case .off: "Off"
        case .noAccount: "Sign in to iCloud in your device’s settings first."
        case .syncing: "Syncing…"
        case .synced(let date): "Up to date \(date.formatted(date: .omitted, time: .shortened))"
        case .failed(let message): message
        }
    }
}

/// Figma T7 · Apple Reminders: "Sync with Apple Reminders — Two-way. Completed items sync too." · List: Caption Notes.
struct RemindersSettings: View {
    @Environment(NoteStore.self) private var store
    @AppStorage(RemindersSync.enabledKey) private var enabled = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { enabled }, set: { on in Task { await store.reminders?.setEnabled(on) } })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sync with Apple Reminders")
                        Text("Two-way. Completed items sync too.")
                            .font(.system(size: 12)).foregroundStyle(CNColor.textSecondary)
                    }
                }
                LabeledContent("List", value: RemindersSync.listName)
                if let status = statusText {
                    Text(status.text).font(.system(size: 12))
                        .foregroundStyle(status.isError ? CNColor.errorText : CNColor.textSecondary)
                }
                if store.reminders?.status == .denied {
                    Button("Open Privacy Settings") { openPrivacy() }
                }
                if enabled {
                    Button("Sync Now") { Task { await store.reminders?.syncNow() } }
                        .disabled(store.reminders?.status == .syncing)
                }
            } header: {
                Text("Apple Reminders")
            } footer: {
                Text("Every checkbox in your notes appears in the “\(RemindersSync.listName)” list in Reminders, with a link back to its note. Check one off in either app and it’s checked off in both. Reminders you add to that list show up in a note called “\(RemindersSync.inboxTitle)”. Removing a to-do from a note removes its reminder; deleting a reminder leaves the note as it is.")
            }
        }
        .formStyle(.grouped)
        .task { if enabled { await store.reminders?.syncNow() } }
    }

    private var statusText: (text: String, isError: Bool)? {
        switch store.reminders?.status {
        case .denied?: ("Garden isn’t allowed to use Reminders. Turn it on in Privacy & Security › Reminders.", true)
        case .needsAccess?: ("Turn sync on to allow Reminders access.", false)
        case .syncing?: ("Syncing…", false)
        case .synced(let d)?: ("Synced \(d.formatted(date: .omitted, time: .shortened))", false)
        case .failed(let m)?: ("Couldn’t sync: \(m)", true)
        default: nil
        }
    }

    private func openPrivacy() {
        #if os(macOS)
        openURL(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders")!)
        #else
        openURL(URL(string: UIApplication.openSettingsURLString)!)
        #endif
    }
}

struct KeyboardShortcutsSettings: View {
    @Environment(ShortcutStore.self) private var shortcuts
    /// The command whose new shortcut is being recorded.
    @State private var recording: ShortcutAction?
    /// The latest refusal, shown under that command's row.
    @State private var notice: (action: ShortcutAction, text: String)?
    @State private var query = ""
    #if os(macOS)
    @State private var monitor = KeyMonitor()
    #else
    @FocusState private var focusedRecorder: ShortcutAction?
    #endif

    private var sections: [(ShortcutAction.Section, [ShortcutAction])] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return ShortcutAction.Section.allCases.compactMap { section in
            let actions = section.actions.filter { a in
                q.isEmpty || a.title.lowercased().contains(q) || section.rawValue.lowercased().contains(q)
                    || (shortcuts.combo(for: a)?.display.lowercased().contains(q) ?? false)
            }
            return actions.isEmpty ? nil : (section, actions)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CNSpace.s6) {
                VStack(alignment: .leading, spacing: CNSpace.s2) {
                    #if os(macOS)
                    Text("Keyboard Shortcuts").cnTextStyle(.h2).foregroundStyle(CNColor.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    #endif
                    Text("\(InputWords.click) a shortcut, then press the keys you want to use. Esc cancels; Delete removes the shortcut. Each shortcut can only do one thing, so keys already in use are blocked.")
                        .cnTextStyle(.callout).foregroundStyle(CNColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                searchField
                ForEach(sections, id: \.0) { section, actions in
                    sectionView(section, actions)
                }
                if sections.isEmpty {
                    Text("No commands match “\(query)”.").cnTextStyle(.callout).foregroundStyle(CNColor.textSecondary)
                }
                HStack {
                    Spacer()
                    Button("Restore Defaults") {
                        stopRecording()
                        notice = nil
                        shortcuts.resetAll()
                    }
                    .buttonStyle(CNButtonStyle(style: .secondary))
                    .frame(maxWidth: 220)
                    .disabled(ShortcutAction.allCases.allSatisfy { !shortcuts.isCustomized($0) })
                }
            }
            .padding(CNSpace.s6)
        }
        .background(CNColor.bgCanvas)
        .onDisappear { stopRecording() }
    }

    private var searchField: some View {
        HStack(spacing: CNSpace.s2) {
            Image(systemName: "magnifyingglass").foregroundStyle(CNColor.textTertiary)
            TextField("Search commands or keys", text: $query)
                .textFieldStyle(.plain)
                .cnTextStyle(.body)
        }
        .padding(.horizontal, CNSpace.s3)
        .frame(minHeight: 40)
        .background(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous).fill(CNColor.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous).strokeBorder(CNColor.borderDefault))
    }

    private func sectionView(_ section: ShortcutAction.Section, _ actions: [ShortcutAction]) -> some View {
        VStack(alignment: .leading, spacing: CNSpace.s2) {
            Text(section.rawValue.uppercased()).cnTextStyle(.meta).foregroundStyle(CNColor.textTertiary)
                .padding(.leading, CNSpace.s1)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(actions) { action in
                    row(action)
                    if action != actions.last {
                        Rectangle().fill(CNColor.borderDefault).frame(height: 1).padding(.leading, 48)
                    }
                }
            }
            .background(RoundedRectangle(cornerRadius: CNRadius.lg, style: .continuous).fill(CNColor.bgSurface))
            .overlay(RoundedRectangle(cornerRadius: CNRadius.lg, style: .continuous).strokeBorder(CNColor.borderDefault))
            if section == .reader {
                Text("Tools in the reader use one key, without ⌘, when the page has focus: "
                     + ReaderTool.allCases.map { "\($0.key.uppercased()) \($0.title)" }.joined(separator: "  ")
                     + ". Return edits the selected annotation and Delete removes it.")
                    .cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, CNSpace.s1)
            }
        }
    }

    private func row(_ action: ShortcutAction) -> some View {
        VStack(alignment: .leading, spacing: CNSpace.s2) {
            HStack(spacing: CNSpace.s3) {
                Image(systemName: action.symbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(CNColor.textSecondary)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                Text(action.title).cnTextStyle(.body).foregroundStyle(CNColor.textPrimary)
                Spacer(minLength: CNSpace.s2)
                if shortcuts.isCustomized(action) {
                    Button {
                        if let problem = shortcuts.reset(action), let combo = action.defaultCombo {
                            notice = (action, shortcuts.message(for: problem, combo: combo))
                        } else if notice?.action == action {
                            notice = nil
                        }
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(CNColor.textSecondary)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Reset to \(action.defaultCombo?.display ?? "none")")
                    .accessibilityLabel("Reset \(action.title) to \(action.defaultCombo?.spokenName ?? "no shortcut")")
                }
                recorder(action)
            }
            if let notice, notice.action == action {
                Label(notice.text, systemImage: "exclamationmark.triangle.fill")
                    .cnTextStyle(.footnote)
                    .foregroundStyle(CNColor.errorText)
                    .padding(.leading, 36)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, CNSpace.s3)
        .padding(.vertical, 10)
        .cnAnimation(CNMotion.standard(), value: notice?.text)
    }

    private func recorder(_ action: ShortcutAction) -> some View {
        let isRecording = recording == action
        let combo = shortcuts.combo(for: action)
        let blocked = notice?.action == action
        return Button { isRecording ? stopRecording() : startRecording(action) } label: {
            Text(isRecording ? "Type shortcut…" : (combo?.display ?? "None"))
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isRecording ? CNColor.accentText : (combo == nil ? CNColor.textTertiary : CNColor.textPrimary))
                .padding(.horizontal, CNSpace.s3)
                .frame(minWidth: 116, minHeight: 32)
                .background(RoundedRectangle(cornerRadius: CNRadius.sm, style: .continuous)
                    .fill(isRecording ? CNColor.accentSubtle : CNColor.bgSubtle))
                .overlay(RoundedRectangle(cornerRadius: CNRadius.sm, style: .continuous)
                    .strokeBorder(isRecording ? (blocked ? CNColor.errorSolid : CNColor.borderFocus) : CNColor.borderDefault,
                                  lineWidth: isRecording ? 2 : 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(action.title) shortcut")
        .accessibilityValue(isRecording ? "Recording. Press the new shortcut, or Escape to cancel."
                                        : (combo?.spokenName ?? "None"))
        .accessibilityHint(isRecording ? "" : "Activate to record a new shortcut")
        #if os(iOS)
        .focusable(isRecording)
        .focused($focusedRecorder, equals: action)
        .onKeyPress(phases: .down) { press in
            guard recording == action else { return .ignored }
            handle(KeyCombo(press))
            return .handled
        }
        #endif
    }

    // MARK: Recording

    private func startRecording(_ action: ShortcutAction) {
        recording = action
        if notice?.action != action { notice = nil }
        shortcuts.isRecording = true
        #if os(macOS)
        monitor.start { event in handle(KeyCombo(event)) }
        #else
        focusedRecorder = action
        #endif
        AccessibilityNotification.Announcement("Press the new shortcut for \(action.title). Escape cancels.").post()
    }

    private func stopRecording() {
        recording = nil
        shortcuts.isRecording = false
        #if os(macOS)
        monitor.stop()
        #else
        focusedRecorder = nil
        #endif
    }

    private func handle(_ combo: KeyCombo?) {
        guard let action = recording, let combo else { return }
        let plain = !combo.command && !combo.control && !combo.option && !combo.shift
        if plain, combo.key == .escape {
            stopRecording()
            return
        }
        if plain, combo.key == .delete {
            shortcuts.clear(action)
            notice = nil
            stopRecording()
            AccessibilityNotification.Announcement("\(action.title) has no shortcut now.").post()
            return
        }
        if let problem = shortcuts.set(combo, for: action) {
            // Keep recording so another combination can be tried right away.
            notice = (action, shortcuts.message(for: problem, combo: combo))
            AccessibilityNotification.Announcement(notice!.text).post()
            return
        }
        notice = nil
        stopRecording()
        AccessibilityNotification.Announcement("\(action.title) is now \(combo.spokenName).").post()
    }
}

#if os(macOS)
/// Captures key presses for the recorder before the menu bar sees them, so ⌘ combinations can be recorded.
@MainActor
final class KeyMonitor {
    private var token: Any?

    func start(_ handler: @escaping @MainActor (NSEvent) -> Void) {
        stop()
        token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { handler(event) }
            return nil
        }
    }

    func stop() {
        if let token { NSEvent.removeMonitor(token) }
        token = nil
    }
}
#endif

#if DEBUG
/// Made-up notes for showing Garden to people, with your own notes left alone.
struct DemoSettings: View {
    @AppStorage(DemoMode.key) private var on = false

    var body: some View {
        Form {
            Section {
                Toggle("Demo notes", isOn: $on)
                if on != DemoMode.isOn {
                    Text("Quit Garden and open it again to \(on ? "see the demo notes" : "get your own notes back").")
                        .foregroundStyle(CNColor.textPrimary)
                }
            } footer: {
                Text("Shows made-up notes instead of yours. Your notes stay safe and hidden. Nothing you change in the demo is saved, and live captions are made up. Widgets show the made-up notes too, and Zotero is off. After you turn this off, open Garden once to bring your own widgets back.")
            }
        }
        .formStyle(.grouped)
    }
}
#endif
