#!/bin/bash
# Apple-style clean status bar: 9:41, full signal, full battery.
UDID="$1"
xcrun simctl status_bar "$UDID" override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 --operatorName '' --batteryState charged --batteryLevel 100 || \
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 || true
