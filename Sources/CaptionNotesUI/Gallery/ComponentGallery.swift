//  ComponentGallery.swift
//  A test bench for every component and state, mirroring Figma page 02 Components.
//  Run on iPad and Mac: sidebar lists components; the detail shows every state, live and interactive.
//  Toolbar controls: appearance (light/dark), Dynamic Type size and caption text size.

import SwiftUI

public struct ComponentGallery: View {
    enum Item: String, CaseIterable, Identifiable {
        case tokens = "Tokens", typography = "Type ramp"
        case button = "Button", signIn = "Sign-in Button", textField = "Text Field", banner = "Banner", toast = "Toast"
        case tagChip = "Tag Chip", checkbox = "Checkbox Row", toggle = "Toggle", toolbar = "Toolbar + format bar"
        case swatch = "Color Swatch", segmented = "Segmented Control", dots = "Progress Dots", live = "Live Badge"
        case navRow = "Nav Row", permission = "Permission Card", caption = "Caption Line", annotation = "Annotation Card"
        case navigator = "Annotation Navigator", link = "Link Preview", noteCell = "Note Cell", image = "Image Block"
        case reminder = "Reminder Row", sync = "Sync Status", participant = "Participant Row"
        var id: String { rawValue }
    }

    @State private var selection: Item? = .button
    @State private var scheme: ColorScheme? = nil
    @State private var typeSize: DynamicTypeSize = .large
    @State private var reader = ReaderSettings()

    public init() {}

    public var body: some View {
        NavigationSplitView {
            List(Item.allCases, selection: $selection) { item in
                Text(item.rawValue).cnTextStyle(.callout).tag(item)
            }
            .navigationTitle("Components")
            #if os(macOS)
            .navigationSplitViewColumnWidth(min: 220, ideal: 240)
            #endif
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: CNSpace.s6) {
                    Text(selection?.rawValue ?? "").cnTextStyle(.h1)
                    detail(selection ?? .button)
                }
                .padding(CNSpace.s8)
                .frame(maxWidth: 820, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(CNColor.bgCanvas)
            .toolbar { controls }
        }
        .preferredColorScheme(scheme)
        .dynamicTypeSize(typeSize)
        .environment(\.readerSettings, reader)
        .tint(CNColor.accentDefault)
    }

    @ToolbarContentBuilder private var controls: some ToolbarContent {
        ToolbarItemGroup {
            Picker("Appearance", selection: $scheme) {
                Text("System").tag(ColorScheme?.none)
                Text("Light").tag(ColorScheme?.some(.light))
                Text("Dark").tag(ColorScheme?.some(.dark))
            }
            .pickerStyle(.segmented).frame(width: 220)
            Menu("Text size") {
                Picker("Dynamic Type", selection: $typeSize) {
                    ForEach([DynamicTypeSize.small, .large, .xLarge, .xxLarge, .xxxLarge, .accessibility1, .accessibility3], id: \.self) {
                        Text(String(describing: $0)).tag($0)
                    }
                }
            }
            Menu("Captions \(Int(reader.captionSize)) pt") {
                ForEach([16, 20, 24, 28, 32], id: \.self) { s in Button("\(s) pt") { reader.captionSize = CGFloat(s) } }
            }
        }
    }

    // MARK: - Details

