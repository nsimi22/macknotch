# Perch

A small Mac app that turns the notch into something useful. Hover over the notch to open it.

## What it does

| Module | What you get |
|---|---|
| Dashboard | Now playing, next event, weather, favorite apps, quick toggles |
| Media | Control Spotify and Apple Music, with optional lyrics |
| Calendar, Day Progress | What is next, and how much of today is left |
| Tasks | Your Reminders: see, add, complete |
| Notes | Quick notes |
| Focus Timer | Work and break sessions |
| Weather | Forecast for a city you choose |
| Health | Breaks, water, breathing, eye breaks |
| Screen Time | Time per app, off until you start it |
| Shelf | Keep files handy. They are never copied or moved |
| Clipboard | Text you copied lately, off until you turn it on |
| System, Bluetooth | Processor, memory, storage, and batteries |
| Code Reviews | GitHub pull requests that wait for you |
| Claude Code | Recent sessions, view only |
| Assistant | Ask and translate with a local AI model through Ollama |
| Teleprompter, Mirror | Read a script or check your camera under the notch |

Also:

- **Drop files** on the notch to keep, AirDrop, zip, turn into PNG, or trash them.
- **Snap windows** by dragging them to the notch. Turn this on in Settings.
- **Live activities** at the sides of the closed notch: music, timer, next event, volume.
- **⌃⌥N** opens and closes the notch from any app. Escape closes it too.
- Any module can open in its own window, and any module can be turned off.

It also works on Macs and displays without a notch.

## Run it

You need macOS 14 or later and Xcode (or its command line tools).

```sh
scripts/build-app.sh
open build/Perch.app
```

To quit, use the Perch icon in the menu bar.

macOS asks for permission the first time you use a module that needs it. The default build is
signed for your Mac only, so macOS may ask again after a rebuild. To avoid that, set
`SIGN_IDENTITY` to the name of a signing certificate.

## Test it

```sh
swift test
```

Each pull request also saves pictures of the app, under `ui-screenshots` on its Mac build run.

## Layout

| Folder | What is in it |
|---|---|
| `Sources/PerchCore` | Logic with no Mac UI code: sizes, opening and closing, parsing. Tested, and builds on Linux |
| `Sources/Perch` | The app: window, views, music, calendar |
| `Tests/PerchCoreTests` | Unit tests for `PerchCore` |

## What leaves your Mac

Nothing, unless you use one of these:

- **Weather** sends the city you typed, and then its coordinates, to open-meteo.com.
- **Lyrics** (off by default) sends the song's title, artist, album and length to lrclib.net.
- **Code Reviews** asks GitHub, with a token kept in your keychain.
- **Spotify covers** load from Spotify's servers.

## Known limits

- Some streamed Apple Music tracks have no cover to show.
- Browser audio and other players are not supported.
- Not included: reading other apps' notifications, music on the lock screen, automatic updates.

Perch is an independent project with its own code, and is not affiliated with other notch apps.
