#!/bin/bash
# Saves pictures of the UI in build/screenshots: every screen with sample data, then the real
# app closed, hovered, and with a note typed into it. Run build-app.sh first. It moves the
# mouse and types, so it is meant for CI.
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="$PWD/build/screenshots"
rm -rf "$OUT"
mkdir -p "$OUT"
swift run Perch --snapshots "$OUT"

INPUT="$(mktemp -d)/input.swift"
cat > "$INPUT" <<'SWIFT'
import CoreGraphics
import Foundation

let screen = CGDisplayBounds(CGMainDisplayID())
func mouse(_ type: CGEventType, _ point: CGPoint) {
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?
        .post(tap: .cghidEventTap)
    usleep(20_000)
}
func click(_ point: CGPoint) {
    mouse(.mouseMoved, point)
    mouse(.leftMouseDown, point)
    mouse(.leftMouseUp, point)
    usleep(700_000)
}
switch CommandLine.arguments.last {
case "hover":
    for y in stride(from: 200.0, through: 8.0, by: -16.0) { mouse(.mouseMoved, CGPoint(x: screen.midX, y: y)) }
case "modules":
    // The icons are 34 points apart, starting at the left edge of the 720-point notch.
    for index in 0..<20 { click(CGPoint(x: screen.midX - 330 + Double(index) * 34, y: 41)) }
case "note":
    // The New Note button, then the middle of the editor.
    click(CGPoint(x: screen.midX, y: 180))
    click(CGPoint(x: screen.midX + 80, y: 150))
    let text = Array("Typed in the notch".utf16)
    for isDown in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: isDown)
        event?.keyboardSetUnicodeString(stringLength: text.count, unicodeString: text)
        event?.post(tap: .cghidEventTap)
    }
case "leave":
    // Clicking the desktop gives the keyboard back, which lets the notch close.
    click(CGPoint(x: 60, y: 500))
default: break
}
SWIFT
swiftc -o "$INPUT.bin" "$INPUT"
BUNDLE_ID="$(plutil -extract CFBundleIdentifier raw build/Perch.app/Contents/Info.plist)"
still_running() { pgrep -x Perch > /dev/null || { echo "Perch stopped running $1"; exit 1; }; }

# As a new user gets it, with every module on.
open build/Perch.app
sleep 3
screencapture -x "$OUT/live-0-first-launch.png"
"$INPUT.bin" hover
sleep 1
"$INPUT.bin" modules
screencapture -x "$OUT/live-0-last-module.png"
still_running "while going through the modules"
pkill -x Perch
sleep 1

# In German, which has the longest words.
"$INPUT.bin" leave
open build/Perch.app --args -AppleLanguages "(de)"
sleep 3
"$INPUT.bin" hover
sleep 1
screencapture -x "$OUT/live-0-german.png"
still_running "in German"
pkill -x Perch
sleep 1

# Only the notes module, so its button is at a known place.
defaults write "$BUNDLE_ID" disabledModules -array \
    dashboard media calendar day tasks timer weather health screenTime notifications shelf clipboard system devices \
    reviews agents assistant prompter mirror
"$INPUT.bin" leave
open build/Perch.app
sleep 3
screencapture -x "$OUT/live-1-closed.png"
"$INPUT.bin" hover
sleep 1.5
screencapture -x "$OUT/live-2-hovered.png"
"$INPUT.bin" note
sleep 1
screencapture -x "$OUT/live-3-typed.png"
"$INPUT.bin" leave
sleep 1.5
screencapture -x "$OUT/live-4-closed-again.png"
still_running "after typing"
pkill -x Perch