    @ViewBuilder private func detail(_ item: Item) -> some View {
        switch item {
        case .tokens: TokensDemo()
        case .typography: TypeRampDemo()
        case .button: ButtonDemo()
        case .signIn:
            states {
                ForEach(SignInButton.Provider.allCases, id: \.self) { p in
                    row(p.rawValue.capitalized) {
                        HStack { ForEach(SignInButton.State.allCases, id: \.self) { s in SignInButton(p, state: s) {} } }
                    }
                }
            }
        case .textField: TextFieldDemo()
        case .banner:
            states {
                Banner(.info, title: "Captions work best close to the speaker", message: "Place your device within 2 m, or connect the room mic.", actionTitle: "Got it") {}
                Banner(.success, title: "Account created", message: "Your notes will sync across iPad, iPhone and Mac.", actionTitle: "Got it") {}
                Banner(.warning, title: "Low caption confidence", message: "Dotted words may be wrong. Tap one to fix it.", actionTitle: "Review words") {}
                Banner(.error, title: "Microphone is off", message: "Captions need the mic. Turn it on in Settings.", actionTitle: "Open Settings") {}
            }
        case .toast: ToastDemo()
        case .tagChip:
            states { HStack { TagChip("#class/bio") {}; TagChip("#class/bio", variant: .selected) {}; TagChip("#exam", variant: .suggested) {} } }
        case .checkbox: CheckboxDemo()
        case .toggle: ToggleDemo()
        case .toolbar: ToolbarDemo()
        case .swatch: SwatchDemo()
        case .segmented: SegmentedDemo()
        case .dots: DotsDemo()
        case .live:
            states { HStack { LiveBadge(.live(elapsed: 876)); LiveBadge(.paused); LiveBadge(.reconnecting); LiveBadge(.micOff) } }
        case .navRow:
            states {
                NavRow("Today", symbol: "sun.max", count: 3, isSelected: true)
                NavRow("All notes", symbol: "tray.full", count: 48)
                NavRow("bio", symbol: "number", count: 19, indent: 1)
            }.frame(maxWidth: 280)
        case .permission:
            states {
                PermissionCard(.microphone, state: .notAsked, onAllow: {}, onOpenSettings: {})
                PermissionCard(.speech, state: .granted, onAllow: {}, onOpenSettings: {})
                PermissionCard(.camera, state: .denied, onAllow: {}, onOpenSettings: {})
            }
        case .caption: CaptionDemo()
        case .annotation: AnnotationDemo()
        case .navigator: NavigatorDemo()
        case .link:
            states {
                HStack { Text("Start with"); LinkPreview(.noteLink(title: "Lecture 9: Cell energy")) }
                LinkPreview(.webLink(url: "example.edu/cell-respiration"))
                LinkPreview(.webCard(title: "[Website title]", site: "example.edu", description: "[First line of the page description]"))
                LinkPreview(.pdfCard(title: "Ch. 7 Cellular respiration", pages: 34, highlights: 12, linkedTo: "Lecture 9 at 14:02"))
                LinkPreview(.loading)
                LinkPreview(.failed(site: "example.edu"))
            }
        case .noteCell:
            states {
                NoteCell(.init(kind: .note, title: "Questions for office hours", snippet: "Do plant cells need both organelles?", tags: ["#question"], timeText: "9:41"))
                NoteCell(.init(kind: .liveSession(minutes: 42), title: "Lecture 9: Cell energy", snippet: "3 caption clips  1 summary  4 highlights", tags: ["#class/bio", "#exam"], timeText: "9:41"))
                NoteCell(.init(kind: .pdf(highlights: 12), title: "Ch. 7 Cellular respiration", snippet: "Linked to Lecture 9 at 14:02", tags: ["#class/bio"], timeText: "Nov 12"))
                NoteCell(.init(kind: .image(count: 2), title: "Whiteboard, Nov 12", snippet: "Electron transport chain sketch", tags: ["Untagged"], timeText: "Nov 12"))
            }
        case .image:
            states {
                ImageBlock(.uploading(progress: 0.6)); ImageBlock(.ready); ImageBlock(.selected)
                ImageBlock(.failed(reason: "Couldn’t add this image (over 25 MB)."))
            }
        case .reminder: ReminderDemo()
        case .sync:
            states { HStack { ForEach(SyncStatusView.Status.allCases, id: \.self) { SyncStatusView($0) } } }
        case .participant:
            states {
                VStack(spacing: 0) {
                    ParticipantRow(.init(name: "Cole", role: .owner, isCurrentUser: true), canManage: true)
                    Divider()
                    ParticipantRow(.init(name: "Jensen", role: .canEdit), canManage: true)
                    Divider()
                    ParticipantRow(.init(name: "Dr. Kim", role: .viewOnly), canManage: true)
                    Divider()
                    ParticipantRow(.init(name: "alex@example.com", role: .invited), canManage: true)
                }
                .clipShape(RoundedRectangle(cornerRadius: CNRadius.lg)).overlay(RoundedRectangle(cornerRadius: CNRadius.lg).strokeBorder(CNColor.borderDefault))
                AvatarStack([.init(name: "Cole", role: .owner), .init(name: "Jensen", role: .canEdit), .init(name: "Alex", role: .invited)])
            }
        }
    }

    private func states<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: CNSpace.s4) { content() }
    }
    private func row<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) { Text(title).cnTextStyle(.meta).foregroundStyle(CNColor.textTertiary); content() }
    }
}

// MARK: - Interactive demos (stateful)

