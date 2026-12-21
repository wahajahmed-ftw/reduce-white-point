# How Reduce White Point works, and how this app reproduces it on macOS

Research done on macOS 27.2.1 (build 26B131), MacBook Pro M4 with a Liquid Retina XDR display, 21 Dec 2026.
Tools: `dyld_info` (exports, imports, disassembly of the dyld shared cache), small C probes in `probes/`,
and decompiled iOS 18.2 / 26.1 system code from public restore dumps:
[AXBDisplayFilterManager.mm (iOS 26.1)](https://github.com/EthanArbuckle/iPhone18-3_26.1_23B85_Restore/blob/main/System/Library/AccessibilityBundles/BackBoard.axbundle/BackBoard/AXBDisplayFilterManager.mm),
[AXBDisplayFilterManager.m (iOS 18.2)](https://github.com/EthanArbuckle/iPhone17-1_18.2_22C152_Restore/blob/main/System/Library/AccessibilityBundles/BackBoard.axbundle/AXBDisplayFilterManager.m).
The web research write-up is in [web-research.md](web-research.md).

## 1. What iOS does

Source: `-[AXBDisplayFilterManager _applyMatrixFilter:whitePointReduction:displayType:]` in
`BackBoard.axbundle` (decompiled iOS 26.1, linked above).

1. Reduce White Point is "on" when MediaAccessibility display-filter **category 3** is enabled and its
   type is `0x80`. The intensity is `MADisplayFilterPrefGetReduceWhitePointIntensity()`:
   range 0.25–1.0, default 0.8 (the Settings slider shows 25%–100%).
2. backboardd takes the current colour-filter matrix (`MADisplayFilterCopySystemFilter`, 3×3, converted
   from double to float) and the filter's gain (`MADisplayFilterGetGain`, normally 1.0), then:

   ```
   if reduction > 0.0001:
       if invert colours is on:
           grayscale on:  add reduction * 0.05 to every matrix entry
           grayscale off: add reduction * 0.3  to the three diagonal entries
       else if 1 - reduction < gain:
           gain = (1 - reduction) * 0.95 + 0.05
   scale = clamp(gain, 0.05, 1.0)
   [CAWindowServerDisplay setAccessibilityColorMatrix:matrix scale:scale]   // every display
   ```

3. So Reduce White Point is **one uniform multiplier** on the display's accessibility colour stage:
   no tone curve, no highlight clamp. 25% → 0.7625, 50% → 0.525, 80% → 0.24, 100% → 0.05.
4. The multiplier acts on **linear light**. Independent check: LTT Labs measured an iPhone 17 at
   0.998 nits normally and 0.051 nits with RWP at 100% (ratio 0.051 ≈ the 0.05 floor). A multiply on
   gamma-encoded values would have given 0.001–0.004 nits.
5. Changes apply at once on iPhones. Only `AXDeviceIsJ5XX()` devices ramp the change over
   `log2(|Δ| + 1)` seconds.

## 2. What macOS has (and lacks)

Observed in the macOS 27.2.1 shared cache:

| Piece | On macOS? | Evidence |
|---|---|---|
| The preference (intensity 0.25–1.0, default 0.8, key `MADisplayFilterReduceWhitePointIntensity`) | Yes | `MediaAccessibility` exports `MADisplayFilterPrefGet/SetReduceWhitePointIntensity`; `probes/read_state.c` reads 0.8 |
| The on/off state (category 3, type 0x80) and its notification `com.apple.accessibility.reduce.white.point` | Yes | `libAccessibility` `_AXSReduceWhitePointEnabled` / `_AXSSetReduceWhitePointEnabled` (disassembled) |
| A Settings switch | **No** | `AccessibilitySettingsExtension` strings have no white-point entry |
| Anything that turns the preference into a screen change | **No** | No image in the cache imports `MADisplayFilterPrefGetReduceWhitePointIntensity`; `MADisplayFilterCopySystemFilter` ignores category 3 |
| The display stage iOS uses: `-[CAWindowServerDisplay setAccessibilityColorMatrix:scale:]` | Yes | Selector present in the macOS QuartzCore cache |
| A client API that reaches that stage with a **scale** | Yes | `SkyLight` `SLSSetAccessibilityAdjustments` + `kSLSAccessibilityAdjustmentScale` |

### How macOS Color Filters reach the screen

`libUADaemon.dylib` (inside `universalaccessd`) calls `MADisplayFilterCopySystemFilter` →
`MADisplayFilterGetMatrix` → converts the 9 doubles to 9 floats → puts them in a `CFData` (36 bytes) under
`kSLSAccessibilityAdjustmentMatrix` → `SLSSetAccessibilityAdjustments(dict)`. It never sends a scale.

### What WindowServer does with that dictionary

`SkyLight` server handler `_XSetAccessibilityAdjustments` (disassembled):

- `kSLSAccessibilityAdjustmentMatrix`: `CFData`. Options bit 1 clear → at least 36 bytes, read as a 3×3 float
  matrix. Missing → `reset_ax_adjustments` (identity, scale 1).
- `kSLSAccessibilityAdjustmentScale`: number, read as float, **default 1.0**.
- `kSLSAccessibilityAdjustmentOptions`: number, default 1.
- `kSLSAccessibilityAdjustmentTargetDisplay`: display ID. If it's missing, every display is used.
- Then `apply_ax_matrix(display, matrix, scale)` → `WS::Displays::SLCADisplay::set_accessibility_matrix`
  → `setAccessibilityColorMatrix:scale:` on the display and its mirrors, then a display redraw.
- No entitlement check is made before this. A normal user process gets `kCGErrorSuccess` (0).
- A WindowServer debug option (`0x800000eb`) can switch AX matrices off globally. It is off by default.

## 3. The replication

The app does on macOS what backboardd does on iOS, through the same CoreAnimation stage:

1. It computes `scale` with Apple's formula, including the gain rule, the 0.05 floor and the
   invert-colours branch (`Sources/WhitePointCore/Formula`).
2. It sends `{matrix: current colour-filter matrix, scale}` to WindowServer. Sending the current matrix
   keeps the user's Color Filters intact. Sending scale 1.0 is exactly what macOS itself sends, so "off"
   restores the stock state.
3. It stores on/off and intensity (0.25–1.0, default 0.8, same as Apple) in its own defaults domain,
   **not** in Apple's MediaAccessibility preference. This was a deliberate change after measuring:
   - Every MediaAccessibility preference write posts `com.apple.mediaaccessibility.displayFilterSettingsChanged`.
     (libAccessibility's own `kAXSReduceWhitePointEnabledNotification` is posted only inside the writing process.)
   - `universalaccessd` answers that notification by re-sending its matrix **without a scale**
     (`libUADaemon` sends in every branch, identity included). Its log shows the update running
     0.22–0.3 s after the notification.
   - So storing the setting in Apple's preference would flash the screen to full brightness on every
     toggle or slider move. With its own store, normal use never wakes universalaccessd.
4. It still re-applies 0.35, 0.7 and 1.5 s after a Color Filters notification, a display change, wake or
   a session switch, plus every 30 s while on, because universalaccessd resets the scale at those times.

## 4. What is still unverified

- **Pixels on the panel.** This session had no Screen Recording permission and nobody was in front of
  the screen. The call is accepted (returns 0) and the code path was read end to end, but the visual
  result needs a human look. See the README's "Check it yourself" section.
- **Invert Colors on Mac.** Mac inversion uses `CGDisplaySetInvertedPolarity`. The iOS invert branch
  assumes inversion happens after the matrix, and the ordering on Mac was not confirmed.
- **HDR/EDR.** iOS limits HDR when RWP is on. How macOS's CA stage treats EDR headroom under a scale < 1
  is not checked.
