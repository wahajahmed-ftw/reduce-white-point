# WhitePoint

The iPhone's **Reduce White Point**, on the Mac.

On iOS, Settings → Accessibility → Display & Text Size → Reduce White Point lowers how bright whites can
get, separately from the brightness slider. macOS has no such switch. WhitePoint adds one to the menu bar,
and it does what iOS does, the way iOS does it.

## How close is it to the iPhone?

It uses Apple's own formula and Apple's own display stage:

- **The formula** comes from iOS's `backboardd`: `scale = 0.05 + 0.95 × (1 − intensity)`, with a 5% floor.
  It is one multiplier on linear light, with no tone curve and no highlight clipping. An independent
  measurement of an iPhone at 100% (0.998 → 0.051 nits) matches it.

  | Slider | Light from white |
  |---|---|
  | 25% | 76% |
  | 50% | 53% |
  | 80% (Apple's default) | 24% |
  | 100% | 5% |

- **The display stage**: iOS calls `-[CAWindowServerDisplay setAccessibilityColorMatrix:scale:]`. macOS
  has the same CoreAnimation call, and WindowServer accepts its `scale` through
  `SLSSetAccessibilityAdjustments`. That is the path macOS Color Filters already use. So the dimming happens
  in the display pipeline, like on iOS. Brightness keys still work on top of it, and screenshots should
  come out undimmed (expected from where the stage sits, but not yet confirmed).
- **The details**: your Color Filters are kept, and Invert Colors gets the same special case iOS uses.

The full reverse-engineering notes, with the disassembly and decompiled code behind each claim, are in
[research/FINDINGS.md](research/FINDINGS.md).

## Install

Requires macOS 13 or later on Apple silicon or Intel, and Xcode 16 or later to build. It was developed and
tested on macOS 27.2.1.

```sh
git clone <this repo> && cd reduce-white-point
scripts/build-app.sh
cp -R build/WhitePoint.app /Applications/
open /Applications/WhitePoint.app
```

The build is signed ad hoc. If macOS blocks the first launch, right-click the app and choose **Open**.

## Use

- **Menu bar**: click the sun icon. Switch **Reduce White Point** on, then drag **Intensity**
  (25–100%, default 80%, like the iPhone).
- **Shortcut**: **⌃⌥⌘W** toggles it from any app.
- **Open at Login**: in the same menu.
- **Command line**: the app contains a `whitepoint` tool.

  ```sh
  ln -s /Applications/WhitePoint.app/Contents/Helpers/whitepoint /usr/local/bin/whitepoint
  whitepoint on          # or: off, toggle, status
  whitepoint set 60      # intensity in percent
  whitepoint apply       # send the setting to the screen again
  whitepoint reset       # screen back to normal, setting unchanged (when the app isn't running)
  ```

  The Shortcuts app can call it with a **Run Shell Script** action.

Quitting the app (or `killall WhitePoint`) puts the screen back to normal. macOS resets the dimming when
Color Filters, Invert Colors, displays or sleep change; the app re-applies it within 1.5 s of a change
macOS announces, and at least every 30 s otherwise. If the app ever crashes while on, `whitepoint reset`
or relaunching it fixes the screen.

## Check it yourself

1. Open a white page and turn WhitePoint on at 100%. Whites should drop to a dim grey.
2. Take a screenshot. It should look normal if the dimming happens after capture, as on iOS (not yet
   confirmed on the Mac).
3. Press the brightness keys. They should still work on top of the reduced white point.

## Caveats

- WhitePoint uses private macOS functions (in SkyLight, MediaAccessibility and libAccessibility). They
  could change in any macOS update. Every one is looked up at launch, and the app says so instead of
  crashing if one is missing. It cannot be sandboxed, so it can't go on the Mac App Store.
- With Invert Colors on, it follows the iOS rule, which assumes inversion happens after the matrix. That
  ordering hasn't been confirmed on the Mac.
- How HDR content behaves while the white point is reduced hasn't been checked.

## Development

```sh
swift build                              # debug build
swift test                               # unit tests
WHITEPOINT_INTEGRATION=1 swift test      # also run against the real WindowServer (briefly changes the screen)
scripts/build-app.sh && scripts/smoke-test.sh   # launch the real app and check it through its log
log stream --predicate 'subsystem == "dev.wahajahmed.WhitePoint"'   # watch the app apply changes
```

Layout:

- `Sources/CPrivateAPI` holds C wrappers for the private functions.
- `Sources/WhitePointCore` holds the formula, the setting and the WindowServer call.
- `Sources/WhitePointApp` is the menu bar app.
- `Sources/whitepoint` is the CLI.

## License

MIT. See [LICENSE](LICENSE). Not affiliated with Apple.
