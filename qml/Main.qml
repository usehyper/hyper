import QtQuick
import QtQuick.Window
import QtWayland.Compositor
import QtWayland.Compositor.PresentationTime
import QtWayland.Compositor.XdgShell

WaylandCompositor {
    id: compositor
    socketName: "wayland-hyper"
    retainedSelection: true

    IdleInhibitManagerV1 {}
    TextInputManager {}
    TextInputManagerV3 {}
    PresentationTime {}
    XdgDecorationManagerV1 {}

    ListModel {
        id: shellSurfaces
    }

    property int activeSurfaceIndex: shellSurfaces.count - 1

    function findSurfaceIndex(surface) {
        for (let index = 0; index < shellSurfaces.count; ++index) {
            if (shellSurfaces.get(index).xdgSurface === surface)
                return index
        }
        return -1
    }

    function applicationIdForSurface(xdgSurface, toplevel) {
        const processId = xdgSurface.surface && xdgSurface.surface.client
            ? xdgSurface.surface.client.processId : 0
        return applicationManager.registerSurface(processId)
            || applicationManager.applicationIdForWaylandAppId(toplevel.appId || "")
    }

    XdgShell {
        onToplevelCreated: function(toplevel, xdgSurface) {
            shellSurfaces.append({
                xdgSurface: xdgSurface,
                title: toplevel.title || "Application",
                waylandAppId: toplevel.appId || "",
                applicationId: compositor.applicationIdForSurface(xdgSurface, toplevel)
            })
            compositor.activeSurfaceIndex = shellSurfaces.count - 1
            toplevel.titleChanged.connect(function() {
                const index = compositor.findSurfaceIndex(xdgSurface)
                if (index >= 0)
                    shellSurfaces.setProperty(index, "title", toplevel.title || "Application")
            })
            toplevel.appIdChanged.connect(function() {
                const index = compositor.findSurfaceIndex(xdgSurface)
                if (index >= 0) {
                    shellSurfaces.setProperty(index, "waylandAppId", toplevel.appId || "")
                    shellSurfaces.setProperty(index, "applicationId",
                        compositor.applicationIdForSurface(xdgSurface, toplevel))
                }
            })
        }
    }

    Connections {
        target: applicationManager
        function onActivationRequested(applicationId) {
            for (let index = shellSurfaces.count - 1; index >= 0; --index) {
                if (shellSurfaces.get(index).applicationId === applicationId) {
                    compositor.activeSurfaceIndex = index
                    return
                }
            }
        }
    }

    WaylandOutput {
        id: output
        sizeFollowsWindow: true

        window: Window {
            id: rootWindow
            width: 1440
            height: 900
            minimumWidth: 1024
            minimumHeight: 640
            visible: true
            color: "#090b0f"
            title: "Hyper Shell"

            Rectangle {
                anchors.fill: parent
                color: "#090b0f"

                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "#121722" }
                        GradientStop { position: 0.55; color: "#090b0f" }
                        GradientStop { position: 1.0; color: "#050608" }
                    }
                    opacity: 0.92
                }
            }

            SystemBar {
                id: systemBar
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: 54
                surfaceCount: shellSurfaces.count
                surfaces: shellSurfaces
                systemOnline: true
                networkConnected: systemBroker.networkConnected
                networkAvailable: systemBroker.networkAvailable
                networkName: systemBroker.networkName
                batteryAvailable: systemBroker.batteryAvailable
                batteryPercent: systemBroker.batteryPercent
                batteryCharging: systemBroker.batteryCharging
                audioAvailable: systemBroker.audioAvailable
                volumePercent: systemBroker.volumePercent
                muted: systemBroker.muted
                bluetoothAvailable: systemBroker.bluetoothAvailable
                bluetoothEnabled: systemBroker.bluetoothEnabled
                bluetoothConnected: systemBroker.bluetoothConnected
                bluetoothDeviceName: systemBroker.bluetoothDeviceName
                onQuickSettingsRequested: quickSettings.visible = !quickSettings.visible
                onSurfaceActivationRequested: function(applicationId) {
                    for (let index = shellSurfaces.count - 1; index >= 0; --index) {
                        if (shellSurfaces.get(index).applicationId === applicationId) {
                            compositor.activeSurfaceIndex = index
                            return
                        }
                    }
                }
            }

            QuickSettings {
                id: quickSettings
                anchors.top: systemBar.bottom
                anchors.right: parent.right
                anchors.margins: 14
                visible: false
                z: 110
                onCloseRequested: visible = false
            }

            AppRail {
                id: appRail
                anchors.top: systemBar.bottom
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                width: 88
                onLaunchRequested: function(applicationId) {
                    applicationManager.launch(applicationId)
                }
            }

            SurfaceStage {
                id: surfaceStage
                anchors.top: systemBar.bottom
                anchors.bottom: parent.bottom
                anchors.left: appRail.right
                anchors.right: parent.right
                surfaces: shellSurfaces
                activeIndex: compositor.activeSurfaceIndex
                onSurfaceSelected: function(index) {
                    compositor.activeSurfaceIndex = index
                }
                onSurfaceRemoved: function(index) {
                    shellSurfaces.remove(index)
                    compositor.activeSurfaceIndex = Math.min(
                        compositor.activeSurfaceIndex,
                        shellSurfaces.count - 1
                    )
                }
            }

            NotificationCenter {
                anchors.fill: parent
                anchors.topMargin: systemBar.height
                z: 100
            }

            Shortcut {
                sequence: "Ctrl+Alt+T"
                onActivated: applicationManager.launch("terminal")
            }

            Shortcut {
                sequence: "Ctrl+Alt+A"
                onActivated: applicationManager.launch("ai")
            }

            Shortcut {
                sequence: "Ctrl+Alt+Tab"
                onActivated: surfaceStage.selectNext()
            }

            Shortcut {
                sequence: "Ctrl+Alt+Shift+Tab"
                onActivated: surfaceStage.selectPrevious()
            }

            Shortcut {
                sequence: "Ctrl+Alt+W"
                onActivated: surfaceStage.closeActive()
            }

            Shortcut {
                sequence: "Ctrl+Alt+S"
                onActivated: quickSettings.visible = !quickSettings.visible
            }
        }
    }
}
