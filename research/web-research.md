# Reduce White Point (RWP): web research

Date: 2026-12-21. Scope: web and GitHub research only. Local macOS 27.2.1 findings (MediaAccessibility exports, defaults, notification names) are not repeated here.

Labels used below:
- **[M]** measured or directly observed.
- **[S]** read from Apple binaries (decompiled) or from credible sources.
- **[X]** speculation or inference.

---

## TL;DR

1. **The formula. [S]** On iOS, backboardd's `AXBDisplayFilterManager` (in `BackBoard.axbundle`) turns the slider into one scalar gain:

   ```
   scale = clamp(0.05 + 0.95 * (1 - intensity), 0.05, 1.0)
   ```

   `intensity` is `MADisplayFilterPrefGetReduceWhitePointIntensity()`, which runs from 0.25 to 1.0 and defaults to 0.8. backboardd then calls `-[CAWindowServerDisplay setAccessibilityColorMatrix:scale:]` with the colour-filter 3x3 matrix and this `scale`.
   - Slider 25% gives 0.7625.
   - Slider 50% gives 0.525.
   - Slider 80% (the default) gives 0.24.
   - Slider 100% gives 0.05.

   The same code appears in iOS 18.2 and iOS 26.1.

2. **It scales linear light (luminance). [M]** LTT Labs measured an iPhone 17 at minimum brightness with a Konica Minolta LS-150. Plain minimum gave 0.998 nits. RWP at 100% gave 0.051 nits. That ratio is 5.1%, which matches the formula's 0.05 floor.
   - If the gain were applied to gamma-encoded values, 0.05 would leave about 0.14% of the light instead. The data rules that out.
   - So RWP behaves like a uniform brightness multiply on every pixel. It is not a clamp on bright values, and it does not reshape the tone curve.
   - Blacks stay black and the contrast ratio is unchanged.

3. **Where it sits in the pipeline. [S/X]** It is applied as a display-side colour transform: CoreAnimation's WindowServer "accessibility colour matrix", which has a hardware path (`supportsAccessibilityDisplayFilters`) and a software fallback.
   - **Panel and backlight:** RWP does not touch them. On an LCD iPhone, light leaking through black areas did not change when RWP was toggled. [M, user observation]
   - **Night Shift and True Tone:** these go through separate `CAWindowServerDisplay` calls (`setWhitePoint:`, `setColorMatrix:scale:rampDuration:`), so they stack with RWP independently.
   - **Screenshots:** no source states this for RWP directly. The same class of filter (Color Filters, Night Shift) is reported as not captured, so screenshots are probably unaffected. [X]

4. **HDR/EDR. [M, user reports]** RWP cuts or removes HDR headroom.
   - Lightroom's HDR range indicator "goes all red" when RWP is on.
   - Some HDR videos play black in Photos until RWP is turned off.
   - An HN commenter says RWP "overrides" the HDR brightness pop.
   - On iPhone 17 it is mutually exclusive with Display Pulse Smoothing (the PWM-off mode).

5. **On macOS today.**
   - **No public Apple RWP setting.** Users have asked for one since 2021.
   - **Hidden native route. [S]** A dotfiles project (`moubry/dotfiles`, macOS Tahoe 26.5) says WindowServer honours the MediaAccessibility `__ReduceWhite__` category. It is turned on with `MADisplayFilterPrefSetCategoryEnabled(3, 1)` and `MADisplayFilterPrefSetReduceWhitePointIntensity(3, value)`.
   - **Third-party apps** use gamma tables or overlays, with known problems: HDR gets disabled, apps conflict with f.lux, the screen can go black, and tables reset on wake.

---

## 1. Mathematical effect on pixel output

### 1a. The code (iOS backboardd) [S]

**Source.** The code comes from community-decompiled iOS system binaries on GitHub (EthanArbuckle restore dumps). This is Hex-Rays-style output, so method arguments are sometimes mislabelled, but the arithmetic is clear.
- iOS 18.2 (iPhone17,1): https://github.com/EthanArbuckle/iPhone17-1_18.2_22C152_Restore/blob/main/System/Library/AccessibilityBundles/BackBoard.axbundle/AXBDisplayFilterManager.m
- iOS 26.1 (iPhone18,3): https://github.com/EthanArbuckle/iPhone18-3_26.1_23B85_Restore/blob/main/System/Library/AccessibilityBundles/BackBoard.axbundle/BackBoard/AXBDisplayFilterManager.mm
- The arithmetic is identical in both versions.

