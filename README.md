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
| Health | Breaks, water, breathing, eye breaks, and [numbers from your iPhone](#iphone-health) |
| Screen Time | Time per app, off until you start it |
| Notifications | What other apps notified you about, off until you turn it on |
| Shelf | Keep files handy. They are never copied or moved |
| Clipboard | Text you copied lately, off until you turn it on |
| System, Bluetooth | Processor, memory, storage, and batteries |
| Code Reviews | What waits for you on GitHub, GitLab, Bitbucket, and Jira |
| Claude Code | Recent sessions, and permission prompts you can allow or deny |
| Assistant | Ask and translate with Claude Code, Ollama, or OpenAI |
| Teleprompter, Mirror | Read a script or check your camera under the notch |

Also:

- **Drop files** on the notch to keep, AirDrop, zip, turn into PNG, or trash them.
- **Snap windows** by dragging them to the notch. Turn this on in Settings.
- **Live activities** at the sides of the closed notch: music, timer, next event, volume,
  and Claude Code waiting for an answer.
- **⌃⌥N** opens and closes the notch from any app. Escape closes it too.
- **Profiles** show different modules at different times of day.
- **Volume and brightness** can show in the notch in place of the macOS display. Off by default.
- **Lock screen music.** Off by default.
- **Languages:** English, Chinese, Dutch, French, German, Italian, Japanese, Korean, Polish,
  Portuguese, and Spanish.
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

## Claude Code

- **Permission prompts:** open the Claude Code module and click **Answer Permission Prompts Here**.
  This adds a hook to `~/.claude/settings.json`, and keeps a copy of the old file beside it.
  Sessions that are already open may need a restart. The prompt still shows in the terminal, and
  the first answer counts. The button also removes the hook.
- **Assistant:** uses the Claude Code you are already signed in to, so it counts toward your
  Claude plan. Pick a session to ask with what it knows. The session itself is not changed, and
  the assistant cannot run commands or edit files.

## iPhone Health

There is no iPhone app. A shortcut on your iPhone can save the numbers for Perch:

1. In the Shortcuts app, add **Find Health Samples** for each number you want, such as today's steps.
2. Add a **Text** action with one number per line, such as `Steps: 8234`.
3. Add **Save File** to iCloud Drive, with a name ending in `.txt`. Turn off **Ask Where to Save**
   and turn on **Overwrite If File Exists**.
4. Run it once, then click **Connect iPhone Health** in the Health module and pick the file.

An automation in Shortcuts can run it every hour or so.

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
| `Languages` | Translations. The Mac build fails if one is missing |
| `Tests/PerchCoreTests` | Unit tests for `PerchCore` |

## What leaves your Mac

Nothing, unless you use one of these:

- **Weather** sends the city you typed, and then its coordinates, to open-meteo.com.
- **Lyrics** (off by default) sends the song's title, artist, album and length to lrclib.net.
- **Code Reviews** asks the services you connect, with tokens kept in your keychain.
- **Assistant** sends what you ask to Anthropic through Claude Code, or to OpenAI if you choose it.
  Ollama stays on your Mac.
- **Updates** asks GitHub for the newest version when you check, or daily if you turn that on.
- **Spotify covers** load from Spotify's servers.

## Known limits

- Some streamed Apple Music tracks have no cover to show.
- Browser audio and other players are not supported.
- Notifications can be read but not answered, and calls cannot be handled. macOS has no official
  way to do either. Perch reads Notification Center's own file, which needs Full Disk Access.
- Notifications, brightness, and lock screen music use parts of macOS that Apple can change at
  any time. If that happens they should simply stop showing.
- Perch tells you about a new version, but you replace the app yourself. Doing that automatically
  and safely needs a paid Apple Developer certificate.
- Bitbucket reviews come from your 15 most recently updated repositories.

## Publish a version

```sh
git tag v0.2.0
git push origin v0.2.0
```

GitHub then builds the app and adds it to the repository's releases. Without an Apple certificate,
macOS warns people who download it.

Perch is an independent project with its own code, and is not affiliated with other notch apps.
