#!/bin/bash
# Static listing shots: launch the Debug app in HJ_LISTING_SHOT mode, one
# screen per launch, and take native simulator screenshots (1320x2868 on
# a Pro Max). Never exits non-zero.
set -u
UDID=$(cat udid.txt)
BID=com.chris.GettingStarted.HiddenJams
APP=$(find dd/Build/Products/Debug-iphonesimulator -maxdepth 1 -name '*.app' ! -name '*Runner*' | head -1)
OUT=screens-out; mkdir -p "$OUT/logs"
echo "app: $APP"
[ -z "$APP" ] && { echo "no app built"; exit 0; }
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b || true
bash tools/listing/statusbar.sh "$UDID"
xcrun simctl ui "$UDID" appearance dark || true
xcrun simctl install "$UDID" "$APP" || { echo "install failed"; exit 0; }
COVERS="$PWD/listing-covers"
for shot in ${LISTING_SHOTS:-slider player expanded home genres saved expanded2}; do
  xcrun simctl terminate "$UDID" "$BID" 2>/dev/null || true
  sleep 1
  SIMCTL_CHILD_HJ_LISTING_SHOT=$shot SIMCTL_CHILD_HJ_COVER_DIR="$COVERS" \
    xcrun simctl launch --stdout="$PWD/$OUT/logs/$shot.out" --stderr="$PWD/$OUT/logs/$shot.err" "$UDID" "$BID" || echo "launch $shot failed"
  sleep 10
  xcrun simctl io "$UDID" screenshot --type=png "$OUT/$shot-a.png" || echo "shot $shot-a failed"
  sleep 4
  xcrun simctl io "$UDID" screenshot --type=png "$OUT/$shot-b.png" || echo "shot $shot-b failed"
done
xcrun simctl terminate "$UDID" "$BID" 2>/dev/null || true
ls -la "$OUT"
exit 0
