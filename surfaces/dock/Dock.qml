import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import "kit/motion"
import "kit/qs"
import "kit/qs/hypr.js" as Hypr
import "kit/qs/plain.js" as Plain
import "parts/dock/geometry.js" as Geo
import "watch.js" as Watch
import "show.js" as Show

// Two surfaces per screen instead of one with an input mask: this Quickshell build
// never applies a mask change after the first one, so a hidden dock could not be woken.
Scope {
    id: dock

    required property var modelData
    readonly property var screen: modelData

    // The setting, or smaller so the whole row fits the screen (parts/dock/geometry.js).
    readonly property int iconSize: Geo.fitIconSize(Config.conf.iconSize, apps.count, screen?.width ?? 0, Config.magnification)
    readonly property int itemSpacing: Geo.itemSpacing(iconSize)
    readonly property real maxIcon: iconSize * Config.magnification
    readonly property int indicatorHeight: Geo.indicatorHeight
    readonly property int tooltipHeight: Geo.tooltipHeight
    readonly property int winHeight: Geo.winHeight(iconSize, Config.magnification, Config.bottomGap)
    readonly property real iconBottom: winHeight - Config.bottomGap - indicatorHeight
    readonly property real baseItem: iconSize + itemSpacing
    readonly property real baseWidth: Math.max(apps.count, 1) * baseItem
    // Room for the row to grow sideways while magnified.
    readonly property int winWidth: Geo.winWidth(apps.count, iconSize, Config.magnification)

    // Monitor id and active workspace from Hyprland's JSON (HyprQuery, no process), never from
    // Quickshell's monitor objects: their ids can be -1 (kit/qs/hypr.js).
    property int monitorId: -1
    // Workspace id from the window's own IPC data; Quickshell's workspace objects are incomplete too.
    function wsOf(t) {
        return Plain.copy(t, "lastIpcObject")?.workspace?.id ?? -1;
    }
    property int activeWsId: -1
    HyprQuery {
        id: monProc
        onDone: r => {
            const m = Watch.monitorState(r?.monitors, dock.screen?.name);
            if (m) {
                dock.monitorId = m.id;
                dock.activeWsId = m.activeWsId;
            }
        }
    }
    Timer {
        id: monTimer
        interval: 60
        onTriggered: monProc.run()
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (Watch.changesMonitor(event.name) && !monTimer.running && !monProc.running)
                monTimer.start();
        }
    }

    // Grouped by the monitor Hyprland reports, so a window never shows on the wrong dock.
    readonly property var windows: Hyprland.toplevels.values.filter(t => {
        const c = Plain.copy(t, "lastIpcObject");
        return Hypr.isRealWindow(c ?? {}) && Watch.onDock(c, dock.monitorId, dock.activeWsId, Config.conf.windowScope);
    })

    readonly property var appWindows: {
        DesktopEntries.applications.values.length;
        const g = {};
        for (const t of windows) {
            const k = keyOf(t);
            if (!g[k])
                g[k] = [];
            g[k].push(t);
        }
        return g;
    }
    // An icon's windows by its key: all of the app's, or one each (setting `groupWindows`).
    readonly property var groups: Config.conf.groupWindows ? appWindows : Watch.splitWindows(appWindows)
    onGroupsChanged: sync()
    Component.onCompleted: {
        sync();
        monProc.run();
        announce(shown);
    }
    Component.onDestruction: announce(false)
    Connections {
        target: DockState
        function onPinnedChanged() {
            dock.sync();
        }
    }
    Connections {
        target: Config
        function onTriggerWidthChanged() {
            dock.previewZone();
        }
        function onTriggerHeightChanged() {
            dock.previewZone();
        }
    }

    // Shows the reveal zone as a white bar while its size is being changed in the settings.
    property bool zonePreview: false
    property bool settled: false
    function previewZone() {
        if (!settled)
            return;
        zonePreview = true;
        previewTimer.restart();
    }
    Timer {
        id: previewTimer
        interval: 2500
        onTriggered: dock.zonePreview = false
    }
    // Ignore the jump from defaults to the saved values while settings load at startup.
    Timer {
        running: true
        interval: 2000
        onTriggered: dock.settled = true
    }

    // Hyprland fullscreen modes: 1 = maximized (dock still allowed), 2 = fullscreen, 3 = both.
    readonly property bool fullscreenHere: windows.some(t => wsOf(t) === activeWsId && (Plain.copy(t, "lastIpcObject")?.fullscreen ?? 0) >= 2)
    // shell.qml polls window geometry only while this is true for some dock.
    readonly property bool followsGeometry: Config.hideMode === "smart" && Hypr.floatingOn(windows.map(t => Plain.copy(t, "lastIpcObject")), [activeWsId])
    readonly property bool overlapped: {
        // The screen object is briefly null while a monitor power-cycles (Super+F5 / Ctrl+F6).
        if (!screen)
            return false;
        const zh = iconSize + indicatorHeight + Config.bottomGap;
        const zx = screen.x + (screen.width - baseWidth) / 2;
        const zy = screen.y + screen.height - zh;
        return windows.some(t => wsOf(t) === activeWsId && Hypr.overlaps(Plain.copy(t, "lastIpcObject"), zx, zy, baseWidth, zh));
    }
    property bool held: false
    // App key whose right-click menu is open, "" when closed.
    property string menuKey: ""
    property real menuCenter: 0
    // Held up from outside (launcher open, settings page open), see DockState.hold().
    readonly property bool externalHeld: DockState.shownBy(screen?.name ?? "")
    // While the launcher is open the dock sits above its darkening, so it stays bright and clickable.
    readonly property bool overLauncher: DockState.heldOn(screen?.name ?? "", "launcher")
    // Under a fullscreen window Hyprland doesn't draw the Top layer, so the hidden dock gets no
    // frame callbacks and Qt never commits the switch to Overlay: the dock stayed down over a
    // fullscreen game. A fresh surface needs no callback, so remap it there.
    property bool remapping: false
    onOverLauncherChanged: {
        if (!fullscreenHere)
            return;
        remapping = true;
        Qt.callLater(() => dock.remapping = false);
    }
    // A workspace that just went empty gets Landing a moment later, which holds the dock: until
    // then the smart reveal waits, so dock and Landing rise together (the dock was up ~400 ms
    // early). The timer covers a Landing that doesn't come (suppressed, other cause).
    readonly property bool emptyHere: activeWsId > 0 && !windows.some(t => wsOf(t) === activeWsId)
    property bool awaitingLanding: false
    onEmptyHereChanged: {
        awaitingLanding = emptyHere && Config.landingConf.showOnEmpty && !overLauncher;
        if (awaitingLanding)
            landingWait.restart();
    }
    Timer {
        id: landingWait
        interval: 1000
        onTriggered: dock.awaitingLanding = false
    }
    // An app here wants attention (a window marked urgent, or one since then not focused): the dock
    // comes up until it had the focus, also when hidden (unless drift · Dock "Attention" is "Only
    // mark the icon"), but not over a fullscreen window. Hyprland's urgent flag alone lasts a
    // moment (a terminal's bell: under a second in a nested Hyprland), and comes for a moment with
    // a window brought up from the dock: DockItem lets it settle and then sets `attention`.
    readonly property bool urgentHere: Object.keys(attention).length > 0
    // Apps whose window asked for attention and has not had the focus since: key → true. Their
    // icon keeps a mark (DockItem) after the bounce and after the window stops being urgent.
    property var attention: ({})
    function setAttention(key, on) {
        if (!!attention[key] === on)
            return;
        const a = Object.assign({}, attention);
        if (on)
            a[key] = true;
        else
            delete a[key];
        attention = a;
    }
    readonly property bool shown: Show.shown({
        fullscreenHere: fullscreenHere,
        overLauncher: overLauncher,
        count: apps.count,
        held: held,
        externalHeld: externalHeld,
        menuOpen: menuKey !== "",
        urgentHere: urgentHere,
        attention: Config.conf.attention,
        hideMode: Config.hideMode,
        overlapped: overlapped,
        awaitingLanding: awaitingLanding
    })
    readonly property bool active: shown || appear.present

    readonly property bool magnifying: shown && hover.hovered

    // Hyprland sends frame callbacks only when it repaints a monitor. On a static screen (empty
    // workspace) Qt's animations stalled until the next pointer event: hovering didn't zoom,
    // leaving did (seen in a 60 fps recording). While the dock is hovered or settling, a 1 px dot changes
    // every frame so the monitor keeps repainting; it stops once nothing animates.
    readonly property bool animating: hover.hovered || settleTimer.running || appear.running
    onShownChanged: {
        settleTimer.restart();
        announce(shown);
    }
    // Tells the bottom popups whether the dock takes room on this monitor (parts/dock/DockRoom.qml).
    function announce(up) {
        const name = screen?.name;
        if (!name)
            return;
        for (const a of Geo.roomListeners)
            Hyprland.dispatch(`hl.dsp.global("${a}:dock-${up ? "up" : "down"}-${name}")`);
    }
    // An icon joining/leaving or bouncing: keep frames coming while it moves (on a static
    // screen the join animation ran unseen and the first visible frame was already the overshoot).
    function kick() {
        settleTimer.restart();
    }
    onMagnifyingChanged: settleTimer.restart()
    Timer {
        id: settleTimer
        interval: 800
    }
    readonly property real pointerX: hover.point.position.x

    // A click the open search took at a global point (the search holds the keyboard, so
    // Hyprland hands it the dock's presses too): the app under it acts as on its own click, after
    // the search has gone (DockItem.activate goes through DockState.afterLauncher).
    function clickAt(gx, gy) {
        if (!active)
            return;
        const lx = gx - screen.x - (screen.width - dockWin.width) / 2;
        const ly = gy - screen.y - (screen.height - dockWin.height);
        if (lx < 0 || ly < 0 || lx >= dockWin.width || ly >= dockWin.height)
            return;
        const item = row.childAt(lx - slider.x - row.x, ly - slider.y);
        if (item && item.activate !== undefined && !item.leaving)
            item.activate();
    }

    function openMenu(key, centerX) {
        menuCenter = centerX;
        menuKey = key;
    }

    function togglePin(key) {
        const p = DockState.pinned.slice();
        const i = p.indexOf(key);
        if (i >= 0)
            p.splice(i, 1);
        else
            p.push(key);
        DockState.setPinned(p);
    }

    // The pointer on the edge: up at once, or once it rested there `showAfterMs`.
    function edgeTouched() {
        if (held || Config.showAfterMs <= 0)
            reveal();
        else if (!showTimer.running)
            showTimer.restart();
    }
    Timer {
        id: showTimer
        interval: Config.showAfterMs
        onTriggered: dock.reveal()
    }

    // The pointer gone from the dock: down once `hideAfterMs` passed without it coming back.
    function pointerLeft() {
        if (!held && menuKey === "")
            return;
        releaseTimer.interval = Config.hideAfterMs;
        releaseTimer.restart();
    }

    function reveal() {
        held = true;
        if (!hover.hovered) {
            releaseTimer.interval = 1500;
            releaseTimer.restart();
        }
    }

    function keyOf(t) {
        const c = Plain.copy(t, "lastIpcObject");
        const id = t.wayland?.appId || c?.class || "unknown";
        const e = AppLookup.resolveEntry(id, t.title, c?.pid);
        return e ? e.id : id;
    }

    function magnifyAt(i) {
        if (!magnifying)
            return 1;
        const center = (winWidth - baseWidth) / 2 + (i + 0.5) * baseItem;
        const d = pointerX - center;
        const sigma = iconSize * 1.1;
        return 1 + (Config.magnification - 1) * Math.exp(-(d * d) / (2 * sigma * sigma));
    }

    // Pinned apps first, then the running ones (kit/qs KeyedModel: an icon that goes leaves
    // its place animated, DockItem calls removeKey when it is gone).
    function sync() {
        apps.source = Watch.iconKeys(DockState.pinned, groups);
    }

    function removeKey(k) {
        apps.done(k);
        if (apps.indexOfKey(k) === -1)
            setAttention(k, false);
    }

    KeyedModel {
        id: apps
    }

    // Lets go of a reveal if the pointer never reaches the dock, or after it leaves.
    Timer {
        id: releaseTimer
        onTriggered: {
            dock.held = false;
            dock.menuKey = "";
        }
    }

    // Stays mapped while the dock is up (shrunk to 1 px): unmapping it under the pointer
    // left Qt thinking the pointer was still inside, so the next visit never registered.
    // window-exempt: the dock's 1 px trigger strip, mapped while the dock runs
    PanelWindow {
        id: trigger
        screen: dock.screen
        visible: dock.zonePreview || (!dock.fullscreenHere && apps.count > 0 && Config.hideMode !== "never")
        anchors.bottom: true
        implicitWidth: dock.active && !dock.zonePreview ? 1 : Math.round(Math.max((dock.screen?.width ?? 0) * Config.triggerWidth, dock.baseWidth))
        // Tiled windows end 12 px above the edge (gaps); 20 px reaches 8 px into them.
        implicitHeight: dock.active && !dock.zonePreview ? 1 : Config.triggerHeight
        color: dock.zonePreview ? Colours.outline : "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "drift-dock-trigger"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        // Any motion counts, not only the enter event.
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
            onEntered: dock.edgeTouched()
            onPositionChanged: dock.edgeTouched()
            onExited: showTimer.stop()
        }
    }

    // window-exempt: the dock's panel, always mapped and only resized; it never opens or closes
    PanelWindow {
        id: dockWin
        screen: dock.screen
        // Stays mapped and only resizes: re-creating the surface per reveal lagged and got Hyprland's own layer animation on top.
        // Exception: the one remap when the launcher brings it up over a fullscreen window.
        visible: !dock.remapping
        anchors.bottom: true
        implicitWidth: dock.active ? dock.winWidth : 1
        implicitHeight: dock.active ? dock.winHeight + menu.extraHeight : 1
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: dock.overLauncher ? WlrLayer.Overlay : WlrLayer.Top
        WlrLayershell.namespace: "drift-dock"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        // Whole window, so the pointer counts as "on the dock" over the menu too.
        Item {
            anchors.fill: parent

            HoverHandler {
                id: hover
                onHoveredChanged: {
                    if (hovered) {
                        releaseTimer.stop();
                    } else {
                        dock.pointerLeft();
                    }
                }
            }

            // Keeps the monitor repainting while the dock animates (motion/KeepAlive.qml).
            KeepAlive {
                running: dock.animating
            }

            // Drift motion (style/speed from the Appearance page), same engine as the
            // launcher, so both rise and sink together.
            Appear {
                id: appear
                shown: dock.shown
                cfg: Config.motion
            }

            Item {
                id: slider
                width: dock.winWidth
                height: dock.winHeight
                // size-exempt: how far below the screen the dock waits, past its shadow
                property real offset: appear.travel * (dock.iconSize + dock.indicatorHeight + Config.bottomGap + 40)
                y: dockWin.height - dock.winHeight + offset
                opacity: appear.o

                Item {
                    anchors.fill: parent
                    // Off while hidden: the layer keeps a dock-sized texture even when the window is 1x1.
                    layer.enabled: dock.active && (Config.shadow || appear.blur > 0.001)
                    layer.effect: DriftShadow { driver: appear }

                    Row {
                        id: row
                        x: (parent.width - width) / 2
                        height: parent.height
                        Repeater {
                            model: apps
                            DockItem {
                                host: dock
                            }
                        }
                    }
                }
            }

            DockMenu {
                id: menu
                host: dock
            }
        }
    }
}
