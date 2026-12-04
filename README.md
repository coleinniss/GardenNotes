# Garden

Garden is a notes app for **iPad and Mac**. It brings live captions, notes, PDFs and tags together in one place. The look is slow and quiet, themed on wind, gardens and plants.

It's built with SwiftUI. Its one third-party package is [FluidAudio](https://github.com/FluidInference/FluidAudio), which runs the open caption models. Notes are kept on your device. You can turn on iCloud sync to have the same notes on your Mac and iPad.

> **Status:** early version (0.1), in active development. The code still uses the app's first name, *CaptionNotes*, in folder, target and bundle names.

## What's new

### December 2026
- **iCloud sync (new, off by default):** notes, tags, tag colors, highlights, pictures, PDFs and recordings. Turn it on in **Settings › iCloud**.
- **Import:** bring in Markdown, text files, folders and Bear exports, with their tables and links.
- **Tables and links** from Bear now work on both iPad and Mac.
- **Cleaner links:** `[[Note title]]` shows as a link in tagged parts and annotations.
- **New libraries** start with six short notes that show you around Garden: *Welcome to Garden* links into the other five.

#### Caption model changes
Live captions can now use an **open speech model that runs on your device**, instead of only Apple's speech recognition.

- **What it is:** two open models from NVIDIA, run on Apple silicon through FluidAudio (Core ML). **Nemotron Speech Streaming 0.6B** writes the live captions, and **Parakeet TDT 0.6B v2** checks their punctuation.
- **Why:** Apple's recognizer starts over after every pause of about 1.4 seconds. It never hears what came before or after, so it guesses commas and periods badly, and a speaker catching their breath gets a period mid-sentence.
- **How it works now:**
  - Nemotron listens to the whole session as **one continuous stream**, so it keeps the context it needs to place commas.
  - A caption line ends **where the model ends a sentence**, not at a pause.
  - When a line is finished, Parakeet hears the same audio again. **Only its commas and periods are copied over**, matched word by word. If the two heard the line too differently, it's left as it is, so the words you see never change under you.
  - After about 3 seconds of quiet, or 4 minutes of talk with no long pause (at the next sentence break), the stream starts fresh. This keeps punctuation from thinning out in long sessions.
- **Download:** about 1 GB, once, from Hugging Face. Start it in **Settings › Microphone**, or Garden starts it in the background on Wi-Fi the first time you caption. It never downloads on cellular or Low Data Mode by itself.
- **Where it runs:** Macs and iPads with Apple silicon. iPads with less than 8 GB of memory skip the punctuation check. Intel Macs, and any device before the download finishes, use Apple's recognizer as before.
- **Privacy:** with the open model, speech never leaves the device.

#### Storage
- **Smaller recordings:** sessions are recorded in mono at 32 kbps, about 14 MB an hour (half the size, with no difference for speech).
- **Settings › Storage** shows what Garden uses on this device: recordings, PDFs, pictures, notes and the caption models. Files left behind by notes deleted from the Trash can be removed there.
- **How long to keep things:**
  - Recordings: **Keep 30 days** (then the audio is deleted, and the captions, highlights and notes stay), **Forever**, or **Save in iCloud**.
  - PDFs: **Keep on this device** or **Save in iCloud**.
  - **Save in iCloud** removes this device's copy of anything you haven't opened here for 30 days, and only after iCloud confirms it has the whole file. It downloads again when you open it.
- **One copy per PDF:** the same PDF added to several notes is stored once.

