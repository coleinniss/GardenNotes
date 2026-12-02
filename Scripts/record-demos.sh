#!/bin/zsh
# Records Garden feature clips on an iPad simulator, using the mock library in MockData/.
# Each test in App/GardenUITests/DemoRecordingUITests.swift is one clip, saved to Recordings/.
#
#   Scripts/record-demos.sh                       # all clips
#   Scripts/record-demos.sh test02_LiveSessionStart test03_LiveSessionCaptions
#
# SIM can name another simulator (UDID); defaults to the booted iPad.
set -u
ROOT=${0:A:h:h}
OUT="$ROOT/Recordings"
DD="${DERIVED_DATA:-$ROOT/.build/demo-derived-data}"
MARKER=/tmp/cn-demo-marker
SIM=${SIM:-$(xcrun simctl list devices booted | grep -m1 iPad | grep -oE '[0-9A-F-]{36}')}
[[ -z "$SIM" ]] && { echo "Boot an iPad simulator first."; exit 1; }
mkdir -p "$OUT"

TESTS=("$@")
(( $#TESTS )) || TESTS=(test01_LibraryTour test02_LiveSessionStart test03_LiveSessionCaptions test04_SessionNoteAndReview
                       test05_SessionReviewSearch test06_KnowledgeGarden test07_PDFReader test08_Search)

echo "Building for $SIM…"
xcodebuild -project "$ROOT/App/CaptionNotes.xcodeproj" -scheme GardenUITests -destination "id=$SIM" \
  -derivedDataPath "$DD" build-for-testing -quiet || exit 1

# Clean status bar and light appearance for every clip.
xcrun simctl status_bar "$SIM" override --time "9:41" --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularMode notSupported
xcrun simctl ui "$SIM" appearance light

for t in $TESTS; do
  raw="$OUT/.raw-$t.mp4"; clip="$OUT/$t.mp4"
  rm -f "$raw" "$MARKER"
  xcrun simctl terminate "$SIM" com.captionnotes.CaptionNotes 2>/dev/null
  xcrun simctl io "$SIM" recordVideo --codec h264 --force "$raw" 2>/dev/null &
  rec=$!
  sleep 1.5
  start=$(python3 -c 'import time; print(time.time())')
  echo "▶ $t"
  xcodebuild -project "$ROOT/App/CaptionNotes.xcodeproj" -scheme GardenUITests -destination "id=$SIM" \
    -derivedDataPath "$DD" -parallel-testing-enabled NO -disable-concurrent-destination-testing test-without-building -only-testing:"GardenUITests/DemoRecordingUITests/$t" 2>&1 | tee "$OUT/.log-$t.txt" \
    | grep -E "error|failed|passed" | head -5
  kill -INT $rec; wait $rec 2>/dev/null
  offset=0
  [[ -f "$MARKER" ]] && offset=$(python3 -c "print(max(0, $(cat $MARKER) - $start + 0.8))")
  end=$(swift "$ROOT/Scripts/app-end-time.swift" "$raw" 2>/dev/null)   # cut the home screen after the app quits
  length=$(python3 -c "print(max(1, ${end:-0} - $offset))")
  avconvert -s "$raw" -o "$clip" -p PresetHighestQuality --start "$offset" --duration "$length" --replace >/dev/null 2>&1 \
    && rm -f "$raw" || mv "$raw" "$clip"
  echo "  saved $clip (${length%.*}s)"
done
xcrun simctl status_bar "$SIM" clear
