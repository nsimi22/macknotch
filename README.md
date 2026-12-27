# Perch

A small Mac app that turns the notch into something useful. Hover over the notch to open it.

- **Media:** see and control what is playing in Spotify or Apple Music.
- **Calendar:** see what is next today and tomorrow.
- **Shelf:** drag files onto the notch, then drag them out later. Files are never copied or moved.

It also works on Macs and displays without a notch.

## Run it

You need macOS 14 or later and Xcode (or its command line tools).

```sh
scripts/build-app.sh
open build/Perch.app
```

To quit, use the Perch icon in the menu bar.

macOS asks for permission the first time you use music or the calendar. The default build is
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

## Known limits

- One screen at a time: the one with the notch, or else the main one.
- Spotify artwork loads from Spotify's servers. Some streamed Apple Music tracks have no artwork to show.
- Browser audio and other players are not supported.

Perch is an independent project with its own code, and is not affiliated with other notch apps.
