# Tray

A modular macOS notch utility. Tray turns the MacBook notch into a Dynamic Island-style panel with Apple Music and Spotify controls, a per-app volume mixer, calendar and task reminders, habit nudges, a focus timer with work music, a file shelf and more, plus a small cat that lives on the edge of the notch.

Built with **Swift, SwiftUI and AppKit** as a plain **Swift Package** — no Xcode project, no Xcode install required.

## What's new in v1.1.1

- **Reorder quick to-dos:** drag a to-do up or down to put the important ones first, or right-click and choose **Move to Top**. Completed to-dos always stay below the ones still to do.

## What's new in v1.1.0

- **Calendar reminders** for Apple and Google events, with **Start Working**, **In 5 min** and **Skip**. Start Working runs a focus session as long as the event.
- **Spotify** playback in the Music tab, plus song search and your playlists once you [connect your account](#spotify-account).
- **Work music:** a Spotify playlist of your choice during focus sessions, switchable and stoppable at any time.
- **Focus timer:** type durations directly, up to 240 min of work and 120 min of rest.
- **File shelf:** dragging files into apps such as WhatsApp now works.

## Features

| Tab | What it does |
| --- | --- |
| **Music** | Works with **Apple Music** and **Spotify**: the tab follows whichever app most recently started playing, and when both are open a picker switches between them. Three views for Apple Music. **Now Playing:** artwork, title, artist, album, the playlist it's from, progress scrubbing, play/pause, next, previous, plus shuffle and repeat buttons. **Search:** type to search your library and every playlist, click a result to play it (it plays inside the playlist it was found in, so the sequence continues from there). **Playlists:** pick a playlist to play it, with a **In order / Shuffle** switch that sets how it plays. Spotify gets Now Playing with the same controls (repeat is on/off only), plus **Search** (songs) and **Playlists** once you [connect your account](#spotify-account). |
| **Volume Mixer** | Lists apps that are playing audio and gives each its own volume slider and mute toggle (CoreAudio process taps, macOS 14.4+). |
| **Tasks** | Apple Reminders via EventKit (view, check off, add) plus a quick local to-do list saved as JSON. Drag to-dos to reorder them (or right-click → **Move to Top**); completed ones always stay below open ones. |
| **Calendar** | Reminds you of timed events from your **Apple** and **Google** calendars (choose All, Apple or Google, and tick individual calendars), at the start or 5 / 10 min before. The reminder stays on the notch until you pick **Start Working** (runs a focus session as long as the event), **In 5 min** (reminds you again) or **Skip**. All-day, cancelled and declined events are ignored. |
| **Habit Nudges** | Custom recurring reminders — interval based ("Drink water" every 35 min) or time based ("Go to gym" daily at 16:00). Choose **which weekdays** each one runs, set global **quiet hours** (e.g. 22:00–07:00, crossing midnight is fine) during which nudges stay silent, and **snooze** a nudge for 10 min, 30 min or 1 h right from its banner (a snoozed nudge returns when the snooze ends, waiting out quiet hours if needed). Pick an emoji for each nudge. Shown as a banner on the notch; dismiss with a click or swipe. |
| **Focus Timer** | Pomodoro with configurable work/rest minutes (type them or use the steppers), start/pause/reset, automatic work ↔ rest transitions and a progress ring on the collapsed notch. **Work music:** Spotify starts when a work session starts and pauses when the timer pauses, rests or ends. Choose a playlist (also mid-session, which switches right away), or press Stop. Add playlists with **Paste Link**, or sign in to list yours; turn off **Play when I start working** if you don't want it. |
| **File Shelf** | Drop files on the notch to park them; drag them back out into any app or Finder. "Clear Shelf" empties it. |
| **Mirror** | Front camera in a rounded preview for a 5-second appearance check; the camera (and its light) switches fully off afterwards or when you close the tab. |
| **App Dock** | Favorite and recently used apps; one click launches or switches. Right-click to pin/unpin. |
| **Gaze & Posture** | Optional Vision-based monitor that samples the camera in short, low-frame-rate bursts to nudge you about slouching, sitting too close and low blink rate. Processed on-device, nothing stored. |
| **Clean Mode** | Locks keyboard, trackpad and mouse for 15 s–2 min so you can wipe your MacBook. Unlock early by holding **⌃ ⌥ ⌘ + Esc** for 2 seconds. |
| **Settings** | Hover behavior, full-screen hiding, sounds, and the notch pet (including uploading your own). |

Also:

- **Live download progress** — while something downloads to `~/Downloads`, the bottom edge of the notch outline (and its bottom rounded corners) works as a determinate progress bar: the highlight starts at the far left and its end follows the real completion fraction (0% highlights nothing, 50% the left half, 100% the whole edge), then fades out when the download finishes or is cancelled. No numbers are shown. Tray reads the progress that downloading apps publish to macOS (the same data Finder uses — Safari, Chrome and Firefox publish it), with Safari's `.download` bundle as a fallback. If an app reports no size at all, only the faint track is shown (no fake animation).
- **Notch pet** — a vector cat sitting on the edge of the notch. It sleeps (with Zzz) when idle, sits behind a laptop looking focused while a Pomodoro work session runs, bobs its head while Apple Music or Spotify plays, and jumps when a focus session ends or a to-do or reminder is checked off. It also sits beside your lists in the Tasks tab so you can watch it celebrate.
- **Smart auto-hide** — Tray hides itself while another app is in native full screen.

### Layout overview

```
        ┌────────── hardware notch ──────────┐
 ┌──────┴───────┐                    ┌───────┴──────┐
 │  🐱 pet ear  │       (notch)      │ status ear   │   ← collapsed: pet left, music / timer / clean
 └──────────────┘                    └──────────────┘     status right
                       hover or click
 ┌──────────────────────────────────────────────────┐
 │ ♪ 🎚 ☑ 📅 🔔 ⏱     (notch)    📥 📷 ▦ 👁 ✋ ⚙      │   ← expanded: tab icons wrap the notch
 │                                                  │
 │                 active tab content               │
 └──────────────────────────────────────────────────┘
```

### Gestures

- **Hover** the notch (or click it) to expand; move away to collapse. Pin it open from Settings or the menu bar item.
- **Two-finger horizontal swipe** on the notch:
  - on the tab icons → previous/next tab;
  - on the Music tab's Now Playing view → previous/next track;
  - on any other tab → previous/next tab;
  - while a nudge banner is showing → dismiss it (calendar reminders stay until you answer them);
  - while collapsed and music is playing → skip track.

## Feature requests

Need something Tray doesn't do yet? Tell me what you'd like by [opening an issue](https://github.com/abhiraj-21/Tray/issues/new) and I'll implement the requested features in upcoming releases.

## Requirements

- macOS **14.4 or later** (per-app volume uses CoreAudio process taps introduced in 14.4). Best on a notched MacBook; other displays get a centered pill at the top of the screen.
- Swift 5.9+ toolchain — the Xcode Command Line Tools are enough (`xcode-select --install`).

> **Command Line Tools only?** Newer SDKs declare SwiftUI macros (such as `@State`) whose compiler plugin ships only inside Xcode. `build_app.sh` handles this automatically by selecting a compatible installed SDK; for `swift run` use `source Scripts/use_compatible_sdk.sh` first. See `Open_and_run.md` (local-only guide).

## Build and run

```bash
# Run directly from Terminal
source Scripts/use_compatible_sdk.sh   # only needed without full Xcode
swift run

# Build a clickable Tray.app and Tray.dmg
./build_app.sh
open Tray.app
```

Tray is an "accessory" app: it has no Dock icon. Use its menu bar item (top right) to open Tray, jump to Settings or quit.

Developer aids: `swift run Tray --todo-test` verifies the to-do ordering rules (completed items stay below open ones), `swift run Tray --spotify-test` verifies Spotify link parsing, sign-in helpers and the work music rules, `swift run Tray --calendar-test` verifies the event reminder rules and calendar sessions, `swift run Tray --habit-test` verifies the habit scheduling rules (weekdays, quiet hours, snooze) against fixed dates, `swift run Tray --music-test <query>` runs the read-only Music search and playlist calls against the running Music app and prints which player (Apple Music or Spotify) the tab is following, `swift run Tray --snapshot <folder>` renders the collapsed notch and every tab to PNG files without needing any screen-recording permission, and `swift run Tray --watch-downloads <folder>` prints the live progress values the notch bar is bound to (set `TRAY_DOWNLOADS_DIR` to point the app at another folder for testing).

## Privacy permissions

Tray asks for each permission only when you first use the related feature. Your camera, calendar and reminder data stay on your Mac. Tray goes online only for Spotify: cover art, the title of a playlist link you paste, and, if you connect your account, sign-in, search and your playlist list.

| Permission | Used for | Where to change it |
| --- | --- | --- |
| **Camera** | Mirror check and the optional posture / blink monitor | System Settings → Privacy & Security → Camera |
| **Calendars** | Reading events for the Calendar tab and its reminders | … → Calendars |
| **Reminders** | Reading, adding and completing Apple Reminders | … → Reminders |
| **Accessibility** | Clean Mode's event tap that blocks keyboard and trackpad input | … → Accessibility |
| **Automation** | Controlling Apple Music and Spotify via AppleScript (Tray → Music, Tray → Spotify) | … → Automation |
| **Screen & System Audio Recording** | Per-app volume (process taps capture each app's audio to re-play it at your chosen volume) | … → Screen & System Audio Recording |
| **Files & Folders (Downloads)** | Watching `~/Downloads` for the download progress outline | … → Files & Folders |
| **Keychain** | Storing your Spotify sign-in, only if you connect your account | Keychain Access → `com.tray.notch.spotify` |

When you run Tray from Terminal with `swift run`, macOS attributes some prompts to your terminal app; running the packaged `Tray.app` is the cleanest experience.

## Spotify account

Playing, pausing and work music need no sign-in. **Search and your playlist list** use Spotify's Web API through your own developer app:

1. Create an app at <https://developer.spotify.com/dashboard> and tick **Web API**. Spotify requires the app owner to have Premium and allows up to five users.
2. Add the Redirect URI `http://127.0.0.1:43821/callback`.
3. In Tray's Music tab, open **Spotify Account**, paste the Client ID and press **Connect**.

Sign-in uses OAuth with PKCE (no client secret). The refresh token is stored in your login keychain; after rebuilding the app macOS may ask you to allow access again. Spotify expires a sign-in after about six months.

## Google Calendar

Tray reads calendars through macOS, so there is no separate Google sign-in. Open **System Settings → Internet Accounts** (or press **Add Google Account…** in the Calendar tab), add your Google account and turn **Calendars** on. How quickly edits made on the web reach Tray depends on how often Calendar.app refreshes that account (Calendar → Settings → Accounts).

## Custom pet

Settings → **Upload Pet…** accepts:

- **`.gif`** — animated GIF with a transparent background, **64×64 px recommended**.
- **`.png`** — a static image, or a **horizontal sprite sheet** of square frames (frame width = image height; e.g. a 256×64 PNG is 4 frames).

Limits: 5 MB, up to 256 px tall. The file is copied to `~/Library/Application Support/Tray/CustomPet/` and the same sleeping / focus / music / celebration motions are applied to it. "Reset to Cat" removes it.

## Project layout

```
Package.swift
build_app.sh                 # builds Tray.app (+ Tray.dmg)
Resources/Info.plist         # bundle metadata + privacy usage strings (also embedded for `swift run`)
Scripts/                     # SDK helper, icon generator
Sources/Tray/
  main.swift                 # entry point
  Core/                      # AppDelegate, notch panel + window controller, SwiftUI root, shared model
  Features/
    Music/  Spotify/  Mixer/  Tasks/  Calendar/  Habits/  Pomodoro/  Shelf/
    Camera/ Downloads/  Wellness/  Dock/  Clean/  Pet/  Settings/
```

## Releasing

`.dmg` files are not committed. Build one with `./build_app.sh` (the version defaults to the current release, 1.1.1) and attach it to a GitHub Release.

## Limitations

- Event reminders cover calendar events, not Google Tasks (Google doesn't share those with macOS). Tray tells Apple and Google accounts apart by account name, so another CalDAV account named after an email address is listed as Google.
- While Tray is hidden behind a full-screen app, an event reminder waits and shows when you leave full screen.
- Music search covers songs in your library and in your playlists (Apple Music's scripting interface can't search the full streaming catalog; add a song to a playlist to find it here). Spotify song search returns 10 results at a time (Spotify's limit for personal apps).
- Per-app volume is limited to 100% (no boost) and works on the default output device.
- Tray is ad-hoc signed, not notarized; see the first-launch note below.
- Download progress is only as accurate as what the downloading app reports; if it reports no total size, the bar shows its idle track instead of a percentage.

### First launch of an unsigned build

If macOS says Tray "can't be opened" or "is damaged", right-click `Tray.app` → **Open** → **Open**, or run:

```bash
xattr -dr com.apple.quarantine /path/to/Tray.app
```
