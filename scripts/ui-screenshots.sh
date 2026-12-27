#!/bin/bash
# Saves pictures of the UI in build/screenshots: every screen with sample data, then the real
# app closed and hovered. Run build-app.sh first. It moves the mouse, so it is meant for CI.
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="$PWD/build/screenshots"
rm -rf "$OUT"
mkdir -p "$OUT"
swift run Perch --snapshots "$OUT"

open build/Perch.app
sleep 3
screencapture -x "$OUT/live-1-closed.png"

MOVER="$(mktemp -d)/move.swift"
cat > "$MOVER" <<'SWIFT'
import CoreGraphics
import Foundation

let screen = CGDisplayBounds(CGMainDisplayID())
for y in stride(from: 200.0, through: 8.0, by: -16.0) {
    CGEvent(
        mouseEventSource: nil, mouseType: .mouseMoved,
        mouseCursorPosition: CGPoint(x: screen.midX, y: y), mouseButton: .left
    )?.post(tap: .cghidEventTap)
    usleep(20_000)
}
SWIFT
swift "$MOVER"
sleep 1.5
screencapture -x "$OUT/live-2-hovered.png"
pkill -x Perch || echo "Perch was not running"
