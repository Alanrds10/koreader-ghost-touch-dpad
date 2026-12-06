# KOReader Ghost Touch D-Pad (`2-dpad-l-gestures.lua`)

A **KOReader User Patch** that acts as a global touch firewall and turns a ghost-touching touchscreen into a **swipe-only Virtual D-Pad with L-Gestures**.

Built to rescue a Kindle Basic (11th Gen, 2022) suffering from severe phantom touches, where disabling taps natively inside a book wasn't enough because the file browser, top/bottom menus, and pop-up dialogs still registered false clicks.

---

## Features

* **Global Touch Firewall:** Intercepts raw touch events in `GestureDetector:feedEvent` before they reach the UI, blocking 100% of single taps, double taps, long-presses, micro-jitters, and sudden coordinate "teleports" caused by failing digitizers.
* **Virtual D-Pad (`FocusManager`):** Enables KOReader's built-in non-touch D-Pad navigation across the file browser, menus, and dialogs while keeping the touchscreen driver active for swipe detection.
* **High-Contrast Focus Highlight:** Replaces KOReader's thin default underline with a solid **inverted black bar with white text** (or a configurable thick border box) so you can always see the active selection at a glance.
* **L-Gestures for Confirm & Back:** Uses continuous 90° L-shaped strokes (`↓ →` to Confirm, `↓ ←` to Back/Close)—virtually impossible for phantom touches to trigger accidentally.
* **Smart List Pagination:** Automatically maps horizontal swipes (`←` / `→`) to Next/Previous page in single-column paginated lists (file browser, history, TOC), while preserving horizontal cursor movement in multi-column toolbars and dialogs.
* **Configurable Dead Zones:** Supports normalized `DEAD_ZONES` rectangles to discard any touch trace originating from a damaged edge or noisy spot on the screen.
* **Crash-Safe Hooks:** Wraps touch processing and focus rendering in `pcall` so unexpected edge cases log to `crash.log` instead of crashing KOReader.

---

## Gesture Map

| Gesture | While Reading (`ReaderUI`) | File Browser / Menus / Dialogs |
| :--- | :--- | :--- |
| **Swipe Left (`←`)** | Next page | Next list page (1-col lists) / Move Left (toolbars & dialogs) |
| **Swipe Right (`→`)** | Previous page | Previous list page (1-col lists) / Move Right (toolbars & dialogs) |
| **Swipe Down (`↓`)** | Open Top Menu | Move focus Down |
| **Swipe Up (`↑`)** | Open Bottom Menu | Move focus Up |
| **L-Gesture (`↓ →`)** | Confirm (`Press`) | Confirm / Open / Select (`Press`) |
| **Inverted L (`↓ ←`)** | Back | Back / Close menu or dialog (`Back`) |
| **Taps / Holds / Jumps** | Blocked | Blocked |

> **Tip:** For L-gestures (`↓ →` and `↓ ←`), draw a clear downward stroke followed by a sharp 90° turn left or right in one continuous motion. Rounded curves are intentionally rejected to avoid false triggers.

---

## Installation

*(Requires KOReader. On Kindle devices, a jailbreak is required first.)*

