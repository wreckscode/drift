# Dock

Reference for `parts/dock/` and `surfaces/dock/`.

A dock of pinned and running apps on each monitor (`drift-dock.service`, `qs -c dock`, optional).

## Settings

It has no key of its own.

The menu (`DockMenu.qml`) lists the app's own desktop-entry actions; closing is always the last row and shows only while the app has windows.

**Hiding** (`show.js`): `hideMode` is smart, always or never. Smart hides while a window overlaps the dock, so it asks Hyprland for window geometry only after an event that can change it, and polls every 750 ms only while a floating window is on the workspace (`watch.js`). An app that wants attention brings the dock up and keeps a mark on its icon, unless Attention is "Only mark the icon"; not over a fullscreen window. The launcher brings it up over fullscreen games too. Each time it comes up or goes on a monitor it tells the bottom popups (`driftosd:` and `driftnotifications:dock-up-` / `dock-down-<monitor>`, again on `driftdock:report`), whose `DockRoom.qml` turns that into the room it takes (`geometry.js` `room`).

**No style**: the surface styles went; the focused app shows by its indicator alone.

**Settings** (what the page's rows leave out):

- `hideMode`: `smart` (default) hides the dock only while a window covers it, `always` until the pointer reaches the bottom edge, `never` keeps it visible except in fullscreen; anything else counts as `never`, as on the bar.
- `showAfterMs` / `hideAfterMs`: how long the pointer rests on the bottom edge before it comes up (0, 250, 500) and how long it is gone before it goes (400, 800, 1500), the bar's choices.
- `attention` (Advanced): `show` (default) brings the dock up when an app wants attention and keeps it until that app had the focus; `mark` leaves it hidden, and the icon carries the mark when the dock next comes up.
- `windowScope`: `monitor` (default) shows the apps with windows on any workspace of this monitor, `workspace` only those on the visible one.
- `iconSize` (128 px): on a screen too narrow for every app the dock makes its icons smaller.
- `outlineWidth`: the edge around the focused app's icon; with `outlineScope` `running` the other running apps get half of it. The focused app's edge is always the wider one.
- `groupWindows`: on (default), an app has one icon for all its windows; off, one icon per window, side by side, and with several windows the name on hover is the window's title. Click, middle click and menu then act on that window alone. The first window keeps the app's own key (so a pin turns into it in place), the others get `<app>\n<address>` (`watch.js` `splitWindows`).
- `countBadge`: a number on the icon of an app with 2 or more windows.

## Files and units

**Files:** pins are in `~/.local/state/drift/dock/pins.json` (not in `settings.json`), changed from the dock's right-click menu, and put in order (or unpinned) on the settings page's "Pinned apps" list, which writes the same file.

**Signals** ([PARTS.md](../../docs/PARTS.md#signals-between-parts)): it listens on `driftdock:launcher-open-<monitor>`, `launcher-closing` and `launcher-release`, which hold the dock above the launcher's darkening; a click on it while the launcher is open sends `driftlauncher:close` first and runs the click once the launcher let go of the keyboard.

Over the search that click never reaches the dock (the search holds the keyboard, and Hyprland hands it every press): the search sends `driftdock:launcher-click`, and the dock reads the pointer's position and activates the app there. A right click over the search opens no menu.

IPC `qs -c dock ipc call dock hold|release|reload`: the launcher and the dock's settings page hold it up, holds expire. A workspace that just went empty holds the reveal for Landing.

**Unit:** `bo_reuse=0` and the 512 px atlas, plus a `memory-thp.conf` drop-in; see the dock paragraph in [MEMORY.md](../../docs/MEMORY.md).

## Programs

Apps start through `Launch.app`, so each gets its own scope and survives a dock restart ([GOTCHAS.md](../../docs/GOTCHAS.md#gotchas)).

## Tests

**Tests**: `dockmenu` (the menu with a stand-in dock). `tests/unit/dock.test.mjs` covers `outputs.js` (Show on).

## Decisions

`Dock.qml` builds two surfaces per screen instead of one with an input mask, because this Quickshell build never applies a mask change after the first one and a hidden dock could not be woken. While hidden, the windows shrink to 1×1.

Icons come from a plain `Image` capped in size, since `IconImage` crashed the dock at large magnification.
