// Unit tests for the dock: which screens it shows on for "Show on" (shell.qml filters Quickshell's
// screens by kit/qs ShowOn's names, monitors.js `showOn`), and its own logic.
// Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const lib = path => readFileSync(new URL(path, import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "").replace(/^\.import .*$/gm, "");
const mctx = {};
vm.runInNewContext(lib("../../kit/qs/monitors.js") + "\nthis.M = { showOn };", mctx);
const ctx = { O: { screens: (value, scr, mons, focused) => scr.filter(s => mctx.M.showOn(value, mons, focused).includes(s.name)) } };
const wctx = {};
vm.runInNewContext(lib("../../surfaces/dock/watch.js") + "\nthis.W = { changesMonitor, monitorState, onDock, splitWindows, appOf, iconKeys };", wctx);
const sctx = {};
vm.runInNewContext(lib("../../surfaces/dock/show.js") + "\nthis.S = { shown };", sctx);
const gctx = {};
vm.runInNewContext(lib("../../parts/dock/geometry.js") + "\nthis.G = { itemSpacing, winHeight, room, roomListeners, winWidth, fitIconSize, screenMargin, bottomGap, triggerWidth, triggerHeight, outlineRim, runningRim, iconSource, maxIconSize };", gctx);

// Quickshell's screens (no serial) and Hyprland's list: the laptop panel and two desk monitors.
const screens = [{ name: "eDP-1" }, { name: "DP-6" }, { name: "DP-10" }];
const monitors = [
    { name: "eDP-1", description: "SMP 0x0001", model: "0x0001", x: 0, y: 0, focused: false },
    { name: "DP-6", description: "Larkin Group Limited L27q-35 EXMPL001", model: "L27q-35", x: 1920, y: 0, focused: true },
    { name: "DP-10", description: "Zenit ZEN PZ270Q 0x1", model: "ZEN PZ270Q", x: 4480, y: 0, focused: false }
];
const on = (value, mons = monitors, focused = "DP-6", scr = screens) => Array.from(ctx.O.screens(value, scr, mons, focused), s => s.name);

test("all: a dock on every connected screen (the default)", () => {
    assert.deepEqual(on("all"), ["eDP-1", "DP-6", "DP-10"]);
});

test("focused: only the focused monitor, and it moves with the focus", () => {
    assert.deepEqual(on("focused"), ["DP-6"]);
    assert.deepEqual(on("focused", monitors, "DP-10"), ["DP-10"]);
});

test("these: only the chosen outputs, by description, also when the connector is renamed", () => {
    assert.deepEqual(on(["Larkin Group Limited L27q-35 EXMPL001"]), ["DP-6"]);
    assert.deepEqual(on(["Zenit ZEN PZ270Q 0x1", "SMP 0x0001"]), ["eDP-1", "DP-10"]);
    const renamed = monitors.map(m => m.name === "DP-6" ? { ...m, name: "DP-8" } : m);
    assert.deepEqual(on(["Larkin Group Limited L27q-35 EXMPL001"], renamed, "DP-8", [{ name: "eDP-1" }, { name: "DP-8" }, { name: "DP-10" }]), ["DP-8"]);
});

test("these: a monitor that is gone falls back to the focused one", () => {
    assert.deepEqual(on(["Gone Monitor 0x9"]), ["DP-6"]);
});

test("monitors that come and go: the docks follow", () => {
    assert.deepEqual(on("all", monitors.slice(0, 2), "DP-6", screens.slice(0, 2)), ["eDP-1", "DP-6"]);
    assert.deepEqual(on("all", monitors.slice(0, 1), "eDP-1", screens.slice(0, 1)), ["eDP-1"]);
});

test("the removed options are fixed at their old defaults", () => {
    const G = gctx.G;
    assert.equal(G.itemSpacing(128), 14);
    assert.equal(G.bottomGap, 10);
    assert.equal(G.triggerWidth, 0.45);
    assert.equal(G.triggerHeight, 20);
    assert.equal(G.winHeight(128, 1.4), Math.ceil(128 * 1.4 + 14 + 56 + 10 + 8));
});

