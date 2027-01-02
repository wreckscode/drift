import QtQuick
import Quickshell
import "../../kit"
import "../../kit/qs"
import "defaults.js" as D

// Defaults live in defaults.js, which ~/.config/quickshell/dock/ links and reads too.
// The dock reads settings.json live, so every change shows on the real dock at once.
DriftPage {
    id: page
    store: "driftDock"

    // Keeps the real dock up on every monitor while this page is open, so each change shows
    // at once. The dock drops the hold 5 s after the last refresh (page closed or the app gone).
    readonly property bool pageOpen: visible && (Window.window?.visible ?? false)
    Timer {
        interval: 2000
        repeat: true
        triggeredOnStart: true
        running: page.pageOpen
        onTriggered: Quickshell.execDetached(["qs", "-c", "dock", "ipc", "call", "dock", "hold", "settings", "", "5"])
        onRunningChanged: {
            if (!running)
                Quickshell.execDetached(["qs", "-c", "dock", "ipc", "call", "dock", "release", "settings"]);
        }
    }
    Component.onDestruction: Quickshell.execDetached(["qs", "-c", "dock", "ipc", "call", "dock", "release", "settings"])

    defaults: D.defaults

    // The pins: the dock's own file, ~/.local/state/drift/dock/pins.json, which the dock
    // reads live; written here in the new order, so a pin moved in the list moves in the dock.
    property var pins: []
    StateDir {
        id: pinsDir
        part: "dock"
    }
    LiveFile {
        id: pinsFile
        path: pinsDir.file("pins.json")
        onRead: text => {
            try {
                const p = JSON.parse(text);
                page.pins = Array.isArray(p) ? p : [];
            } catch (e) {
                page.pins = [];
            }
        }
    }
    function savePins(list) {
        pins = list;
        pinsFile.write(JSON.stringify(list, null, 2) + "\n");
    }

    DriftCard {
        title: "Behaviour"
        description: "The dock stays up while this page is open"
        DriftSegments {
            page: page
            key: "hideMode"
            description: "Smart: only while a window covers it"
        }
        DriftSegments {
            page: page
            key: "windowScope"
        }
    }

    DriftCard {
        id: pinsCard
        title: "Pinned apps"
        description: page.pins.length ? "Drag to change their order; right-click an app in the dock to pin one" : "None yet: right-click an app in the dock and keep it there"

        DriftReorderList {
            id: pinList
            objectName: "pinList"
            width: parent.width
            visible: page.pins.length > 0
            model: page.pins
            rowColor: pinsCard.rowColor
            onReordered: indices => page.savePins(indices.map(i => page.pins[i]))

            delegate: DriftReorderRow {
                id: pinRow
                required property var modelData
                readonly property var entry: AppLookup.entry(modelData)

                reorderList: pinList
                rowColor: pinsCard.rowColor
                text: entry?.name ?? modelData
                leading: AppIcon {
                    size: Ui.iconL
                    source: IconFiles.entrySource(pinRow.entry?.icon)
                    name: pinRow.entry?.name ?? pinRow.modelData
                }

                DriftIconButton {
                    iconName: "keep_off"
                    text: "Unpin"
                    anchors.verticalCenter: parent.verticalCenter
                    onClicked: page.savePins(page.pins.filter(k => k !== pinRow.modelData))
                }
            }
        }
        DriftRow {
            visible: page.pins.length > 1
            iconName: "restart_alt"
            text: "Unpin all"
            clickable: true
            onClicked: page.savePins([])
        }
    }

    DriftCard {
        title: "Show on"
        DriftMonitors { page: page; key: "monitors" }
    }

    DriftCard {
        title: "Look"
        DriftSlider { page: page; key: "iconSize" }
        DriftSlider { page: page; key: "magnification"; minimumLabel: "Off" }
        DriftToggle { page: page; key: "showTooltips" }
    }

    DriftCard {
        title: "Open windows"
        DriftToggle { page: page; key: "groupWindows"; description: "Off: every window has its own icon" }
        DriftSegments {
            page: page
            key: "indicatorStyle"
        }
        DriftSegments {
            page: page
            key: "outlineWidth"
            visible: page.v("indicatorStyle") === "outline"
        }
        DriftSegments {
            page: page
            key: "outlineScope"
            visible: page.v("indicatorStyle") === "outline"
        }
        DriftToggle { page: page; key: "countBadge"; description: "From 2 windows on"; visible: page.v("groupWindows") }
    }

    DriftCard {
        title: "Advanced"
        collapsible: true
        expanded: false
        DriftSegments { visible: page.v("hideMode") !== "never"; page: page; key: "showAfterMs"; description: "The pointer resting on the bottom edge" }
        DriftSegments { visible: page.v("hideMode") !== "never"; page: page; key: "hideAfterMs"; description: "The pointer gone from the dock" }
        DriftSegments {
            page: page
            key: "attention"
        }
    }
}
