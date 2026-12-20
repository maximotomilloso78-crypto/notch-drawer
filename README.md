# Notch Drawer

A clean little drawer that slides out of your MacBook's notch. Point at the notch
to open it, and swipe sideways with two fingers to flip through its pages.

![Notch Drawer playing music](docs/drawer-music.png)

## Pages

- **Music.** The song playing in Spotify or Apple Music: the cover with a soft glow
  in its color, a progress bar you can drag to jump around, and play, pause and skip.
  Tap the speech bubble for lyrics that move along with the song, then click any line
  to jump to it.
- **Schedule.** Your next class from
  [Timetable Widget](https://github.com/maximotomilloso78-crypto/timetable-widget),
  the rest of that day, and the day as a timeline with a red dot for now.
- **Timer.** Drag along the ruler to set 1 to 60 minutes. It keeps counting with the
  drawer closed, and plays a sound when time's up.
- **Mirror.** Your camera, for a quick check. It's only on while this page is showing.
- **Files.** Drag files onto the notch to keep them on a shelf, and drag them back out
  when you need them. Drop them on **AirDrop** to send them.

| Lyrics | Schedule |
| --- | --- |
| ![Lyrics](docs/drawer-lyrics.png) | ![Schedule](docs/drawer-schedule.png) |
| **Timer** | **Files** |
| ![Timer](docs/drawer-timer.png) | ![Files](docs/drawer-files.png) |

### Beside the closed notch

![Closed notch with music and a timer](docs/notch-closed.png)

- While a song plays, its cover sits left of the notch and bars move on the right.
- A running timer shows as a countdown bubble.
- Ten minutes before a class, a bubble shows its name and how long until it starts.

Turn pages and bubbles on or off with the gear in the drawer.

## Install

You need **macOS 14 Sonoma or later** and Apple's free **Command Line Tools**
(you don't need the full Xcode app):

```bash
xcode-select --install
```

Then build and install:

```bash
git clone https://github.com/maximotomilloso78-crypto/notch-drawer.git
cd notch-drawer
./build.sh install
```

This builds `Notch Drawer.app`, copies it to `/Applications` and opens it. It never
replaces a different app that happens to have the same name. It's made for Macs
with a notch; on other screens it sits in the middle of the menu bar.

The first time, macOS asks whether Notch Drawer may control Spotify or Music (for
the song and the buttons), and, when you open the Mirror, whether it may use the camera.

> The app is signed ad hoc for your own Mac. To use it on another Mac, run
> `./build.sh install` there.

## Privacy

- No accounts and no analytics. Settings and the shelf's list stay on your Mac.
- The song comes from the notifications Spotify and Music already broadcast on your Mac.
- Spotify covers come from Spotify's public link preview for the track.
- Lyrics are fetched only when you turn them on: the song's name and artist are sent
  to [LRCLIB](https://lrclib.net), a free lyrics library.
- The Mirror never records or saves anything.
- The shelf only remembers where your files are; the files stay where they were.

## Build commands

| Command | What it does |
| --- | --- |
| `./build.sh` | Build `build/Notch Drawer.app` |
| `./build.sh install` | Build, install to `/Applications` and launch |
| `./build.sh previews` | Render the screenshots in `docs/` with sample data |
| `./build.sh icon` | Redraw `Resources/AppIcon.icns` |
| `ARCHS="arm64 x86_64" ./build.sh` | Universal build |
| `BUNDLE_ID=com.you.notchdrawer ./build.sh` | Use your own bundle identifier |

## How it works

The project has no Xcode project file. `build.sh` compiles everything with `swiftc`,
puts it into an app bundle and signs it.

- The drawer is a borderless, see-through window just above the menu bar. While it's
  closed it ignores the mouse, so the menu bar under it works as usual.
- A mouse monitor notices the pointer reaching the notch (this needs no permission).
  Dragging files toward the notch opens the Files page.
- Spotify and Music announce every song change, so following along needs no permission.
  The buttons, the progress bar and the starting position use AppleScript.

```
Sources/App/
  Main.swift            app start, settings window
  NotchController.swift the window, hover, swipes, opening and closing
  NotchModel.swift      pages, sizes, the bubbles beside the notch
  NotchViews.swift      everything you see in the drawer
  Media.swift           now playing, controls, cover color, lyrics
  Timer.swift           the countdown
  Camera.swift          the mirror
  Tray.swift            the file shelf and AirDrop
  UpNext.swift          reads your Timetable Widget schedule
  SettingsView.swift    settings
  PreviewRenderer.swift draws the README screenshots
Resources/              Info.plist, app icon
Scripts/                icon generator
```

## License

MIT. Not affiliated with Apple or Spotify.
