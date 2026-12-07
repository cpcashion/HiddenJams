#!/bin/bash
# Mid-swipe shot: the UI test drags the front card right and holds it;
# meanwhile take a screenshot every ~0.7 s. Never exits non-zero.
set -u
UDID=$(cat udid.txt)
OUT=screens-out/swipe; mkdir -p "$OUT" screens-out/logs
xcrun simctl boot "$UDID" 2>/dev/null || true
bash tools/listing/statusbar.sh "$UDID"
export TEST_RUNNER_HJ_COVER_DIR="$PWD/listing-covers"
attempt() {
  local tag="$1"; shift
  local log="screens-out/logs/swipe-$tag.log"
  xcodebuild test-without-building -project HiddenJams.xcodeproj -scheme HiddenJams -configuration Debug \
    -destination "id=$UDID" -derivedDataPath dd \
    -only-testing:HiddenJamsUITests/ListingSwipeCaptureUITests/testHoldMidSwipe "$@" > "$log" 2>&1 &
  local pid=$!
  # Screenshot continuously while the test runs (its log is flushed late,
  # so don't wait for markers); stop when the test ends or after 300 shots.
  local i=0
  while kill -0 $pid 2>/dev/null && [ $i -lt 300 ]; do
    i=$((i+1))
    xcrun simctl io "$UDID" screenshot --type=png "$OUT/$tag-$(printf %03d $i).png" >/dev/null 2>&1 || true
    sleep 0.3
  done
  wait $pid 2>/dev/null
  grep -E "HJLISTING|Executed|error:|failed" "$log" | head -20
  return 0
}
attempt nosign CODE_SIGNING_ALLOWED=NO || true
ls -la "$OUT"
exit 0