private struct TokensDemo: View {
    let colors: [(String, Color)] = [("bgCanvas", CNColor.bgCanvas), ("bgSurface", CNColor.bgSurface), ("bgSubtle", CNColor.bgSubtle), ("bgSunken", CNColor.bgSunken),
        ("textPrimary", CNColor.textPrimary), ("textSecondary", CNColor.textSecondary), ("textTertiary", CNColor.textTertiary), ("accentDefault", CNColor.accentDefault),
        ("successBg", CNColor.successBg), ("warningBg", CNColor.warningBg), ("errorBg", CNColor.errorBg), ("infoBg", CNColor.infoBg)]
    var body: some View {
        VStack(alignment: .leading, spacing: CNSpace.s4) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))], spacing: 12) {
                ForEach(colors, id: \.0) { name, c in
                    VStack(alignment: .leading, spacing: 4) {
                        RoundedRectangle(cornerRadius: CNRadius.md).fill(c).frame(height: 56)
                            .overlay(RoundedRectangle(cornerRadius: CNRadius.md).strokeBorder(CNColor.borderDefault))
                        Text(name).cnTextStyle(.meta)
                    }
                }
            }
            HStack { ForEach(HighlightColor.allCases) { h in VStack { Circle().fill(h.fill).frame(width: 36, height: 36); Text(h.defaultTag).cnTextStyle(.meta) } } }
        }
    }
}

private struct TypeRampDemo: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(CNTextStyle.allCases, id: \.self) { s in
                HStack(alignment: .firstTextBaseline, spacing: 20) {
                    Text("\(s.rawValue)  \(Int(s.size))/\(Int(s.lineHeight))").cnTextStyle(.meta).foregroundStyle(CNColor.textTertiary).frame(width: 160, alignment: .leading)
                    Text("Notes that are easy on the eyes").cnTextStyle(s)
                }
            }
            Divider()
            ReaderText("Mitochondria produce most of the cell’s usable energy through oxidative phosphorylation. Electrons pass along a chain of proteins in the inner membrane, pumping protons across it.")
        }
    }
}

private struct ButtonDemo: View {
    @State private var loading = false
    var body: some View {
        Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            ForEach(CNButton.Style.allCases, id: \.self) { style in
                GridRow {
                    CNButton("Continue", style: style) {}
                    CNButton("Continue", style: style) {}.disabled(true)
                    CNButton("Continue", style: style, isLoading: loading) { loading = true; Task { try? await Task.sleep(for: .seconds(2)); loading = false } }
                }
            }
        }
        Text("Third column: tap to see Loading for 2 s. Press and hold any button to see Pressed.").cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
    }
}

private struct TextFieldDemo: View {
    @State private var a = ""
    @State private var b = "cole@example"
    @State private var c = "cole@example.com"
    var body: some View {
        VStack(spacing: CNSpace.s5) {
            CNTextField("Email", text: $a, placeholder: "name@university.edu", helper: "We’ll send a 6-digit code to this address.")
            CNTextField("Email", text: $b, validation: .error("Enter a full email, like name@school.edu"))
            CNTextField("Email", text: $c, validation: .success("Email verified"))
            CNTextField("Email", text: $c, helper: "Signed in with Apple. Email can’t be changed here.").disabled(true)
        }.frame(maxWidth: 420)
    }
}

private struct ToastDemo: View {
    @State private var toast: Toast?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                CNButton("Neutral", style: .secondary) { toast = Toast(.neutral, "Saved to #class/bio") }
                CNButton("Success", style: .secondary) { toast = Toast(.success, "Synced to Mac") }
                CNButton("Error", style: .secondary) { toast = Toast(.error, "Couldn’t sync", actionTitle: "Retry") }
                CNButton("Undo", style: .secondary) { toast = Toast(.undo, "Annotation removed", actionTitle: "Undo") }
            }
            ToastView(Toast(.undo, "Annotation removed", actionTitle: "Undo"))
        }
        .frame(maxWidth: .infinity, minHeight: 260, alignment: .top)
        .toastHost($toast)
    }
}

private struct CheckboxDemo: View {
    @State private var a = false
    @State private var b = true
    var body: some View {
        VStack(spacing: 0) {
            CheckboxRow("Return library books", isOn: $a)
            CheckboxRow("Pick up prescription", isOn: $b)
            CheckboxRow("Disabled item", isOn: .constant(false)).disabled(true)
        }.frame(maxWidth: 420)
    }
}