**How the intensity is read.** `_updateMatrixSupportForDisplayType:` does this:
- It checks `MADisplayFilterPrefGetCategoryEnabled()` for the ReduceWhite category.
- If that is enabled, it reads `MADisplayFilterPrefGetReduceWhitePointIntensity()`. If not, it uses 0.
- It gets the system filter from `MADisplayFilterCopySystemFilter()`, or `MADisplayFilterCreateIdentity()` if there is none.
- It calls `_applyMatrixFilter:whitePointReduction:displayType:`, passing the intensity as `whitePointReduction`.

**The core of `_applyMatrixFilter:whitePointReduction:displayType:`** (iOS 26.1, lightly cleaned):

```objc
MADisplayFilterGetMatrix(filter, ...);      // 3x3 colour-filter matrix
gain = MADisplayFilterGetGain(filter);      // filter's own gain (1.0 normally)
if (reduction > 0.0001) {
    if (classicInvertColors) {
        // Inverted colours: no scale change; instead adds to matrix entries
        //   grayscale on:  every entry += reduction * 0.05
        //   grayscale off: diagonal-ish entries += reduction * 0.3
    } else if (1.0 - reduction < gain) {
        gain = (1.0 - reduction) * 0.95 + 0.05;
    }
}
scale = clamp(gain, 0.05, 1.0);
os_log_debug("Setting Matrix; Gain: %f WhitePointReduction: %f Matrix: [...]", scale, reduction, ...);
for (CAWindowServerDisplay *d in [[CAWindowServer serverIfRunning] displays])
    if ([self _display:d matchesDisplayType:type])
        [d setAccessibilityColorMatrix:matrix scale:scale];
```

**What the code shows:**
- **No clamp on highlights, no tone curve.** RWP is a single scalar multiplier, called `scale`, on the accessibility colour matrix.
- **The mapping is linear in the slider:**

  | Slider (intensity) | `scale` | Same white as an sRGB-encoded level |
  |---|---|---|
  | 25% (0.25, minimum) | 0.7625 | 0.884 |
  | 50% | 0.525 | 0.746 |
  | 80% (0.8, default) | 0.24 | 0.523 |
  | 100% (1.0, maximum) | 0.05 | 0.256 |

  The last column only applies if `scale` is a linear-light gain, which section 2 supports.
- **There is a hard floor of 0.05**, so white never drops below 5%.
- **The gain replaces the colour-filter gain; it does not multiply it.** The code takes the smaller effect only when `1 - r < gain`.
- **Ramping (only when `AXDeviceIsJ5XX()` is true).** That board family is probably the mini-LED iPad Pro. [X] On those devices, backboardd ramps the reduction over `log2(|end - start| + 1)` seconds through a display link. On other devices it applies the value at once.
- **QuartzCore's `CAAccessibilityRamper`** animates the AX scale geometrically: `scale(t) = begin * (begin/end)^(-t)`, i.e. it interpolates in log space. That fits a luminance multiplier.
  - Source: https://github.com/EthanArbuckle/iPhone17-1_18.2_22C152_Restore/blob/main/System/Library/Frameworks/QuartzCore.framework/CAAccessibilityRamper.m
- **The final call is `CA::WindowServer::Server::set_accessibility_color_matrix(matrix, scale)`**, made from `-[CAWindowServerDisplay setAccessibilityColorMatrix:scale:]`. The inner C++ is not in the dump.
- **The same selector exists in macOS QuartzCore headers:** https://github.com/hughbe/macOS-iOS-headers/blob/master/macOS/Frameworks/QuartzCore.framework/CAWindowServerDisplay.h

### 1b. Linear light vs gamma-encoded [M + inference]

**The measurement.** LTT Labs, "Is 1 Nit Enough? - Phone Minimum Display Brightness" (16 Apr 2026): https://www.lttlabs.com/articles/2026/04/16/phone-minimum-display-brightness
- Instrument: Konica Minolta LS-150, rated ±2% ±2 digits below 1 nit.
- Content: the YouTube SDR UI in light mode, about a 95% window, at minimum brightness with auto-brightness off.

