<a href="https://benskaa.github.io/hands-off/#film"><img src="media/film-preview.webp" width="100%" alt="The Hands Off film: AI agents work through the night on a Mac, until a hand reaches for the keyboard and a yellow note slams down"></a>

<p align="center"><a href="https://benskaa.github.io/hands-off/#film"><b>▶ Watch the film with sound</b></a> (60 seconds) or <a href="https://benskaa.github.io/hands-off/"><b>see the web page</b></a></p>

# Hands Off

**A Mac menu bar app that keeps your Mac awake, and keeps everyone else away from it.**

Your AI agents, builds and renders can work without you. They only need a Mac that stays awake and that nobody touches. Press one shortcut before you walk away, and Hands Off hangs a big handwritten note over every screen: *Don't touch my computer!*

**[Download the latest version](../../releases/latest)** · macOS 13 or newer · Apple silicon and Intel

Or with [Homebrew](https://brew.sh): `brew install --cask benskaa/tap/hands-off`

<p align="center"><img src="media/note.webp" width="100%" alt="A yellow paper note rolls down from the top of the screen and swings into place. Then the tape is torn off and the note falls down"></p>

## Features

- **A note on every screen.** A sheet of paper rolls down from the top of each display, held by a strip of tape. Hide it, and the tape is torn off and the sheet falls. With *Reduce Motion* on, it only fades. Clicks go through it, and it fades while the pointer is over it, so you can still use what is underneath.
- **Stays awake.** While the note is up, the display does not sleep, the screen saver does not start and the Mac does not lock itself for being idle. Your agents keep running.
- **A timer.** *Show For* puts the note up for 30 minutes to 8 hours, and takes it down by itself. A *Back In* note comes down at the time it names.
- **One shortcut.** <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>H</kbd> shows and hides it from any app. You can record another one.
- **Your words.** Write your own text, or pick a ready-made note such as *Agents at work* or *Back at 14:30*. Your own text is kept. Choose from three handwriting styles, four ink colours and six papers.

![Three notes: white, yellow and pink paper, each with its own handwriting and ink](media/notes.png)

- **Fake login screen.** For people who don't read notes. See below.
- **Links for scripts and agents.** `handsoff://show` and friends. See below.
- **Dark screen, if you want it.** *Dim the screen* darkens everything except the note when nobody touches the Mac. Any touch brings the light back.
- **Battery guard, if you want it.** *Save the last 20%* lets a MacBook sleep before it runs flat.
- **Six wallpapers.** The hand, the note and the agents, made for the app. Look at them under *Wallpaper* in the settings, and download the ones you like at 6016 × 3760.
- **Opens at login**, if you want it to, and remembers whether the note was up.
- **Updates itself.** New versions install in the background, but never while the note or the fake login screen is up.
- **Small and private.** No account and no special permissions. It goes online to look for updates on GitHub, which you can turn off, and to download a wallpaper when you ask for one.

### Settings

Point at a setting, and 26,000 white dots act it out. Pick another paper, and the old sheet is torn off and a new one rolls down. None of this is necessary.

<p align="center"><img src="media/settings.webp" width="100%" alt="The settings window. A yellow note is torn off and a pink one rolls down. Then white dots turn into a hand, an eye that closes and opens, a moon, a padlock and a key"></p>

The first time you open Hands Off, a short tour lets you write your note and try the shortcut. You can take it again from **Help → Welcome Tour…**.

### Control it from a script

Hands Off answers to `handsoff://` links, so a script, an agent or a Shortcut can put the note up before a long job and take it down after.

```bash
open -g "handsoff://show?text=Rendering.%0ADo%20not%20touch&for=2h"
open -g "handsoff://hide"
```

| Link | What it does |
|---|---|
| `handsoff://show` | Shows the note, or the fake login screen if that is on. Takes the options below. |
| `handsoff://hide` | Takes it down. |
| `handsoff://toggle` | Does the opposite of what it is doing now. |

Options for `show`, all optional:

| Option | Example | |
|---|---|---|
| `text` | `text=Back%20soon` | The words on the note. `%0A` makes a new line. |
| `for` | `for=30m`, `for=2h`, `for=1h30m` | Comes down after this long. |
| `until` | `until=14:30` | Comes down at this time, on the 24-hour clock. |
| `style` | `style=Sloppy` | `Regular`, `Bold` or `Sloppy`. |
| `ink` | `ink=Red` | `Blue`, `Black`, `Red` or `Green`. |
| `paper` | `paper=Yellow` | `White`, `Yellow`, `Pink`, `Green`, `Blue` or `Orange`. |
| `mode` | `mode=login` | `note` or `login`. |

What you send is kept, like what you type in the settings. A link it cannot read, such as `for=soon`, does nothing. Use `-g` with `open` so the app does not jump to the front. Any program on your Mac can send these links, so they are no lock. They are a convenience.

### Fake login screen

Turn on **Fake login screen** in the settings, and Hands Off covers every display with a lookalike of the macOS lock screen: your own wallpaper blurred, the clock, your account picture and name, a password field and the Sleep, Restart and Shut Down buttons. On a Mac with Touch ID it also says *Touch ID or Enter Password*. The buttons do nothing. It catches the keyboard and mouse, so nothing reaches your apps. Every password is wrong.

![The fake login screen, with a clock and a password field](media/login.png)

**To get out:** press the shortcut, or hold <kbd>⌥</kbd> and click the clock. If all else fails, <kbd>⌘</kbd><kbd>⌥</kbd><kbd>Esc</kbd> (Force Quit) still works.

Whatever people type is thrown away. The app only counts the characters, to draw the dots.

If somebody tried, a small note tells you when you come back: how many passwords, and when. Never what they typed.

> [!IMPORTANT]
> This stops pranks, not thieves. The Mac is **not** locked. When it matters, lock it for real with <kbd>⌃</kbd><kbd>⌘</kbd><kbd>Q</kbd>.

## Install

**With Homebrew:** `brew install --cask benskaa/tap/hands-off`. This skips the steps below. Homebrew installs the zip from the release, and the cask lifts the macOS block for you.

**By hand:**

1. Download [Hands-Off.dmg](../../releases/latest/download/Hands-Off.dmg) and open it.
2. Drag **Hands Off** to the **Applications** folder beside it.
3. Open it. macOS stops it the first time, because the app is not notarized by Apple. Click **Done**.
4. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. You only do this once.

A short tour starts, and a small taped-up note appears in the menu bar. Everything is in its menu.

Prefer to build it yourself? Then macOS has nothing to stop.

### Build from source

You need Apple's command line tools (`xcode-select --install`).

```bash
git clone https://github.com/benskaa/hands-off.git
cd hands-off
./build.sh
open build
```

Drag **Hands Off** from the `build` folder to **Applications**.

### Updates

Hands Off looks for a new version once a day and installs it when nothing is showing. Each update must carry the right signature, or it is refused. To decide for yourself, turn off **Update by itself** in the settings and use **Check for Updates…**.

The [changelog](CHANGELOG.md) says what is new. Version 1.0 has no updater, so if you have that one, download the latest version by hand once.

### Uninstall

Turn off **Open at login** in the settings, choose **Quit Hands Off**, and move the app to the Trash. To remove the settings too, run `defaults delete local.handsoff.note`. Wallpapers you have downloaded are in `~/Library/Application Support/Hands Off`.

## Good to know

- **Closing the lid still puts a MacBook to sleep.** Leave it open.
- **Keep the Mac awake** is on from the start. Turn it off in the settings if you only want the note.
- On battery, the screen stays on for as long as the note is up. Plug in for long jobs, or turn on **Save the last 20%**. Below that, the Mac may sleep, and your jobs stop with it.
- The dark screen also turns down the backlight on displays that allow it. Your old brightness comes back afterwards.
- If the shortcut belongs to another app, the settings say *Already in use*. Record a different one.

## Bugs and ideas

Choose **Help → Report a Bug…** in the menu. It opens a form with your app and macOS versions filled in. Or use the links: [report a bug](https://github.com/benskaa/hands-off/issues/new?template=bug.yml), [suggest an idea](https://github.com/benskaa/hands-off/issues/new?template=idea.yml). You need a free GitHub account, and everything you write there is public.

## Say thanks

Hands Off is free, and nothing in it is locked. If it saved your evening, you can [buy me a coffee](https://buymeacoffee.com/benskaa). There is a coffee ring for your note in the settings.

## The code

| | |
|---|---|
| `Sources/main.swift` | The app: menu, timer, shortcut, fake login screen |
| `Sources/Settings.swift` | The settings window |
| `Sources/Welcome.swift` | The tour for new users |
| `Sources/Dots.swift` | The white dots and the shapes they take, drawn with Metal |
| `Sources/Note.swift` | The note on a display. It is drawn live while it moves, and is a still picture while it hangs. |
| `Sources/Paper.swift` | The sheet of paper in 3D: how it bends, falls and catches the light, drawn with Metal |
| `Paper/` | Light, tape, shadow and resting shape, made in [Blender](https://www.blender.org) by `Tools/paper.py` and packed by `Tools/pack_paper.py` |
| `Sources/Wallpapers.swift` | The wallpapers page in the settings, and the downloads |
| `Wallpapers/` | Small previews of the six wallpapers. The full pictures are in the release [wallpapers](../../releases/tag/wallpapers). Like the film, they are not part of the MIT licence. |
| `Dots/hand.bin` | The hand from the film as points, made from the web page's hand by `Tools/hand_points.py` |
| `build.sh` | Builds a universal app into `build/`. Downloads [Sparkle](https://sparkle-project.org), the updater, the first time. |
| `release.sh` | Publishes a new version, tells installed copies about it and updates the [Homebrew tap](https://github.com/benskaa/homebrew-tap) |
| `Tools/dmg/` | Makes the disk image that people download: the picture, the icon places and the image itself |
| `AppIcon.icon/` | The app icon in layers, for macOS 26 and newer. `Icon/Assets.car` is the compiled version. The *App icon* workflow makes it, so you do not need Xcode. |
| `Tools/make_icon.swift` | Draws the app icon for older versions of macOS |
| `Tools/note_demo.swift` | Makes pictures and films of the note without the app |
| `docs/` | The [web page](https://benskaa.github.io/hands-off/), the film and the update feed. Plain HTML, CSS and JavaScript, nothing to build. |
| `Fonts/` | [Caveat](https://github.com/googlefonts/caveat), [Reenie Beanie](https://fonts.google.com/specimen/Reenie+Beanie), and [Overused Grotesk](https://github.com/RandomMaerks/Overused-Grotesk) for the windows, all under the SIL Open Font License |

The handwriting in the film is Biro Script Plus by [ingoFonts](http://www.ingofonts.com), a commercial font that is not included. If you have it installed, Hands Off uses it.

## Licence

The code is under the [MIT licence](LICENSE): use it, change it and share it, as long as you keep the copyright notice. The fonts have their own licence, in `Fonts/`, and so does Sparkle (also MIT). The web page uses the font Overused Grotesk (SIL Open Font License). The film and the wallpapers are not part of the MIT licence.