test("monitor query: only after events that can move a dock's monitor or workspace", () => {
    const W = wctx.W;
    for (const e of ["workspace", "workspacev2", "focusedmon", "focusedmonv2", "moveworkspacev2", "monitoradded", "monitorremovedv2", "activespecial", "configreloaded"])
        assert.equal(W.changesMonitor(e), true, e);
    for (const e of ["windowtitle", "windowtitlev2", "activewindow", "activewindowv2", "openwindow", "closewindow", "movewindowv2", "changefloatingmode", "fullscreen", "urgent"])
        assert.equal(W.changesMonitor(e), false, e);
});

// Renamed workspaces: ids 21, 121, 221 with names; the dock takes both
// ids from Hyprland's JSON, so it finds its windows whatever Quickshell's workspace ids say.
test("monitor state and windows: ids from Hyprland's JSON, renamed workspaces", () => {
    const W = wctx.W;
    const monitors = [
        { id: 1, name: "DP-4", focused: true, activeWorkspace: { id: 21, name: "chat" } },
        { id: 3, name: "DP-9", activeWorkspace: { id: 121, name: "web" } },
    ];
    assert.deepEqual({ ...W.monitorState(monitors, "DP-9") }, { id: 3, activeWsId: 121 });
    assert.equal(W.monitorState(monitors, "DP-6"), null, "a monitor not in the list");
    assert.equal(W.monitorState(null, "DP-4"), null);
    assert.deepEqual({ ...W.monitorState([{ id: 0, name: "eDP-1" }], "eDP-1") }, { id: 0, activeWsId: -1 });

    const chat = { monitor: 1, workspace: { id: 21, name: "chat" } };
    const ide = { monitor: 3, workspace: { id: 122, name: "ide" } };
    const web = { monitor: 3, workspace: { id: 121, name: "web" } };
    assert.equal(W.onDock(chat, 1, 21, "workspace"), true);
    assert.equal(W.onDock(web, 3, 121, "workspace"), true);
    assert.equal(W.onDock(ide, 3, 121, "workspace"), false, "another workspace on the same monitor");
    assert.equal(W.onDock(ide, 3, 121, "monitor"), true, "scope monitor: every workspace on it");
    assert.equal(W.onDock(chat, 3, 121, "monitor"), false, "never a window of another monitor");
    assert.equal(W.onDock(undefined, 0, -1, "monitor"), false, "a window without JSON yet");
});

test("outline width: each step of the setting, normal is today's 3% of the icon", () => {
    assert.equal(gctx.G.outlineRim(128, "normal"), 128 * 0.03);
    assert.ok(gctx.G.outlineRim(128, "thin") < gctx.G.outlineRim(128, "normal"));
    assert.ok(gctx.G.outlineRim(128, "normal") < gctx.G.outlineRim(128, "thick"));
    assert.equal(gctx.G.outlineRim(100, "thin"), 1.5);
    assert.equal(gctx.G.outlineRim(100, "thick"), 5);
    assert.equal(gctx.G.outlineRim(128, "bogus"), gctx.G.outlineRim(128, "normal"));
});

test("the icons shrink so the dock fits the screen less a margin", () => {
    const G = gctx.G;
    // Few apps: the setting stands.
    assert.equal(G.fitIconSize(128, 5, 1440, 1.4), 128);
    // 20 apps on a 1440 px screen at the defaults: smaller icons, the window inside the screen.
    const s = G.fitIconSize(128, 20, 1440, 1.4);
    assert.ok(s < 128 && s >= 24, s);
    assert.ok(G.winWidth(20, s, 1.4) <= 1440 - 2 * G.screenMargin, G.winWidth(20, s, 1.4));
    // As large as fits: one step bigger would not.
    assert.ok(G.winWidth(20, s + 1, 1.4) > 1440 - 2 * G.screenMargin);
    // The window was wider than the screen at the setting.
    assert.ok(G.winWidth(20, 128, 1.4) > 1440);
    // No screen width known yet: the setting.
    assert.equal(G.fitIconSize(128, 20, 0, 1.4), 128);
});

test("outline: a running app gets half the focused app's edge", () => {
    const G = gctx.G;
    assert.equal(G.runningRim(128, "normal"), G.outlineRim(128, "normal") / 2);
});