| iPhone 17 (SDR, ~95% window, min brightness) | nits |
|---|---|
| Baseline | 0.998 |
| Zoom "Low Light" filter | 0.138 |
| Reduce White Point 100% | **0.051** |
| Low Light + RWP 100% | 0.004 |

**What the numbers mean:**
- 0.051 / 0.998 = **0.0511**. The code's `scale` at 100% is **0.05**, so the scale acts on linear light.
- If 0.05 were applied to gamma-encoded values, 100% RWP would give 0.0039× (sRGB EOTF) to 0.0014× (2.2 gamma), i.e. 0.001–0.004 nits. The measurement rules that out.
- Combining with Low Light should give 0.138 × 0.05 = 0.0069 nits. The measured 0.004 is close, given the meter's ±0.002 near the floor.
- **Implementation consequence:** to copy RWP, multiply linear-light RGB by `scale`. In encoded terms that is roughly `encoded * scale^(1/2.2)`, i.e. white at about 52% code value for the default 80%. Do not multiply encoded values by `scale`.

**Another possible reading [X].** The colour-matrix stage of Apple's display pipe is normally linear-light; the DCP/DisP CSC sits between de-gamma and re-gamma. So the scale may happen in the pipeline rather than in pixel buffers. Either way, the observable effect is a linear luminance multiply.

### 1c. Pixel values vs panel/backlight

- **[M, user observation, 2016 LCD iPhone]** On MacRumors, a user turned on Invert Colours in a dark room and toggled RWP: "there is no change in the black or the amount of light coming from the screen- the white text is just a bit dimmer." The backlight is untouched; only pixel drive values change.
  - https://forums.macrumors.com/threads/reduce-white-point.1965734/page-2
- **[S]** ElcomSoft and others recommend RWP for PWM-sensitive users: keep the panel brightness high (less PWM) and dim with RWP instead. This only works if RWP scales pixel values rather than panel current.
  - https://blog.elcomsoft.com/2018/10/iphone-xs-pwm-demystified-how-to-reduce-eyestrain-by-disabling-iphone-xs-and-xs-max-display-flicker/
- **[M]** An HN commenter (2026-03, item 47304230) adds that it "helps reduce brightness while leaving the phone at a higher brightness to reduce the modulation depth. This also results in color and contrast changes."
  - The "contrast changes" are probably perceptual: dimmer whites at the same ambient light, plus quantisation near black. [X]
