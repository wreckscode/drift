import QtQuick
import Quickshell
import Quickshell.Hyprland
import "kit/motion"
import "kit/qs"
import "kit/launch"
import "watch.js" as Watch

// Right-click menu, drawn inside the dock window (the window grows upward while it is open).
Item {
    id: menu

    required property var host

    readonly property bool open: host.menuKey !== ""
    // The app the menu is for, kept while it leaves: nothing in it changes mid-exit.
    readonly property Held heldKey: Held {
        value: menu.host.menuKey
        when: menu.open
    }
    readonly property string key: heldKey.kept ?? ""
    readonly property string app: Watch.appOf(key)
    readonly property var entry: AppLookup.entry(app)
    readonly property var wins: key ? (host.groups[key] ?? []) : []
    readonly property bool pinned: DockState.pinned.includes(app)
    // The app opens a new window itself ([Desktop Action new-window]): Drift's own row would repeat it.
    readonly property bool ownNewWindow: (entry?.actions ?? []).some(a => a.id === "new-window" || String(a.name).trim().toLowerCase() === "new window")
    readonly property real spaceAboveIcons: host.iconBottom - host.maxIcon
    // The window keeps its room until the menu has left.
    readonly property real extraHeight: panel.present ? Math.max(0, panel.height + 2 * Sizes.spaceS - spaceAboveIcons) : 0

    anchors.fill: parent

    function close() {
        host.menuKey = "";
    }

    // A row's action, then the menu closes.
    function run(action) {
        action();
        close();
    }

    MenuPanel {
        id: panel
        shown: menu.open
        cfg: Config.motion
        title: menu.entry?.name ?? menu.app
        x: Math.max(Sizes.spaceS, Math.min(menu.width - width - Sizes.spaceS, menu.host.menuCenter - width / 2))
        y: menu.height - menu.host.winHeight + menu.spaceAboveIcons - Sizes.spaceS - height + lift
        transformOrigin: Item.Bottom

        // model-exempt: plain text rows of the app's windows; the menu is open only a moment
        Repeater {
            model: menu.wins.slice(0, 8)
            MenuRow {
                required property var modelData
                readonly property bool isFocused: modelData === ActiveWindow.toplevel
                text: (isFocused ? "• " : "") + (modelData.title || "Window")
                bold: isFocused
                onClicked: menu.run(() => modelData.wayland?.activate())
            }
        }

        MenuRow {
            separator: true
            visible: menu.wins.length > 0
        }

        // The app's own actions ("New private window"), from its desktop entry.
        // model-exempt: the app's own actions from its desktop file, fixed while the menu is open
        Repeater {
            model: menu.entry?.actions ?? []
            MenuRow {
                required property var modelData
                text: modelData.name
                onClicked: menu.run(() => Launch.app(Array.from(modelData.command), menu.entry.id))
            }
        }
        MenuRow {
            visible: menu.entry !== null && !menu.ownNewWindow
            text: "New window"
            onClicked: menu.run(() => Launch.app(menu.entry))
        }
        MenuRow {
            visible: menu.entry !== null
            text: menu.pinned ? "Unpin from dock" : "Keep in dock"
            onClicked: menu.run(() => menu.host.togglePin(menu.app))
        }
        MenuRow {
            separator: true
        }

        MenuRow {
            text: "Dock settings…"
            onClicked: menu.run(() => Launch.app([Paths.tool("drift"), "settings", "driftDock"], "settings"))
        }

        // Closing is always the last row, as in other docks.
        MenuRow {
            separator: true
            visible: menu.wins.length > 0
        }
        MenuRow {
            visible: menu.wins.length > 0
            text: menu.wins.length > 1 ? "Close all " + menu.wins.length + " windows" : "Close window"
            onClicked: menu.run(() => {
                for (const w of menu.wins)
                    w.wayland?.close();
            })
        }
    }
}