1. Download [`2-dpad-l-gestures.lua`](https://raw.githubusercontent.com/Alanrds10/koreader-ghost-touch-dpad/main/2-dpad-l-gestures.lua) (Right-click → **Save Link As...**).
2. Connect your e-reader via USB or SSH and copy `2-dpad-l-gestures.lua` into your `koreader/patches/` directory (create the `patches` folder if it does not exist).
3. Restart KOReader.

### Easy Rollback
If anything feels off or you want to disable the patch at any time:
* Connect via USB or SSH and delete or rename `koreader/patches/2-dpad-l-gestures.lua` (e.g., to `2-dpad-l-gestures.lua.bak`), **or**
* Open the file and set `ENABLED = false` at the top of the `CFG` block, then restart KOReader.

---

## Configuration (`CFG`)

All tuning parameters live in the `CFG` table at the top of `2-dpad-l-gestures.lua`:

| Option | Default | Description |
| :--- | :--- | :--- |
| `ENABLED` | `true` | Master switch to enable or disable the patch without deleting it. |
| `DEBUG_LOG` | `false` | Logs accepted/rejected gestures to `koreader/crash.log`. |
| `RAW_SAMPLE_LOGS` | `0` | Number of raw touch samples to log on startup (used for `DEAD_ZONES` calibration). |
| `FOCUS_HIGHLIGHT_ENABLED` | `true` | Toggles the high-contrast focus highlight. |
| `FOCUS_STYLE` | `"invert"` | `"invert"` (solid black bar, white text) or `"box"` (thick border — useful for Mosaic cover view). |
| `FOCUS_BORDER_PX` | `5` | Border thickness in pixels when using `"box"` mode or on already-inverted buttons. |
| `MIN_SAMPLES` | `4` | Minimum continuous touch samples required (filters out stationary taps and single-frame noise). |
| `MAX_JUMP_RATIO` | `0.22` | Maximum allowed jump between consecutive points as a fraction of screen width (blocks phantom teleports). |
| `MIN_SWIPE_RATIO` | `0.28` | Minimum straight swipe distance as a fraction of screen width. |
| `STRAIGHT_TOLERANCE` | `0.35` | Maximum perpendicular drift ratio for straight swipes (`0.35` ≈ 19°). |
| `MIN_LEG_RATIO` | `0.16` | Minimum length for **each leg** of an L-gesture as a fraction of screen width. |
| `DEAD_ZONES` | `{}` | List of normalized screen rectangles where starting touches are ignored. |

---

## Calibrating Dead Zones (`DEAD_ZONES`)

If your ghost touches consistently originate from a specific damaged spot or screen edge, you can exclude that area using `DEAD_ZONES`. Any touch trace that **starts** inside a dead zone is immediately discarded.

`DEAD_ZONES` uses **normalized coordinates (`0.0` to `1.0`)**, so the configuration stays resolution independent:
* `(0.0, 0.0)` = top-left corner
* `(1.0, 1.0)` = bottom-right corner

### 1. Capture ghost-touch coordinates
1. Open `koreader/patches/2-dpad-l-gestures.lua` and temporarily enable raw sample logging in the `CFG` block:
   ```lua
   DEBUG_LOG = true,
   RAW_SAMPLE_LOGS = 80,
   ```
2. Save the file, restart KOReader, and set the e-reader down on a flat surface **without touching it** for 30–60 seconds so the log captures only phantom events.

### 2. Read `koreader/crash.log`
Connect via USB or SSH and open `koreader/crash.log`:
1. Near the start of the latest session, note your screen resolution:
   ```text
   framebuffer resolution: {
     h = 1448,
     w = 1072
   }
   ```
2. Scroll down to the `[DPadLGestures]` raw sample entries and look for recurring `x=` and `y=` pixel values (ignore `nil` entries).

### 3. Convert pixels to normalized values
Divide the noisy pixel coordinates by your screen width (`w`) and height (`h`), then add a small padding margin (around `0.03` to `0.05`) around the affected area:

* `x_norm = x / w`
* `y_norm = y / h`

**Example:** On a `1072 × 1448` screen, if ghost touches repeatedly appear around `x = 20..85` along the entire left edge:
* `85 / 1072 ≈ 0.08` → adding a safety margin gives `x1 = 0.0, x2 = 0.12`, with `y1 = 0.0, y2 = 1.0`.

### 4. Add your zones to `CFG.DEAD_ZONES`
You can define one or multiple rectangles in `2-dpad-l-gestures.lua`:

```lua
DEAD_ZONES = {
    -- Example 1: Ignore the leftmost 12% of the screen
    { x1 = 0.0, y1 = 0.0, x2 = 0.12, y2 = 1.0 },

    -- Example 2: Ignore a specific noisy spot near the bottom-right corner
    -- { x1 = 0.80, y1 = 0.82, x2 = 1.0, y2 = 1.0 },
},
```

### 5. Turn off debug logging and restart
Once your dead zones are set, restore the logging flags to keep `crash.log` clean:
```lua
DEBUG_LOG = false,
RAW_SAMPLE_LOGS = 0,
```
Save the file and restart KOReader.

> **Tip:** Keep dead zones as tight as possible—especially away from the center of the screen—because your intentional swipes and L-gestures must **begin** outside any dead zone to be recognized.

---

## Optional Tip: Flat Library View (No Subfolder Navigation)

If you send books via Calibre and prefer seeing all your books in a single flat paginated list without opening author folders, you can edit `koreader/settings.reader.lua` directly from your computer:

```lua
["home_dir"] = "/mnt/us/documents",
["lastdir"] = "/mnt/us/documents",
["show_flat_view"] = true,
```

*(Adjust the path to match your e-reader's books directory. Note: on KOReader `v2026.07.1`, `show_flat_view` also hides folders inside directory-picker dialogs, so temporarily set it to `false` if you need to pick an inbox folder for Wireless Calibre from the UI.)*

---

## Notes & Limitations

* **Software workaround only:** This patch cannot repair a physically failing digitizer. Severe hardware ghost touches may still fire underneath and affect battery life, and the patch only runs while KOReader is open (it does not affect the stock Kindle home screen).
* **Dialog close buttons (`X`):** In KOReader's D-Pad mode, title-bar `X` buttons are outside the focus grid. Always use the **Inverted L (`↓ ←`)** gesture (`Back`) to close pop-up dialogs (such as Frontlight settings).
* **Tested on:** Kindle Basic 11th Gen (2022), Firmware `5.19.2.0.1`, KOReader `v2026.07.1`. It should theoretically work on other touchscreen e-readers running KOReader (Kobo, PocketBook, other Kindle models), though those haven't been tested yet.

---

## License

MIT License - feel free to use, modify, and share. Pull requests and device test reports are welcome!
