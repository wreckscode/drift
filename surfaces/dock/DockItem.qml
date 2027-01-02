import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets
import "kit/motion"
import "kit/qs"
import "kit/launch"
import "kit/motion/motion.js" as M
import "kit/qs/plain.js" as Plain
import "parts/dock/geometry.js" as Geo
import "watch.js" as Watch

Item {
    id: cell

    required property var host
    required property int index
    required property string key
    required property bool leaving

    // Re-evaluated when the entry list (re)loads; at startup it can still be empty.
    readonly property string app: Watch.appOf(key)
    readonly property var entry: AppLookup.entry(app)
    readonly property var liveWins: host.groups[key] ?? []
    // The windows it showed stay while it leaves (dots, line, badge go with the icon).
    readonly property Held heldWins: Held {
        value: cell.liveWins
        when: !cell.leaving
    }
    readonly property var wins: heldWins.kept ?? []
    readonly property Held heldFocus: Held {
        value: cell.liveWins.includes(ActiveWindow.toplevel)
        when: !cell.leaving
    }
    readonly property bool focused: heldFocus.kept === true
    readonly property bool urgent: wins.some(w => w.urgent)

    property real s: host.magnifyAt(index)
    Behavior on s {
        // Follows the pointer, so it smooths instead of playing a curve; speed setting applies.
        // "Reduce motion": the zoom follows the pointer without the smoothing.
        enabled: !M.reduced(Config.motion)
        SmoothedAnimation {
            velocity: 3.5 * M.speed(Config.motion)
        }
    }

    // An app joining or leaving the dock: Drift motion. Width never overshoots (the
    // neighbours would jiggle); the icon itself scales and fades with the style.
    // After Appear has completed, or it would land at "shown" without animating.
    property bool ready: false
    Component.onCompleted: Qt.callLater(() => cell.ready = true)
    Appear {
        id: appear
        shown: cell.ready && !cell.leaving
        cfg: Config.motion
        unit: cell.host.iconSize / 128
        onRunningChanged: if (running)
            cell.host.kick()
        onSettled: shown => {
            cell.host.kick();
            if (!shown && cell.leaving)
                cell.host.removeKey(cell.key);
        }
    }
    readonly property real presence: Math.max(0, Math.min(1, appear.room))

    // Asked for attention and not focused since: the mark stays until a window of it has the focus.
    readonly property bool wantsAttention: !!host.attention[key]
    // Hyprland flags a window urgent for a moment when it is brought up (a click on its icon here)
    // before the focus arrives: the flag settles first. Still not focused then, it counts,
    // also when the flag is gone by then (a terminal's bell lasts under a second).
    onUrgentChanged: if (urgent)
        urgentSettle.restart()
    Timer {
        id: urgentSettle
        interval: 300
        onTriggered: {
            if (cell.focused)
                return;
            console.info("dock: attention:", cell.key);
            cell.host.kick();
            bounce.bounce();
            cell.host.setAttention(cell.key, true);
        }
    }
    onFocusedChanged: if (focused)
        host.setAttention(key, false)

    width: Math.max(0, (host.iconSize * s + host.itemSpacing) * presence)
    height: parent.height

    function openMenu() {
        host.openMenu(key, mapToItem(null, width / 2, 0).x);
    }

    function mostRecent() {
        return liveWins.slice().sort((a, b) => (Plain.copy(a, "lastIpcObject")?.focusHistoryID ?? 999) - (Plain.copy(b, "lastIpcObject")?.focusHistoryID ?? 999))[0];
    }

    // Asks every window to close; one without a Wayland handle (not mapped through the toplevel
    // protocol) is closed by Hyprland instead.
    function closeAll() {
        for (const w of liveWins) {
            if (w.wayland)
                w.wayland.close();
            else
                Hyprland.dispatch(`hl.dsp.window.close({ window = "address:0x${AppLookup.bare(w.address)}" })`);
        }
    }

    function launch() {
        if (!entry)
            return;
        // A start that fails in its first second stops the bounce (Launch notifies).
        Launch.app(entry, "", () => bounce.settle());
        host.kick();
        bounce.bounce();
    }

    function activate() {
        DockState.afterLauncher(activateNow);
    }

    // The live windows, not the held ones: a click on an app on its way out starts it again.
    function activateNow() {
        if (liveWins.length === 0) {
            launch();
            return;
        }
        if (liveWins.includes(ActiveWindow.toplevel) && liveWins.length > 1) {
            const byAddr = liveWins.slice().sort((a, b) => a.address < b.address ? -1 : 1);
            const i = byAddr.indexOf(ActiveWindow.toplevel);
            byAddr[(i + 1) % byAddr.length].wayland?.activate();
        } else {
            mostRecent().wayland?.activate();
        }
    }

    HoverHandler {
        id: itemHover
        cursorShape: Qt.PointingHandCursor
    }

    TapHandler {
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onTapped: (eventPoint, button) => {
            if (button === Qt.LeftButton)
                cell.activate();
            else
                cell.openMenu();
        }
        // A long press (a touchscreen has no right button) opens the menu like the right click.
        onLongPressed: cell.openMenu()
    }

    // A middle click closes the app, all its windows, like "Close all N windows" in the menu. Its own
    // handler: one that also takes the middle button never got it.
    TapHandler {
        acceptedButtons: Qt.MiddleButton
        onTapped: cell.closeAll()
    }

    // A plain Image, not IconImage: IconImage asks for a picture as large as it is drawn, and the
    // magnified icon at a large size asked QIcon for pictures that crashed the dock. The
    // picture is capped (Geo.iconSource) and scaled up past that.
    Image {
        id: icon
        readonly property real implicitSize: host.maxIcon
        width: implicitSize
        height: implicitSize
        anchors.horizontalCenter: parent.horizontalCenter
        y: host.iconBottom - implicitSize + lift
        transformOrigin: Item.Bottom
        scale: cell.s / Config.magnification * Math.max(0, appear.room)
        fillMode: Image.PreserveAspectFit
        smooth: true
        sourceSize.width: Geo.iconSource(implicitSize)
        sourceSize.height: Geo.iconSource(implicitSize)
        source: IconFiles.source(cell.entry?.icon ?? cell.app, "application-x-executable")
        property real lift: 0

        // A light edge that follows the icon's own shape (round stays round): the chosen width on
        // the focused app; with outlineScope "running" half of it also on apps that run without the focus.
        IconOutline {
            readonly property bool on: Config.conf.indicatorStyle === "outline" && cell.wins.length > 0 && (cell.focused || Config.conf.outlineScope === "running")
            z: -1
            visible: opacity > 0
            opacity: on ? (cell.focused ? 1 : Colours.quietLevel) : 0
            anchors.centerIn: parent
            size: icon.implicitSize
            rim: cell.focused ? Geo.outlineRim(icon.implicitSize, Config.conf.outlineWidth) : Geo.runningRim(icon.implicitSize, Config.conf.outlineWidth)
            source: icon.source
            Behavior on opacity {
                NumberAnimation {
                    duration: M.microMs(Config.motion)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: M.microCurve(Config.motion)
                }
            }
        }

        // Window count on the icon from 2 windows up: the dots alone were easy to miss.
        // Child of the icon, so it scales and bounces with it; sizes are in unscaled icon pixels.
        // It comes and goes with Drift's motion; "Reduce motion" only fades it.
        Appear {
            id: badgeIn
            shown: Config.conf.countBadge && cell.wins.length >= 2
            cfg: Config.motion
        }
        Rectangle {
            objectName: "countBadge"
            visible: badgeIn.present
            opacity: badgeIn.o
            scale: badgeIn.s
            height: icon.implicitSize * 0.3
            width: Math.max(height, badgeText.implicitWidth + height * 0.5)
            radius: Sizes.pill(height)
            x: icon.implicitSize - width * 0.85
            y: -height * 0.15
            color: DriftSettings.panelSolid
            border.color: Colours.text
            border.width: height * 0.07

            Text {
                textFormat: Text.PlainText
                id: badgeText
                anchors.centerIn: parent
                text: cell.wins.length
                color: Colours.text
                font.family: DriftSettings.font
                font.pixelSize: parent.height * 0.58 // size-exempt: the count in proportion to its badge, which grows with the icon
                font.weight: Font.Bold
            }
        }

        Appear {
            id: markIn
            shown: cell.wantsAttention
            cfg: Config.motion
        }
        // Wants attention: a round mark with "!" at the top left, until the app has had the focus.
        // A shape, so it reads without colour; it stays when "Reduce motion" leaves the bounce out.
        Rectangle {
            id: attentionMark
            objectName: "attentionMark"
            visible: markIn.present
            opacity: markIn.o
            scale: markIn.s
            height: icon.implicitSize * 0.4
            width: height
            radius: Sizes.circle(height)
            x: -width * 0.15
            y: -height * 0.15
            color: Colours.accent
            border.color: DriftSettings.panelSolid
            border.width: height * 0.07

            MaterialIcon {
                anchors.centerIn: parent
                name: "priority_high"
                filled: true
                color: Colours.onAccent
                size: parent.height * 0.7 // size-exempt: the mark in proportion to the app icon it sits on
            }
        }

        Bounce {
            id: bounce
            icon: icon
            cfg: Config.motion
            size: host.iconSize
        }
    }

    // Window count as dots (WindowDots.qml): each comes and goes with Drift's motion.
    WindowDots {
        visible: Config.conf.indicatorStyle === "dots"
        anchors.horizontalCenter: parent.horizontalCenter
        // size-exempt: the dots' place under the icon, the dock's own mark
        y: host.iconBottom + 5
        opacity: cell.presence
        count: Math.min(cell.wins.length, 3)
        focused: cell.focused
        cfg: Config.motion
    }

    // One bar per running app, longer for the focused one.
    Rectangle {
        visible: Config.conf.indicatorStyle === "line" && cell.wins.length > 0
        anchors.horizontalCenter: parent.horizontalCenter
        y: host.iconBottom + Sizes.spaceSM
        width: cell.focused ? host.iconSize * 0.32 : host.iconSize * 0.12
        height: Sizes.spaceXS
        radius: Sizes.pill(height)
        color: Colours.text
        opacity: cell.presence
        Behavior on width {
            NumberAnimation {
                duration: M.moveMs(Config.motion)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: M.microCurve(Config.motion)
            }
        }
    }

    // The app's name in the shared tooltip, above its icon, at once (the pointer runs along the dock).
    Tip {
        id: tip
        // Centred on the icon, but inside the dock's window: a title can be wider than the icon.
        readonly property real cellX: cell.x + (cell.parent?.x ?? 0)
        x: Math.max(Sizes.spaceS - cellX, Math.min(host.winWidth - Sizes.spaceS - cellX - width, (cell.width - width) / 2))
        // size-exempt: the name's distance above the icon, as the tooltips of the bar keep it
        y: host.iconBottom - host.iconSize * cell.s - height - 10
        delay: 0
        shown: Config.conf.showTooltips && itemHover.hovered && host.shown && host.menuKey === "" && !cell.leaving
        // One of several icons of the app: its window's title tells them apart.
        readonly property string title: !Config.conf.groupWindows && (host.appWindows[cell.app]?.length ?? 0) > 1 ? (cell.wins[0]?.title ?? "") : ""
        text: title ? (title.length > 40 ? title.slice(0, 39).trim() + "…" : title) : (cell.entry?.name ?? cell.app)
    }
}