// Dock.qml `shown`: what brings the dock up, and drift · Dock "Attention".
test("dock up: an app that wants attention brings it up unless the setting only marks the icon", () => {
    const base = { fullscreenHere: false, overLauncher: false, count: 3, held: false, externalHeld: false, menuOpen: false, urgentHere: false, attention: "show", hideMode: "always", overlapped: false, awaitingLanding: false };
    const up = o => sctx.S.shown(Object.assign({}, base, o));
    assert.equal(up({}), false, "auto-hide, nothing holds it: hidden");
    assert.equal(up({ urgentHere: true }), true, "attention: show (default) brings it up");
    assert.equal(up({ urgentHere: true, attention: "mark" }), false, "only mark: stays hidden");
    assert.equal(up({ urgentHere: true, attention: "mark", held: true }), true, "only mark: the pointer at the edge still brings it up (the mark shows then)");
    assert.equal(up({ urgentHere: true, fullscreenHere: true }), false, "never over a fullscreen window");
    assert.equal(up({ urgentHere: true, fullscreenHere: true, overLauncher: true }), true, "the launcher over fullscreen brings it up");
    assert.equal(up({ hideMode: "smart" }), true, "smart, nothing covers it: up");
    assert.equal(up({ hideMode: "smart", overlapped: true }), false, "smart, a window covers it: hidden");
    assert.equal(up({ hideMode: "smart", overlapped: true, urgentHere: true }), true, "smart, covered, attention: up");
    assert.equal(up({ hideMode: "smart", awaitingLanding: true }), false, "Landing about to come up: hidden");
    assert.equal(up({ hideMode: "never" }), true, "never hides");
    assert.equal(up({ hideMode: "never", count: 0 }), false, "no apps: nothing to show");
    assert.equal(up({ menuOpen: true }), true, "its menu keeps it up");
});

// The dock crashed in QIcon::pixmap from about 180 px. The size is capped at the slider's end,
// and the icon picture asked for stays at most 256 px, however large the magnified icon is drawn.
test("large icon sizes: setting capped, icon picture capped", () => {
    const { G } = gctx;
    assert.equal(G.fitIconSize(192, 5, 0, 2), G.maxIconSize);
    assert.equal(G.fitIconSize(192, 5, 3840, 2), G.maxIconSize);
    assert.equal(G.fitIconSize(128, 5, 0, 2), 128);
    assert.equal(G.iconSource(320), 256);
    assert.equal(G.iconSource(100.4), 101);
    // The slider's range: parts/dock/part.json `settings`.
    const part = JSON.parse(readFileSync(new URL("../../parts/dock/part.json", import.meta.url), "utf8"));
    assert.equal(part.settings.iconSize.max, G.maxIconSize);
});

// The room the shown dock takes at the bottom, for the OSD and the notifications: an
// unmagnified icon, its indicator and the gap to the edge, with the same cap as the icon size.
test("room at the bottom: icon, indicator and gap; told to the bottom popups", () => {
    const { G } = gctx;
    assert.equal(G.room(128), 128 + 14 + 10);
    assert.equal(G.room(500), G.maxIconSize + 14 + 10);
    assert.deepEqual(Array.from(G.roomListeners), ["driftosd", "driftnotifications"]);
    for (const [part, appid] of [["osd", "driftosd"], ["notifications", "driftnotifications"]]) {
        const shortcuts = JSON.parse(readFileSync(new URL(`../../parts/${part}/part.json`, import.meta.url), "utf8")).shortcuts;
        assert.ok(shortcuts.includes(`${appid}:dock-up-`) && shortcuts.includes(`${appid}:dock-down-`), part);
    }
});

test("windows not grouped: an icon each, next to each other, the first in the app's own place", () => {
    const W = wctx.W;
    const a1 = { address: "a1" }, a2 = { address: "a2" }, b1 = { address: "b1" }, b2 = { address: "b2" };
    const grouped = { web: [a1], term: [b1, b2], };
    grouped.web.push(a2);
    const split = W.splitWindows(grouped);
    assert.deepEqual(Object.keys(split), ["web", "web\na2", "term", "term\nb2"]);
    assert.equal(split["term\nb2"][0], b2);
    assert.deepEqual(Array.from(W.iconKeys(["mail", "term"], split)), ["mail", "term", "term\nb2", "web", "web\na2"]);
    assert.deepEqual(Array.from(W.iconKeys(["mail", "term"], grouped)), ["mail", "term", "web"], "grouped: one each");
    assert.equal(W.appOf("term\nb2"), "term");
});