- **[S]** Apple TV also has RWP (Display Accommodations). There, the effect can only reach the screen through the output signal (https://support.apple.com/HT207032). That fits a pixel-pipeline implementation.

## 2. Slider-to-effect mapping

**From code [S]:** `scale = 0.05 + 0.95 * (1 - intensity)`.
- Intensity ranges from 0.25 to 1.0 (25%–100%), and higher means dimmer. The tweaks below confirm the direction.
- The default is 0.8, which leaves **24%** of normal white luminance.
- The minimum slider value of 25% still dims to 76.25%.
- Turning RWP off is equivalent to scale = 1.

**Direction confirmed by tweaks [S].** jschiefner/advanced-brightness-slider-tweak maps its "darker" end to intensity 1.0 and its threshold to 0.25:
- Code: `newAdjustedWhitePointLevel = 1 - (level * 0.75f); // 1..0.25`
- https://github.com/jschiefner/advanced-brightness-slider-tweak/blob/main/ABSManager.xm
- The tweak sets the value with `MADisplayFilterPrefSetReduceWhitePointIntensity()` and toggles with `[[AXSettings sharedInstance] setReduceWhitePointEnabled:]`. It notes that `-[AXSettings setReduceWhitePointLevel:]` "does not work".
- Credit for the API goes to opa334/WhitePointModule: https://github.com/opa334/WhitePointModule, which also declares `kMADisplayFilterPrefReduceWhitePointIntensityMin/Max`.

**Measurements [M].** Only one independent instrument measurement was found: the LTT 100% point above. It equals the formula's 0.05. No published multi-point sweep (25/50/80%) was found on DisplayMate, Notebookcheck, Reddit, MacRumors or HN. Reddit's API was blocked from here.

## 3. Pipeline position, screenshots, HDR/EDR, True Tone / Night Shift / auto-brightness

**Pipeline [S].**
- backboardd sets the scale on CoreAnimation's WindowServer display object (`CAWindowServerDisplay`).
- The code branches on `[CAWindowServer server].supportsAccessibilityDisplayFilters`, a hardware filter path. Otherwise, or when `_forceSoftwareFilters` is set, it uses a "software filters" UI client.
- This is the same mechanism as Color Filters and Invert.
- History:
  - RWP was once its own MediaAccessibility display-filter category. Its keys were `__ReduceWhite__.MADisplayFilterCategoryEnabled` and `__ReduceWhite__.MADisplayFilterType`. iOS's AccessibilityDataMigration migrated these to `ReduceWhitePointEnabled` + `MADisplayFilterReduceWhitePointIntensity`. Strings: https://github.com/blacktop/ipsw-diffs/blob/main/iOS/18_5_22F76__vs_26_0_23A5260n/MACHOS/AccessibilityDataMigration.md
  - RWP has existed since iOS 7.1 (`reduceWhitePointLevel` in iOS 7.1 AXSettings headers).

**Screenshots [X, likely unaffected].**
- No source explicitly confirms this for RWP.
- Gadget Hacks says Color Filters "do not affect screenshots, screen recordings, and screen mirroring", and Night Shift cannot be captured. RWP goes through the same display-side colour matrix, so the same is very likely.
- Contrast: Increase Contrast and Reduce Transparency do show in screenshots, because they change app rendering.
- Worth verifying on a device.

**HDR/EDR [M user reports + S].**
- Lightroom iOS: "I enabled the Reduce White Point option, and bam…HDR range goes all red". The poster attributed this to the setting "further limit[ing] display of highlights", and disabling RWP restored HDR (users on iPhone 13 Pro and 14 Pro).
  - https://community.adobe.com/t5/lightroom-ecosystem-cloud-based-discussions/iphone-14-pro-lost-hdr-display-capability-in-lightroom-for-ios/m-p/14539699
- HDR videos showing black in Photos were fixed by turning off RWP: https://scottandrew.com/blog/2024/10/if-hdr-videos-show-a-black-screen-in-the-ios-photo/
- HN (2026-08, item 49405155): "it seems like 'reduce white point' overrides any of these effects", referring to HDR brightness boosts in web/app content.
- WebKit's WebContent sandbox and notification allow-list include `_AXNotification_AXMRReduceWhitePoint` / `_AXNotification_AXMRReduceWhitePointAmount`. So the web engine reacts to RWP changes, probably for EDR headroom or media. [X on purpose]
  - https://github.com/wh1te4ever/sbx_pl/blob/main/iOS/27.2.1_24B91034/sb_profiles/com.apple.WebKit.WebContent.sb
- **Inference [X]:** with RWP on, iOS reports little or no EDR headroom to apps, or the AX scale clips the HDR range. Either way, HDR highlights are not allowed to exceed the reduced white.

**Night Shift / True Tone [S, from API surface].**
- `CAWindowServerDisplay` has separate entry points:
  - `setWhitePoint:rampDuration:error:` and `setWhitePointMatrix:scale:` (True Tone / Night Shift white-point adaptation).
  - `setColorMatrix:scale:rampDuration:`.
  - `setAccessibilityColorMatrix:scale:` (accessibility: RWP and Color Filters).
- They are independent inputs that the WindowServer composes, so RWP stacks with Night Shift and True Tone.
- Headers: https://github.com/MTACS/iOS-17-Runtime-Headers/blob/master/Frameworks/QuartzCore.framework/CAWindowServerDisplay.h
- Users routinely combine RWP with Night Shift, Color Filters and the Zoom Low Light filter (HN threads).

**Auto-brightness [S/M].**
- RWP does not change the brightness slider or auto-brightness; it multiplies on top of them.
- Jailbreak tweaks that chain "brightness then RWP" explicitly turn auto-brightness off while in RWP range, so iOS cannot raise the backlight. That implies the two are independent (ABS tweak README).

**Display Pulse Smoothing (iPhone 17) [M].**
- Turning RWP on turns off Display Pulse Smoothing and does not re-enable it later. https://blog.elcomsoft.com/2025/09/iphone-17-the-end-of-pwm-flickering/
- An HN user adds that the UI doesn't reflect this until you reopen the Display section (item 50514040).
- Possible reason [X]: both claim the same low-luminance dimming path.

## 4. Implementing components (iOS)

| Layer | Component | Evidence |
|---|---|---|
| Preference | MediaAccessibility `MADisplayFilterPref{Get,Set}ReduceWhitePointIntensity`, category `__ReduceWhite__` (category 3) | tbd exports (theos/sdks, phracker/MacOSX-SDKs); tweaks; moubry colormode.c |
| On/off | libAccessibility `_AXSReduceWhitePointEnabled` / `_AXSSetReduceWhitePointEnabled`; `AXSettings.reduceWhitePointEnabled` | darling stubs; ABS tweak |
| Consumer / maths | **backboardd → BackBoard.axbundle `AXBDisplayFilterManager`** (`_applyMatrixFilter:whitePointReduction:displayType:`) | decompiled iOS 18.2 + 26.1 |
| Applier | QuartzCore `CAWindowServerDisplay setAccessibilityColorMatrix:scale:` → `CA::WindowServer::Server::set_accessibility_color_matrix`; ramps via `CAAccessibilityRamper` | decompiled QuartzCore |
| Hardware | display-pipe CSC when `supportsAccessibilityDisplayFilters`, else software filter overlay client | `_updateMatrixSupportForDisplayType:` |
| Telemetry (macOS) | CoreComposite `CCAccessibilityColorFilterData {_reduceWhitePoint, _reduceWhitePointAmount}` (data record only, not the renderer) | https://github.com/thatmarcel/macOS-26.4-headers/blob/main/headers/CoreComposite/CCAccessibilityColorFilterData.h |

- RWP is **not** in CoreBrightness, and nothing shows it in IOMobileFramebuffer/DCP directly. Its only route to hardware is the CA WindowServer path.
- SpringBoard/BackBoard expose `toggleReduceWhitePoint`, which is used by the accessibility shortcut.

**Open-source code that sets RWP:**
- opa334/WhitePointModule (CC module): https://github.com/opa334/WhitePointModule
- jschiefner/advanced-brightness-slider-tweak: https://github.com/jschiefner/advanced-brightness-slider-tweak
- hiapk/ControlX (toggle)
- moubry/dotfiles colormode.c (**macOS**, see below)

## 5. macOS replication attempts and their problems

**Native, hidden: moubry/dotfiles `colormodes/colormode.c` (macOS Tahoe 26.5) [S].**
- Links: https://github.com/moubry/dotfiles/blob/main/colormodes/colormode.c and the README in the same folder.
- What it does: it calls `MADisplayFilterPrefSetReduceWhitePointIntensity(3, v)` and `MADisplayFilterPrefSetCategoryEnabled(3, 1)`. Its README calls category 3 `__ReduceWhite__`, which "pulls the white point down", and says the change "applies live and persists across sleep and reboot exactly like ticking the checkbox by hand."
- **Category argument:** it is a small integer passed by value. Out-of-range values write unprefixed global keys that "WindowServer only honours the prefixed keys" means are ignored. Intensities are stored globally, with no prefix.
- **`defaults write` alone does nothing.** The MediaAccessibility setters post the change notification that makes the display server re-read.
- **Its claim about gamma:** `CGSetDisplayTransferByFormula` "return[s] success but [is] silently ignored on Apple Silicon / Tahoe". Treat this as one project's claim; it conflicts with Lunar, which still uses gamma on Apple Silicon.
- **Its value range:** it treats the intensity as 0..1 (coffeemode default 0.35). iOS's documented range is 0.25..1.0, so values below 0.25 may be clamped by the consumer. [X]
- **Takeaway:** macOS WindowServer appears to already contain an RWP consumer. Check whether the macOS consumer uses the same `0.05 + 0.95(1 - I)` maths; grep SkyLight/WindowServer/QuartzCore for the 0.95/0.05 constants near `MADisplayFilterPrefGetReduceWhitePointIntensity`.

**Gamma tables: Lunar "Sub-zero dimming", Gamma Dimmer, f.lux, Gamma Control, MonitorControl [S].**
- Lunar FAQ: https://lunar.fyi/faq
  - **HDR gets disabled:** "macOS disabling HDR whenever there's an app using the system Gamma API … HDR on macOS uses an EOTF that's incompatible with the Gamma transfer function … macOS keeps turning off HDR even after Lunar tries to reset Gamma using `CGDisplayRestoreColorSyncSettings()`. The only solution is to quit the app."
  - **Apps conflict:** "If two apps use the Gamma API at the same time, conflicts will appear." Night Shift "doesn't conflict … as it uses a lower level API."
  - **Screen can go black:** `CGDisplayRestoreColorSyncSettings()` "will sometimes set all RGB Gamma tables to 0", producing black screens. Lunar detects zero tables and forcibly re-applies them.
  - **It can only darken**, never brighten.
  - **XDR changes:** after macOS 26.3, Lunar's XDR uses the gamma method too. That clips HDR content and can't coexist with f.lux.
- Gamma Dimmer (lowtechguys): https://lowtechguys.com/gammadimmer/
  - Conflicts with f.lux, Lunar and Gamma Control ("invalid values").
  - The macOS Gamma API bug can blacken a screen until it is reconnected.
  - macOS can remove dimming after wake, so the app re-applies it.
  - Overlay fallback is needed for DisplayLink, Sidecar, AirPlay and virtual displays.
  - App Store builds can't overlay above fullscreen windows.
- Gamma Control (Michel Fortin, about US$19–25): https://michelf.ca/projects/gamma-control/ and its /algorithm/ page.
  - It lowers white luminance by "stretching the profile curve horizontally", passing its curve through the display profile's curve.
  - Settings can persist as an exported ICC profile.
  - Its docs don't say whether it works in linear or encoded space.
  - Pitched for PWM avoidance: keep the screen at max brightness and lower the white luminance in software.
- MonitorControl discussion: screenshots appeared dimmed/faded with its software dimming on some setups. https://github.com/MonitorControl/MonitorControl/discussions/1189

**Overlays: Lunar overlay mode, Gamma Dimmer fallback, Screen Tint (FIPLAB) [S].**
- They work around gamma conflicts and HDR shutdown.
- Downsides:
  - Alpha blending happens in the window compositor's space. That is usually not linear, so the result is not a true linear-light multiply.
  - Overlays can't always cover fullscreen apps, the menu bar, the cursor, or the login screen.
  - They can be captured in screenshots unless the window is excluded from capture.

**Apple built-ins people suggest instead.**
- Display Calibrator Assistant / a custom ICC profile with a lower target white luminance: https://forums.macrumors.com/threads/reduce-white-point-equivalent-for-macos.2315202/
- macOS's own "white point" in calibration only changes colour temperature. It does not reduce intensity.

---

## Separation summary

**Measured / observed [M]:**
- RWP 100% on iPhone 17 at min brightness: 0.051 vs 0.998 nits (5.1%) (LTT).
- Black-level light is unchanged by RWP on an LCD iPhone (MacRumors user).
- HDR range collapses or HDR video goes black with RWP on (Adobe and other user reports).
- Display Pulse Smoothing is turned off by RWP (ElcomSoft, HN).

**Credible / decompiled [S]:**
- `scale = clamp(0.05 + 0.95*(1-I), 0.05, 1)`, applied via `setAccessibilityColorMatrix:scale:` (backboardd AXBDisplayFilterManager, iOS 18.2 and 26.1).
- Log-space ramps (CAAccessibilityRamper).
- Inverted colours take a separate matrix-offset branch.
- macOS WindowServer honours the `__ReduceWhite__` MediaAccessibility category (moubry).
- Gamma-API side effects on macOS (Lunar and Gamma Dimmer docs).

**Speculation [X]:**
- Exact pipeline stage on Apple Silicon (DCP CSC, linear) and whether screenshots exclude it.
- Why RWP and Pulse Smoothing are mutually exclusive.
- Whether the macOS consumer uses the same constants.
- What WebKit does with the RWP notifications.
- Whether intensity values below 0.25 are clamped.
