.pragma library
// What the dock asks Hyprland for, and when. Every request makes Hyprland serialise every
// window, so the dock asks only when the answer can change what it shows.

// Events after which a dock's monitor id or active workspace can be different.
// Others (titles, focus, open/close) cannot change them and asked Hyprland for nothing new.
const MONITOR_EVENTS = ["workspace", "focusedmon", "moveworkspace", "monitoradded", "monitorremoved", "activespecial", "configreloaded"];

function changesMonitor(name) {
    return MONITOR_EVENTS.some(n => String(name).startsWith(n));
}

// This dock's monitor id and active workspace id from Hyprland's monitor list (HyprQuery's
// JSON), or null when the monitor is not in it. Never from Quickshell's monitor and workspace
// objects: their ids can be -1 (kit/qs/hypr.js), and then no window matches.
function monitorState(monitors, name) {
    const m = (monitors ?? []).find(m => m.name === name);
    return m ? { id: m.id, activeWsId: m.activeWorkspace?.id ?? -1 } : null;
}

// Whether a window (its JSON, lastIpcObject) belongs on the dock of monitor `monitorId`: on
// that monitor and, unless `scope` is "monitor", on its active workspace.
function onDock(o, monitorId, activeWsId, scope) {
    return (o?.monitor ?? -2) === monitorId && (scope === "monitor" || (o?.workspace?.id ?? -1) === activeWsId);
}

// "Group windows by app" off: one icon per window. The app's first window keeps the app's key, so
// a pinned icon turns into it in place; the others get a key of their own, `<app>\n<address>`.
function splitWindows(groups) {
    const out = {};
    for (const app of Object.keys(groups))
        groups[app].forEach((w, i) => out[i === 0 ? app : app + "\n" + w.address] = [w]);
    return out;
}

function appOf(key) {
    return String(key).split("\n")[0];
}

// The icons in order: the pins, then the other running apps, an app's windows side by side.
function iconKeys(pinned, groups) {
    const keys = Object.keys(groups);
    const apps = pinned.concat(keys.filter(k => appOf(k) === k && !pinned.includes(k)));
    return [].concat(...apps.map(app => [app].concat(keys.filter(k => k !== app && appOf(k) === app))));
}
