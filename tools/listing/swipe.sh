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
  local waited=0
  while ! grep -qE "HJLISTING-SWIPE start|testHoldMidSwipe\]' started" "$log" 2>/dev/null; do
    sleep 1; waited=$((waited+1))
    if ! kill -0 $pid 2>/dev/null || [ $waited -gt 420 ]; then
      echo "swipe $tag: never started"; tail -40 "$log"; wait $pid 2>/dev/null; return 1
    fi
  done
  sleep 1
  for i in $(seq -w 1 45); do
    xcrun simctl io "$UDID" screenshot --type=png "$OUT/$tag-$i.png" >/dev/null 2>&1 || true
    sleep 0.7
  done
  wait $pid 2>/dev/null
  grep -E "HJLISTING|Executed|error:|failed" "$log" | head -20
  return 0
}
attempt nosign CODE_SIGNING_ALLOWED=NO || attempt adhoc CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual || true
ls -la "$OUT"
exit 0