#### Bug fixes
- **PDF reader:** selecting a highlight, underline, box or drawing now shows a small menu to **change its code** (its color and #tag) or **Remove** it. Removing a highlight also takes its quote card out of the notes, and Undo puts both back.
- **PDF reader:** boxes drawn with the Area tool can be selected and removed. Before, they couldn't be clicked.
- **PDF reader:** menus now appear when you **lift your finger or release the click**, not as soon as you press.
- **PDF reader notes:** clicking a quote card in the notes opens the same small menu, to recode or remove it.
- **Mac:** right-clicking a PDF page shows Garden's own short menu (codes, Copy with Citation, Add to Notes, zoom) instead of the system menu.
- **Notes:** the toolbar at the bottom stays faint until you press it or point at it, so it doesn't cover your writing.

## Features

### Notes
- Garden opens on a new note, ready to type.
- **Formatting:** headings, bold, italic, underline, strikethrough, highlight, code, lists, quotes, checklists, tables, dates and web links.
- **Smart paste:** text copied from the web or a document keeps its headings, lists and tables.
- **Links:** `[[Note title]]` links one note to another. "Linked from" shows which notes link back, and renaming a note updates its links.
- **Images:** add from the camera (iPad), photos, files or the clipboard. Garden can also read the text in a picture.
- **Undo and redo** cover both the title and the text.
- **Trash:** notes are kept for 30 days before they're deleted.
- **Typography settings** change fonts, size, spacing and line width. Keyboard shortcuts can be changed too.

### Tags and the knowledge garden
- Type a `#tag` anywhere. Tags can be nested, like `#class/bio`, and color-coded.
- A tag files **the part of the note it's in** (a paragraph, heading section, list item or table row). A tag in the title, or alone on its own line, files the whole note.
- **Tagged parts** on a tag's page shows only those parts.
- The **knowledge garden** draws your tags as a round garden. Top-level tags are beds, tags are plants, and plants grow as you tag more.

### Live captions
- Captions appear on the left while you take notes on the right. Audio can be replayed with the captions afterward.
- Drag across words, or tap a line, then pick a **code** such as Question or Exam. The quote goes into your notes with its time and tag.
- A **codebook** is a set of codes. Use the built-in six colors or make your own.
- Choose and test a microphone, pause and resume, and change the caption size.

### PDFs
- Add PDFs by dragging them in or choosing a file.
- The reader has highlight, underline, sticky note, text, area, drawing and eraser tools, plus search.
- Coded highlights appear beside the PDF as quotes that cite the page. The original PDF is never changed.

### iCloud sync
- Uses your own private iCloud storage. Each person's notes stay separate.
- If a note's text changed on both devices, Garden keeps both versions. Highlights from both are combined.
- Pictures download by themselves. PDFs and recordings download when you open them, and highlights can be read before that.
- Turning sync off never deletes notes or files from your device.

### Connections
- **Apple Reminders:** optional two-way sync for checklists.
- **Zotero (Mac):** import papers, citations and annotations from the Zotero app on the same Mac. Nothing is sent back to Zotero.
- **Widgets:** New Note, To-do and Most Recent PDF.
- **Sharing:** shared spaces and roles are saved on this device only. Invites send a copy of the note through the system share sheet.

## How it works

```mermaid
flowchart LR
    Mic[Microphone] --> Engine[CaptionEngine]
    Engine -->|finished lines| Store[NoteStore]
    Editor[Note editor] <--> Store
    PDF[PDF reader] <--> Store
    Zotero[Zotero on Mac] --> Store
    Reminders[Apple Reminders] <--> Store
    Widgets[Widgets] <--> Store
    Store <--> Files[(JSON file and attachments)]
    Store --> Garden[Tags and knowledge garden]
    Store <--> Cloud[Private iCloud, if turned on]
    Files <--> Cloud
```

- **Notes are text.** Formatting, tags, links and checkboxes are stored as Markdown-style text. The editor draws them as bubbles, checkboxes and tables.
- **`NoteStore` holds the library.** Screens read and change notes through it. It saves a JSON file in Application Support, with PDFs, images and audio in an `Attachments` folder beside it.
- **A damaged library is never overwritten.** If the file can't be read, Garden leaves it alone and saves to a recovery file.
- **`CloudSync` syncs notes and `CloudFiles` syncs their files.** `SyncMerge` combines changes made on two devices.
- **`Router` handles navigation:** which note, PDF, session or page is open.
- **`CaptionEngine` makes captions.** On Apple silicon it uses open models through [FluidAudio](https://github.com/FluidInference/FluidAudio) (`SpeechModels`):
  - NVIDIA Nemotron Speech Streaming runs as one continuous stream (`NemotronStream`), and a line ends where it ends a sentence.
  - Parakeet TDT v2 then re-hears each finished line, and only its commas and periods are updated (`PunctuationFix`, in `CaptionText`).
  - Until the models are downloaded (about 1 GB, Settings › Microphone), or on Intel Macs, Apple's Speech framework (`SFSpeechRecognizer`) is used, and a pause of 1.4 seconds ends a line.
- **Garden works out tagged parts from the text.** `Passage` finds them, and `Garden` arranges them into beds and plants.

### Privacy
- iCloud sync is off until you turn it on. Notes then go to your private iCloud storage and nowhere else.
- Garden has no server of its own and no tracking.
- With the open caption model, speech is recognized on the device only. The models are downloaded once from Hugging Face.
- With Apple's recognizer, speech is recognized on the device when possible. If that isn't available or keeps failing, **audio may be sent to Apple's speech service**.
- Zotero import only talks to the Zotero app on the same Mac.
- Reminders sync uses whichever Reminders account you have set up, such as iCloud.

## Project structure

```text
├── App/
│   ├── CaptionNotes.xcodeproj    The app's Xcode project
│   ├── CaptionNotes/             App code
│   │   ├── Model/                Data, saving, captions, tags, sync
│   │   ├── Views/                Screens and controls
│   │   │   └── Reader/           PDF reader
│   │   ├── Router.swift          Navigation
│   │   └── Commands.swift        Menus and shortcuts
│   ├── CaptionNotesWidgets/      Widgets
│   ├── CaptionNotesTests/        Unit tests
│   ├── GardenUITests/            Undo tests and demo recordings (iPad)
│   └── Support/                  Info.plist and entitlements
├── Sources/CaptionNotesUI/       Design system (Swift package)
│   ├── Tokens/                   Colors, type, spacing, motion
│   ├── Components/               Reusable controls
│   ├── Widgets/                  Widget views and shared data
│   └── Gallery/                  Component gallery
├── Tests/                        Design system tests
├── Example/                      Gallery app project
├── MockData/                     Made-up notes for demos
└── Scripts/                      Demo recording
```

| To change… | Start in |
|---|---|
| Saving and the note format | `Model/NoteStore.swift`, `Model/Note.swift` |
| The editor | `Views/NoteEditor.swift`, `Views/NoteTextView.swift` |
| Live captions | `Model/CaptionEngine.swift`, `Views/LiveSessionViews.swift` |
| Codes and quotes | `Model/Codebook.swift`, `Model/LiveQuote.swift` |
| Tags and the garden | `Model/Passage.swift`, `Model/Garden.swift` |
| The PDF reader | `Views/PDFReaderView.swift`, `Views/Reader/` |
| iCloud sync | `Model/CloudSync.swift`, `Model/CloudFiles.swift`, `Model/SyncMerge.swift` |
| Importing notes | `Model/NoteImport.swift`, `Views/NoteImportView.swift` |
| Reminders, Zotero, widgets | `Model/RemindersSync.swift`, `Model/Zotero.swift`, `Model/WidgetSync.swift` |

Paths in this table are inside `App/CaptionNotes/`.

## Run it

**You need** iPadOS 18 or macOS 15 (or later) to run the app, and a recent version of Xcode to build it. It was last built with Xcode 27.2.

1. Open `App/CaptionNotes.xcodeproj`. Close any other Xcode window that has this folder open.
2. Choose the **Garden** scheme, or **Garden (Empty)** to start with no notes. Add the launch argument `-CNSampleNotes` for sample notes in a new library.
3. Choose an iPad simulator or **My Mac**, then press ⌘R. For a Mac or a real iPad, first set your own team under **Signing & Capabilities**. You may also need your own bundle IDs.

Live captions need microphone and speech recognition permission. The simulator can play scripted captions; see [MockData/README.md](MockData/README.md).

### Tests
- **App tests:** run the Garden scheme on an iPad simulator with ⌘U. Running them on a Mac opens Garden with your real library.
- **Design system tests:** run `swift test`.
- **Component gallery:** open `Example/CaptionNotesGallery.xcodeproj`.

## Known limits
- iCloud sync is new and needs more testing. Changes can take about 30 seconds to appear.
- Deleting a note doesn't remove its PDFs, pictures or recordings from iCloud yet.
- Turn on Reminders sync on only one device, or reminders may be doubled.
- No live co-editing.
- To use sync with your own build, you need a paid Apple Developer account and your own iCloud container.
- To build the widgets with your own account, you need your own app IDs and App Group.
- Captions don't label who is speaking, and some words may be lost between lines.
- Name alerts, "What did I miss?" and reading a PDF beside captions are in the code but turned off in live sessions.
- Synthesis notes are in the code, but their page controls have been removed for now.
- The title undo test on iPad fails some of the time.
- Zotero import needs more testing with real libraries.

## License

[MIT](LICENSE)
