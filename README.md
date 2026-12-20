<p align="center">
  <img src="docs/icon.png" width="128" alt="Notch Drawer icon">
</p>

<h1 align="center">Notch Drawer</h1>

<p align="center">
  <b>A free, open-source Dynamic Island for your MacBook's notch.</b><br>
  Music with live lyrics, a Lock Screen player, a charging bubble, your class schedule,<br>a timer, a mirror and a file shelf with AirDrop.
</p>

<p align="center">
  <a href="https://github.com/maximotomilloso78-crypto/notch-drawer/releases/latest/download/Notch-Drawer.zip"><img src="https://img.shields.io/badge/Download_for_macOS-111111?style=for-the-badge&logo=apple&logoColor=white" alt="Download for macOS"></a>
</p>

<p align="center">
  <a href="https://github.com/maximotomilloso78-crypto/notch-drawer/releases/latest"><img src="https://img.shields.io/github/v/release/maximotomilloso78-crypto/notch-drawer?label=version&color=111111" alt="Latest version"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-111111" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/Apple_silicon_%26_Intel-111111" alt="Apple silicon and Intel">
  <img src="https://img.shields.io/badge/price-free-2ea44f" alt="Free">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/maximotomilloso78-crypto/notch-drawer?color=111111" alt="MIT license"></a>
</p>

<p align="center">
  <img src="docs/lock-screen.gif" width="760" alt="The Lock Screen player: the cover rises out of the card as bars, then the lyrics slide in beside it">
</p>

A clean little drawer that slides out of your MacBook's notch. Point at the notch
to open it, and swipe sideways with two fingers to flip through its pages.

![Notch Drawer playing music](docs/drawer-music.jpg)

## Pages

- **Music.** The song playing in Spotify or Apple Music: the cover, with light in its
  colors drifting slowly behind it, a progress bar you can drag to jump around, and play,
  pause and skip. Tap the speech bubble for lyrics that move along with the song, then
  click any line to jump to it.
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
| ![Lyrics](docs/drawer-lyrics.jpg) | ![Schedule](docs/drawer-schedule.png) |
| **Timer** | **Files** |
| ![Timer](docs/drawer-timer.png) | ![Files](docs/drawer-files.png) |

### Beside the closed notch

![Closed notch with music and a timer](docs/notch-closed.png)

- While a song plays, its cover sits left of the notch, bars move on the right, and the
  notch glows softly in the album's color.
- When a new song starts, the notch reaches down for a moment to show its name.
- A running timer shows as a countdown bubble.
- Ten minutes before a class, a bubble shows its name and how long until it starts.
- When you plug in, the notch widens and glows green for a moment: the battery fills up
  on the left and the charge rolls up on the right. It warns you the same way at 20, 10
  and 5 percent.

| New song | Charging |
| --- | --- |
| ![A new song's name under the notch](docs/notch-song.png) | ![Charging](docs/notch-charging.png) |

Turn pages and bubbles on or off with the gear in the drawer.

### On the Lock Screen

While your Mac is locked and a song is on, a small frosted player shows on the Lock Screen,
tinted by the album.

![Lock Screen player](docs/lock-card.jpg)

Tap the cover button and the cover rises out of the card as a row of bars that merge into
it, while the whole screen turns the album's colors, clock and all. Tap the speech bubble and
the cover slides left to make room for the lyrics: big, left-aligned, the line being sung in
focus and the rest blurred around it. Tap the cover or anywhere else to close it.

| Rising | Cover | Lyrics |
| --- | --- | --- |
| ![The cover rising as bars](docs/lock-reveal.jpg) | ![Lock Screen with the cover](docs/lock-cover.jpg) | ![Lock Screen with lyrics](docs/lock-lyrics.jpg) |

## Light on your Mac

Notch Drawer sleeps until you need it. With the drawer closed it uses almost no CPU, and
about 11 MB of memory after it starts (around 30 MB once you've used the drawer).

- It doesn't watch your mouse. A tiny invisible patch sits on the notch, and macOS only
  tells the app when the pointer or a dragged file reaches it.
- The bars beside the notch and the drifting album light are animated by macOS's graphics
  system, so the app doesn't wake up for every frame. The moving light only runs while you
  look at the music page.
- There are no moving bars on the frosted Lock Screen card: over frosted glass, every frame
  of them makes macOS redo the blur.
- The album-colored Lock Screen is still and covers everything, so macOS has less to draw
  with it open than without.
- Memory the app is done with goes back to macOS as soon as the drawer or the Lock Screen
  player closes.
- The camera parts of macOS load only when you first open the Mirror.
- Album covers are shrunk to the size they're shown at, and the settings window is let go
  when you close it.
- Plugging in and battery changes come from macOS as they happen; nothing is checked on a timer.

## Install

### Download

1. Download **[Notch-Drawer.zip](https://github.com/maximotomilloso78-crypto/notch-drawer/releases/latest/download/Notch-Drawer.zip)**.
   It runs on macOS 14 Sonoma or later, on Apple silicon and Intel Macs.
2. Unzip it and drag **Notch Drawer** into your **Applications** folder.
3. Open it. The first time, macOS says it can't check the app for malicious software,
   because it isn't signed with a paid Apple developer account. Go to
   **System Settings → Privacy & Security**, scroll down and click **Open Anyway**
   next to Notch Drawer. You only do this once.

If macOS still won't open it (or says it's damaged), run this in Terminal and open it again.
It removes the "downloaded from the internet" mark macOS put on the app:

```bash
xattr -dr com.apple.quarantine "/Applications/Notch Drawer.app"
```

### Build it yourself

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
replaces a different app that happens to have the same name.

### The first time

Notch Drawer is made for Macs with a notch; on other screens it sits in the middle of
the menu bar. macOS asks whether it may control Spotify or Music (for the song and the
buttons), and, when you open the Mirror, whether it may use the camera.

## Privacy

- No accounts and no analytics. Settings and the shelf's list stay on your Mac.
- The song comes from the notifications Spotify and Music already broadcast on your Mac.
- Spotify covers come from Spotify's public link preview for the track.
- Lyrics are fetched only when you turn them on: the song's name and artist are sent
  to [LRCLIB](https://lrclib.net), a free lyrics library.
- The Mirror never records or saves anything.
- The Lock Screen player shows the song to anyone at your Mac, and its buttons work while
  it's locked. Turn it off in settings if you'd rather not.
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
- A second, invisible window the size of the notch notices the pointer (with a tracking
  area) and dragged files (as a drop target). This needs no permission.
- Spotify and Music announce every song change, so following along needs no permission.
  The buttons, the progress bar and the starting position use AppleScript.
- The colors come from the cover, shrunk to 3 by 3 pixels: the three most colorful,
  different-looking ones.
- The Lock Screen player moves its window into a layer macOS draws above the Lock Screen.
  That uses private parts of macOS, looked up while the app runs, the same way as the
  open-source [SkyLightWindow](https://github.com/Lakr233/SkyLightWindow) (MIT). A macOS
  update could stop it from working; the rest of the app doesn't depend on it.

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
  Power.swift           plugging in and the battery
  LockScreen.swift      the Lock Screen player
  Effects.swift         the drifting album light, blur, transitions
  UpNext.swift          reads your Timetable Widget schedule
  SettingsView.swift    settings
  PreviewRenderer.swift draws the README screenshots
Resources/              Info.plist, app icon
Scripts/                icon generator
```

## License

MIT. Not affiliated with Apple or Spotify.
