# koreader-ghost-touch-dpad

My Kindle Basic (11th Gen, 2022) developed severe ghost touches that made both the stock UI and KOReader menus almost unusable. Disabling taps natively in KOReader helps inside a book, but the file browser, top/bottom menus, and pop-up dialogs still trigger phantom clicks.

To make the device usable again, I built a KOReader **User Patch** (`2-dpad-l-gestures.lua`) that acts as a global touch firewall and turns the screen into a swipe-only virtual D-Pad.

**GitHub Repo:** https://github.com/Alanrds10/koreader-ghost-touch-dpad

### What it does
* **Global Touch Firewall:** Intercepts raw touch events before they reach the UI, blocking 100% of single taps, double taps, long-presses, and sudden coordinate "teleports" caused by failing digitizers.
* **Virtual D-Pad (`FocusManager`):** Enables KOReader's built-in non-touch D-Pad navigation across the file browser, menus, and dialogs, with a high-contrast **inverted black highlight bar** (configurable to a thick border box) so you always know what is selected.
* **L-Gestures for Confirm / Back:** Uses continuous 90° L-shaped strokes (`↓ →` to Confirm, `↓ ←` to Back/Close), which are virtually impossible for ghost touches to trigger by accident.
* **List Pagination:** Automatically maps `←` / `→` to Next/Previous page in single-column paginated lists (like the file browser, history, or TOC), while keeping `←` / `→` as horizontal cursor movement in multi-column toolbars and dialogs.
* **Configurable Dead Zones:** Includes an optional `DEAD_ZONES` setting in the file if your ghost touches always originate from a specific damaged edge or spot.

### Gesture Map
| Gesture | While Reading | File Browser / Menus / Dialogs |
| :--- | :--- | :--- |
| **Swipe Left (`←`)** | Next page | Next list page (1-col lists) / Move Left (toolbars & dialogs) |
| **Swipe Right (`→`)** | Previous page | Prev list page (1-col lists) / Move Right (toolbars & dialogs) |
| **Swipe Down (`↓`)** | Open Top Menu | Move focus Down |
| **Swipe Up (`↑`)** | Open Bottom Menu | Move focus Up |
| **L-Gesture (`↓ →`)** | Confirm (`Press`) | Confirm / Open / Select (`Press`) |
| **Inverted L (`↓ ←`)** | Back | Back / Close menu or dialog (`Back`) |
| **Taps / Holds / Jumps** | Blocked | Blocked |

### Calibrating Dead Zones (`DEAD_ZONES`)

If your ghost touches consistently originate from a specific damaged spot or screen edge, you can exclude that area using `DEAD_ZONES`. Any touch trace that **starts** inside a dead zone is immediately discarded.

`DEAD_ZONES` uses **normalized coordinates (`0.0` to `1.0`)**, so the configuration stays resolution-independent:
* `(0.0, 0.0)` = top-left corner
* `(1.0, 1.0)` = bottom-right corner

#### 1. Capture ghost-touch coordinates
1. Open `koreader/patches/2-dpad-l-gestures.lua` and temporarily enable raw sample logging in the `CFG` block:
   ```lua
   DEBUG_LOG = true,
   RAW_SAMPLE_LOGS = 80,

### Installation
*(Requires KOReader - on Kindle, a jailbreak is required first.)*

1. Download `2-dpad-l-gestures.lua` from the GitHub repo.
2. Copy it into your `koreader/patches/` folder (create the `patches` folder if it doesn't exist).
3. Restart KOReader.

**Easy Rollback:** If anything feels off or you want to disable it, just connect your device via USB/SSH and delete or rename `2-dpad-l-gestures.lua` (or set `ENABLED = false` at the top of the file).

### Notes & Limitations
* **Software workaround only:** This won't fix a physically damaged digitizer, and it only runs while KOReader is open (it won't stop ghost touches on the stock Kindle home screen).
* **Tested on:** Kindle Basic 11th Gen (2022), Firmware 5.19.2.0.1, KOReader `v2026.07.1`. It should theoretically work on other touchscreen devices running KOReader (Kobo, PocketBook, other Kindles), though I haven't tested them yet.
* **Tip for `v2026.07.1` users:** If you want all your books in a single flat list without navigating author folders, you can set `["home_dir"]` to your books folder and `["show_flat_view"] = true` in `settings.reader.lua`.

Feedback, bug reports, and PRs are very welcome, especially if you test it on other e-readers or KOReader versions!