private struct ToggleDemo: View {
    @State private var on = true
    var body: some View {
        Toggle("Alert me when my name is said", isOn: $on).cnTextStyle(.callout).tint(CNColor.accentDefault).frame(maxWidth: 420)
    }
}

private struct ToolbarDemo: View {
    @State private var heading: Int? = 1
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 2) {
                ToolbarButton("Bold", glyph: "B") {}
                ToolbarButton("Heading 1", glyph: "H1", isActive: true) {}
                ToolbarButton("Disabled", glyph: "H2") {}.disabled(true)
            }
            FormatToolbar(activeHeading: $heading, onTool: { _ in }, onCaptions: {}, onHide: {})
        }
    }
}

private struct SwatchDemo: View {
    @State private var c: HighlightColor = .peach
    var body: some View { VStack(alignment: .leading) { ColorSwatchRow(selection: $c); Text("Selected: \(c.name) → \(c.defaultTag)").cnTextStyle(.footnote) } }
}

private struct SegmentedDemo: View {
    @State private var s = "All"
    var body: some View { CNSegmentedControl(["All", "Captions", "PDFs"], selection: $s) { $0 }.frame(maxWidth: 420) }
}

private struct DotsDemo: View {
    @State private var i = 0
    var body: some View {
        HStack(spacing: 24) { ProgressDots(count: 4, current: i); CNButton("Next", style: .secondary) { i = (i + 1) % 4 }.frame(width: 140) }
    }
}

private struct CaptionDemo: View {
    @State private var selected = false
    var body: some View {
        let text = "That process is called oxidative phosphorylation, and it will be on the exam."
        let r = text.range(of: "oxidative phosphorylation")!
        VStack(alignment: .leading, spacing: 8) {
            CaptionLine(.init(speaker: "Dr. Reyes", time: "14:02", text: "The mitochondria make most of the cell’s usable energy."), isSelected: selected)
                .onTapGesture { selected.toggle() }
            CaptionLine(.init(speaker: "Dr. Reyes", time: "14:11", text: text, highlight: .peach, tag: "#exam"))
            CaptionLine(.init(speaker: "Dr. Reyes", time: "14:11", text: text, lowConfidence: [r]))
            CaptionLine(.init(speaker: "Dr. Reyes", time: "now", text: "So the two organelles work together…", isFinal: false))
        }
        Text("Tap the first line to select it. Use the toolbar to change caption size.").cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
    }
}

private struct AnnotationDemo: View {
    @State private var model = AnnotationModel(source: "PDF  Ch. 7 Cellular respiration  p. 12",
        quote: "Electrons pass along a chain of proteins, pumping protons across the membrane.",
        comment: "Same idea Dr. Reyes said at 14:11.", color: .peach, tags: ["#exam", "#class/bio/cells"])
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            AnnotationCard($model)
            Text("Tap → Selected  Color → Edit color  Remove → inline confirm → Removed  Undo").cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
        }.frame(maxWidth: 420)
    }
}

private struct NavigatorDemo: View {
    @State private var i = 2
    var body: some View {
        AnnotationNavigator(index: i, total: 12, filterTitle: "All colors", onPrevious: { i = max(0, i - 1) }, onNext: { i = (i + 1) % 12 })
    }
}

private struct ReminderDemo: View {
    @State private var items: [ReminderModel] = [
        .init(title: "Return library books", due: .now.addingTimeInterval(-60 * 60 * 20), sourceTitle: "Errands", tag: "#todo"),
        .init(title: "Email Dr. Kim re: ch. 2", due: .now.addingTimeInterval(40 * 60), sourceTitle: "Advisor meeting", tag: "#thesis"),
        .init(title: "Send IRB amendment", due: .now.addingTimeInterval(60 * 60 * 48), sourceTitle: "Advisor meeting", tag: "#thesis"),
        .init(title: "Make flashcards for §7.4–7.5", due: .now.addingTimeInterval(60 * 60 * 6), sourceTitle: "Midterm plan", tag: "#exam", assignee: "Jensen"),
        .init(title: "Pick up poster", isDone: true, sourceTitle: "Lab meeting", tag: "#lab"),
    ]
    var body: some View {
        VStack(spacing: 10) { ForEach($items) { $item in ReminderRow($item) } }.frame(maxWidth: 520)
        Text("Tap a row to expand the inline editor; tap the circle to complete.").cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
    }
}
