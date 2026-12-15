# SharpSpace 1440

A native macOS menu-bar app that gives a real 1080p monitor a bigger,
HiDPI-rendered workspace — up to a fake 2560×1440 — with a Liquid Glass UI.


## Install (easy way)

1. Download the **DMG** from [Releases](https://github.com/growthbydeven/sharpspace-1440/releases/latest).
2. Open it, drag **SharpSpace1440** into **Applications**.
3. First launch only: **right-click the app → Open** (it is ad-hoc
   signed, not notarised, so macOS asks once).
4. Click the display icon in the menu bar and pick a workspace.

macOS 14+ · Apple Silicon + Intel (universal) · Liquid Glass on macOS 26+.

Built and tested on:

- **Monitor:** Samsung C27R50 / LC27R500, 27" curved VA, **1920×1080 @ 60Hz**, HDMI 1.4, ~81 ppi
- **Mac:** MacBook Air M4 base, 13"

## The honest truth first

No app can turn this panel into a 1440p panel. It has exactly
1920×1080 physical pixels and its maximum accepted signal is
1920×1080 @ 60Hz. Sending it a real 2560×1440 signal gets
"Not Optimum Mode", not a sharper picture.

What software *can* do — and what this app does — is the
BetterDisplay/DeskPad trick:

1. macOS creates a **virtual display** at a bigger logical size
   (e.g. 2560×1440), rendered HiDPI at 2× (5120×2880 backing).
2. The Samsung **mirrors** that virtual display.
3. The GPU downscales the big desktop to the Samsung's real
   1920×1080 output.

Result: **more workspace + smoother text than plain 1080p**,
but UI gets smaller and the image is a downscale, so it can
never be as sharp as a real 1440p/4K panel. More space and
maximum sharpness trade against each other on this monitor.

## Presets (pick in the menu bar)

| Preset | Desktop | Rendered | Workspace | UI size vs now | Feel |
|---|---|---|---|---|---|
| Sharpest — same size | 1920×1080 HiDPI | 3840×2160 | same | same | Smoothest text |
| **Balanced — recommended** | 2048×1152 HiDPI | 4096×2304 | +14% | ~6% smaller | Best all-day |
| More space+ | 2304×1296 HiDPI | 4608×2592 | +44% | ~17% smaller | Roomy |
| Fake 1440p — max space | 2560×1440 HiDPI | 5120×2880 | +78% | 25% smaller | Small text, heaviest GPU/battery |
| Fake 1440p — light | 2560×1440 1× | 2560×1440 | +78% | 25% smaller | Lighter, less smooth |

For 6-hour work at arm's length on 81 ppi, start with
**Balanced**. Try Fake 1440p to see the space, but expect
small, slightly soft text — that is physics, not a bug.

## Build from source (optional)

1. Unzip, open the folder.
2. Double-click **`build.command`** (if macOS says it is not executable, run `chmod +x build.command` once in Terminal).
   - First time, macOS may block it: right-click → Open.
   - If it asks to install Command Line Tools, let it, then run again.
3. The app opens as a **display icon in the menu bar** (no Dock icon).
4. Click it, pick a preset. The Samsung switches in ~1 second.
5. **Off** in the menu (or Quit) returns the Samsung to normal 1080p.

Move `SharpSpace1440.app` to `/Applications` if you want to keep it,
then enable "Launch at login" in its menu.

**v1.1 — set-and-forget:** the app now remembers the last preset that
applied successfully and restores it automatically on launch and after
HDMI reconnect/wake ("Restore last preset automatically", on by
default). Launch at login alone only opened the menu icon and left the
Samsung at plain 1080p. Picking **Off** clears the saved preset, so it
stays off until you pick one again. Display serials are now fixed per
preset (v1.0 used a per-launch random hash, so macOS could not
remember each mode cleanly).

## Samsung settings that matter with this

Keep the calibration settings, plus:

- System → PC/AV Mode (HDMI) = **PC**
- Picture Size = **Auto / Screen Fit** (no overscan, 1:1 mapping)
- MagicUpscale = **Off** (it double-processes an already-scaled image)
- Sharpness ≈ **60–64**; higher adds halos on downscaled text
- HDMI Black Level = **Normal**, Game Mode / Eye Saver / Eco = Off

Optional, for thicker text rendering on low-ppi panels (logout after):

```sh
defaults write -g AppleFontSmoothing -int 2
```

## If something looks wrong

- **Black / wrong screen:** quit the app (Cmd+Q won't work, it's menu-bar
  only — use Quit in its menu, or Activity Monitor → SharpSpace1440 →
  Quit). The virtual display dies with the app and macOS restores the
  Samsung by itself. Unplugging HDMI also resets it.
- **"Samsung not found":** connect over HDMI first, click Refresh.
- **Log:** `~/Library/Logs/SharpSpace1440.log`
- This uses Apple's **private** CGVirtualDisplay API (same as
  BetterDisplay/DeskPad). Personal use only, not App Store material,
  and a future macOS could change it.

## The ready-made alternative

**BetterDisplay** (free core, Pro for some features) does this same
virtual-display mirroring plus native smooth scaling, RGB forcing and
brightness control, battle-tested. If this little app ever breaks after
a macOS update, that is the fallback — and honestly the better
long-term tool. This app is the small, single-purpose version.

## The only real fix

A **27" 4K** monitor scaled to "looks like 2560×1440" gives exactly
the 1440p workspace you want, rendered at 5120×2880 and shown on
3840×2160 real pixels (~163 ppi) — genuinely sharp. A 27" 5K is
perfect 2×. No setting on the C27R50 gets there; it is an 81 ppi
panel and will always look soft next to the MacBook's Retina screen.

## v2.0 — Liquid Glass

- Menu bar is now just six glass cards: Sharp / Balanced / Roomy /
  1440p / 1440p Light / Off. No paragraphs.
- Separate **Settings window** (gear in the menu): Display / General /
  About sidebar, grouped forms, Liquid Glass window chrome.
- Native Apple Liquid Glass (`glassEffect` / `glassProminent`) on
  macOS 26+, soft material fallback below — same pattern as Mega Muse.
- Remembers the last workspace across quit/reopen, login, wake and
  HDMI reconnect. Off forgets it.
- Fixed: v1 said "No external monitor found" while a preset was On
  (mirrored displays vanish from `NSScreen.screens`).
