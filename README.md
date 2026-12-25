# WhitePoint

**The iPhone's Reduce White Point, on the Mac.**

![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![License: MITNC-1.1](https://img.shields.io/badge/license-MITNC--1.1-blue)

On iPhone and iPad, **Settings → Accessibility → Display & Text Size → Reduce White Point** lowers the
intensity of bright colours without touching the brightness slider. It is one of the most comfortable
settings on iOS for late-night reading and bright white pages. macOS has no such switch.

WhitePoint adds it to the menu bar. It isn't an approximation: it was built by reverse engineering how iOS
implements the feature, and it uses the same formula, applied at the same stage of the display pipeline.

- [Features](#features)
- [How it works](#how-it-works)
- [Install](#install)
- [Usage](#usage)
- [How it compares](#how-it-compares)
- [Status and limitations](#status-and-limitations)
- [Development](#development)
- [Research](#research)
- [License](#license)

---

## Features

- **Same maths as iOS.** Intensity runs from 25% to 100% with a default of 80%, mapped to light output
  exactly as iOS maps it.
- **Same display stage as iOS.** It dims through the WindowServer's accessibility colour stage, which
  macOS Color Filters already use. There is no overlay window and no gamma-table hack.
- **Independent of brightness.** Your brightness keys and auto-brightness keep working on top of it.
- **Plays well with other accessibility settings.** Your Color Filters are preserved, and Invert Colors
  gets the same special case iOS uses.
- **Menu bar app.** A switch, an intensity slider and Open at Login, with no Dock icon.
- **Global shortcut.** **⌃⌥⌘W** toggles it from any app.
- **Command-line tool.** `whitepoint on`, `off`, `toggle`, `set 60` and `status` work from scripts and
  the Shortcuts app.
- **Self-healing.** macOS clears the stage on wake, display changes and accessibility changes. WhitePoint
  re-applies within 1.5 seconds and re-checks every 30 seconds.
- **Clean exit.** Quitting, or `killall WhitePoint`, puts the screen back to normal.

## How it works

### The formula

In iOS, `backboardd` (`-[AXBDisplayFilterManager _applyMatrixFilter:whitePointReduction:displayType:]`)
turns the slider value `r` into a single gain on linear light:

```
scale = 0.05 + 0.95 × (1 − r)
```

There is no tone curve and no highlight clipping. Every colour is multiplied by the same factor, so even
at 100% white keeps 5% of its light. An independent lab measurement of an iPhone at 100%
(0.998 → 0.051 nits) matches this.

| Slider | Light from white | Notes |
|---:|---:|---|
| 25% | 76.25% | minimum allowed |
| 50% | 52.5% | |
| 80% | 24% | Apple's default |
| 100% | 5% | maximum |

iOS also handles two special cases. If an active colour filter already lowers the gain further than the
white point would, the filter's gain is kept. With Invert Colors on, iOS adds to the colour matrix instead
of scaling it, so that inverted blacks don't turn grey. WhitePoint reproduces every branch, and its unit
tests check each one against values taken from iOS.

### The display stage

iOS hands the scale to CoreAnimation through
`-[CAWindowServerDisplay setAccessibilityColorMatrix:scale:]`. The same call exists on macOS. The
WindowServer exposes it through `SLSSetAccessibilityAdjustments` in SkyLight, which takes a 3×3 matrix
and a scale:

```mermaid
flowchart LR
    A[Menu / hotkey / CLI] -->|intensity| B[Formula]
    C[Current Color Filter<br/>MediaAccessibility] -->|matrix + gain| B
    B -->|matrix, scale| D[SLSSetAccessibilityAdjustments]
    D --> E[WindowServer]
    E --> F[CoreAnimation<br/>accessibility colour stage]
    F --> G[Display]
```

macOS already uses this stage for Color Filters, but its accessibility daemon always sends the matrix and
never a scale. Apple's preference for Reduce White Point (`MADisplayFilterReduceWhitePointIntensity`,
default 0.8) exists in macOS but nothing reads it. WhitePoint supplies the missing half.

### Why it keeps its own setting

The obvious design would store the intensity in Apple's own `com.apple.mediaaccessibility` preference.
Testing showed that any change there wakes `universalaccessd`, which re-sends the colour filter without a
scale about 0.25 seconds later and flashes the screen back to full brightness. So WhitePoint keeps its
setting in its own defaults domain, `dev.wahajahmed.WhitePoint`, and announces changes with its own
notification. Normal use never triggers that reset.

## Install

**Requirements:** macOS 13 or later on Apple silicon or Intel, and Xcode 16 or later (Swift 6) to build.
Developed and tested on macOS 27.2.1.

```sh
git clone https://github.com/wahajahmed-ftw/reduce-white-point.git
cd reduce-white-point
scripts/build-app.sh                 # builds a universal build/WhitePoint.app
cp -R build/WhitePoint.app /Applications/
open /Applications/WhitePoint.app
```

The build is signed ad hoc. If macOS blocks the first launch, right-click the app in Finder and choose
**Open**.

WhitePoint needs no special permissions: no Accessibility access, no Screen Recording and no
administrator password.

## Usage

### Menu bar

Click the sun icon in the menu bar:

- **Reduce White Point** switches it on or off. The icon fills in while it is on.
- **Intensity** sets it from 25% to 100%, the same range as the iPhone.
- **Open at Login** starts WhitePoint when you log in.
- **Quit** restores the normal screen.

### Keyboard shortcut

**⌃⌥⌘W** (Control-Option-Command-W) toggles it from anywhere.

### Command line

The app bundle contains a `whitepoint` tool. To put it on your `PATH`:

```sh
ln -s /Applications/WhitePoint.app/Contents/Helpers/whitepoint /usr/local/bin/whitepoint
```

| Command | What it does |
|---|---|
| `whitepoint status` | Prints the current state, e.g. `Reduce White Point: on, intensity 80%` |
| `whitepoint on`, `off`, `toggle` | Switches it |
| `whitepoint set 60` | Sets the intensity from 25 to 100 (`60%` also works) |
| `whitepoint apply` | Sends the current setting to the screen again |
| `whitepoint reset` | Restores the normal screen without changing the setting |

The running app picks up CLI changes immediately. If the app isn't running, the CLI still applies the
change, but nothing re-applies it after macOS resets the stage.

### Shortcuts and automation

Use a **Run Shell Script** action in the Shortcuts app. For example, a personal automation can run
`whitepoint on` at sunset and `whitepoint off` in the morning.

## How it compares

| Approach | Independent of brightness | Brightness keys still work | Blacks stay black | Same curve as iOS |
|---|:-:|:-:|:-:|:-:|
| Turning brightness down | No | n/a | Yes | No |
| Dark overlay window | Yes | Yes | No | No |
| Gamma-table edit | Yes | Yes | Yes | No |
| **WhitePoint** (accessibility colour stage) | Yes | Yes | Yes | Yes |

An overlay sits above your windows, lifts dark areas, and shows up in screen recordings. Gamma tables
reshape the tone curve and can conflict with other apps that write them. The accessibility stage applies
one linear multiplier in the compositor, which is what iOS does.

## Status and limitations

**Verified**

- The on-screen dimming works on macOS 27.2.1.
- The scale sent to the WindowServer matches iOS at every slider point (25%, 50%, 80% and 100%).
- The WindowServer accepts the call from an ordinary, unsandboxed process with no entitlements.
- Changes made from the menu, the shortcut or the CLI never trigger `universalaccessd`'s reset.
- The app restores the screen on Quit or `SIGTERM`, and only one copy runs at a time.

**Not yet verified**

- **Screenshots.** They should come out undimmed, because on iOS the stage sits after capture.
- **Invert Colors.** WhitePoint follows the iOS rule, which assumes inversion is applied after the
  matrix. That ordering hasn't been confirmed on the Mac.
- **HDR and EDR content.** How it interacts with the reduced white point hasn't been checked.

**Limitations**

- WhitePoint relies on private macOS functions in SkyLight, MediaAccessibility and libAccessibility.
  Every one is looked up at launch, so if a macOS update removes one, the app tells you instead of
  crashing.
- For the same reason it can't be sandboxed or distributed on the Mac App Store.
- If the app is force-killed (`kill -9`) while it is on, the screen can stay dim. Run
  `whitepoint reset` or relaunch the app to fix it.

## Development

```sh
swift build                                     # debug build
swift test                                      # unit tests
WHITEPOINT_INTEGRATION=1 swift test             # also test against the real WindowServer (briefly changes the screen)
scripts/build-app.sh && scripts/smoke-test.sh   # build the .app, launch it and check it through its log (quit WhitePoint first)
log stream --predicate 'subsystem == "dev.wahajahmed.WhitePoint"'   # watch the app apply changes
```

### Project layout

```
Sources/
  CPrivateAPI/      C shims that load the private SkyLight and MediaAccessibility functions with dlsym
  WhitePointCore/
    Formula/        the iOS formula, as a pure function
    WhitePoint/     the setting, change notifications and the WindowServer call
    Command/        CLI argument parsing
  WhitePointApp/
    Menu/           status item, switch and slider
    Keeper/         re-applies the setting after macOS resets the stage
    HotKey/         the global ⌃⌥⌘W shortcut
  whitepoint/       the command-line tool
Tests/WhitePointCoreTests/
  FormulaTests              every branch against values from iOS
  CommandTests              CLI parsing and bad input
  SystemIntegrationTests    real WindowServer and notification round trips (opt-in)
scripts/
  build-app.sh      universal release build into build/WhitePoint.app
  smoke-test.sh     launches the real app and checks the scale, single instance and clean exit
research/           reverse-engineering notes and the probes used to test each finding
```

## Research

[research/FINDINGS.md](research/FINDINGS.md) documents how the feature was traced through iOS and macOS:

- where the formula lives
- which macOS frameworks carry the unused preference
- how the WindowServer path was found
- what `universalaccessd` does
- which claims are still unverified

The small C and Swift programs used to test each step are in [research/probes](research/probes).

Decompiled Apple code is not included in this repository; the notes link to public sources instead.

## License

[MIT + No Capture License (MITNC-1.1)](LICENSE). You can use, change, share and sell it, unless you are an AI company that the license excludes for how it restricts its models. That exception makes it source-available, not open source.

WhitePoint is an independent project and is not affiliated with or endorsed by Apple. iPhone, iPad
and macOS are trademarks of Apple Inc.
