# Mock data for Garden recordings

`garden-mock-library.json` is a made-up library for screen recordings and screenshots: a student's biology class, a stats class and a thesis.
- 14 notes: 3 saved live sessions with transcripts and caption marks, a PDF with highlights, a synthesis, shared spaces, to-dos and untagged notes.
- Tag colors.
- `liveSession`: the title, tags and caption script that stream in, word by word, during a live session.

Times are relative (`minutesAgo` / `daysAgo`), so the library always looks current. Edit the JSON to change what's on screen.
Caption marks point at transcript lines by index (`line`). `range` is `[start, length]` within that line.

## Demo mode
Settings › Demo › Demo notes, then quit and reopen Garden (DEBUG builds only). Your own notes, codebooks and watched names stay hidden, and nothing is saved.

## Use it (DEBUG builds only)
Launch arguments (in the scheme, or `xcrun simctl launch booted com.slowgarden.notes …`):

| Argument | What it does |
|---|---|
| `-CNMockData <path to garden-mock-library.json>` | Loads this library **in memory**. Your real library is never read or written. |
| `-CNMockLive` | Opens the mock live session with its captions streaming. |
| `-CNMockCaptions` | Any session started from the Start captions sheet streams the mock captions instead of listening to the mic. |
| `-CNStartIn all\|live\|untagged\|garden\|#tag` | Opens that view. |
| `-CNOpenNote "Title"` (+ `-CNOpenPDF`) · `-CNReviewSession "Title"` | Opens a note, its PDF, or a session's review screen. |

## Recordings
`Scripts/record-demos.sh` records one clip per test in `App/GardenUITests/DemoRecordingUITests.swift` to `Recordings/`.
It uses the booted iPad simulator, a clean 9:41 status bar and light mode. It cuts the test runner's startup and the home screen at the end.
`Scripts/record-demos.sh test02_LiveSessionStart` records one clip.
