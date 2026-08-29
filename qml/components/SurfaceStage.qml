pragma ComponentBehavior: Bound

import QtQuick
import QtWayland.Compositor

Item {
    id: root
    required property var surfaces
    required property int activeIndex
    signal surfaceSelected(int index)
    signal surfaceRemoved(int index)

    function selectNext() {
        if (root.surfaces.count === 0)
            return
        root.surfaceSelected((root.activeIndex + 1) % root.surfaces.count)
    }

    function selectPrevious() {
        if (root.surfaces.count === 0)
            return
        root.surfaceSelected((root.activeIndex - 1 + root.surfaces.count) % root.surfaces.count)
    }

    function closeActive() {
        if (root.activeIndex < 0 || root.activeIndex >= root.surfaces.count)
            return
        const entry = root.surfaces.get(root.activeIndex)
        if (entry.xdgSurface && entry.xdgSurface.toplevel)
            entry.xdgSurface.toplevel.sendClose()
    }

    function configureSurfaces() {
        const size = Qt.size(Math.max(1, surfaceViewport.width), Math.max(1, surfaceViewport.height))
        for (let index = 0; index < root.surfaces.count; ++index) {
            const entry = root.surfaces.get(index)
            if (entry.xdgSurface && entry.xdgSurface.toplevel) {
                entry.xdgSurface.toplevel.sendMaximized(size)
            }
        }
    }

    onWidthChanged: Qt.callLater(configureSurfaces)
    onHeightChanged: Qt.callLater(configureSurfaces)

    Connections {
        target: root.surfaces
        function onCountChanged() { Qt.callLater(root.configureSurfaces) }
    }

    Rectangle {
        id: clientArea
        anchors.fill: parent
        anchors.margins: 18
        radius: 22
        color: "#0d1015"
        border.color: "#282e38"
        border.width: 1

        Rectangle {
            id: taskStrip
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: root.surfaces.count > 0 ? 48 : 0
            visible: height > 0
            color: "#11151c"
            border.color: "#262d37"
            clip: true

            Behavior on height { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

            Row {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 8

                Repeater {
                    model: root.surfaces

                    delegate: Rectangle {
                        id: taskButton
                        required property int index
                        required property string title
                        required property var xdgSurface

                        width: Math.min(260, Math.max(150, taskTitle.implicitWidth + 58))
                        height: 34
                        anchors.verticalCenter: parent.verticalCenter
                        radius: 10
                        color: taskButton.index === root.activeIndex ? "#283141" : "#191e27"
                        border.color: taskButton.index === root.activeIndex ? "#5d7090" : "#2a313d"

                        Behavior on color { ColorAnimation { duration: 120 } }

                        Text {
                            id: taskTitle
                            anchors.left: parent.left
                            anchors.leftMargin: 12
                            anchors.right: closeButton.left
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            text: taskButton.title
                            color: "#d7dce4"
                            font.pixelSize: 12
                            elide: Text.ElideRight
                        }

                        Rectangle {
                            id: closeButton
                            anchors.right: parent.right
                            anchors.rightMargin: 7
                            anchors.verticalCenter: parent.verticalCenter
                            width: 22
                            height: 22
                            radius: 7
                            color: closeArea.containsMouse ? "#813e48" : "transparent"

                            Text {
                                anchors.centerIn: parent
                                text: "×"
                                color: closeArea.containsMouse ? "#ffffff" : "#8f98a6"
                                font.pixelSize: 16
                            }

                            MouseArea {
                                id: closeArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (taskButton.xdgSurface && taskButton.xdgSurface.toplevel)
                                        taskButton.xdgSurface.toplevel.sendClose()
                                }
                            }
                        }

                        MouseArea {
                            anchors.left: parent.left
                            anchors.right: closeButton.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.surfaceSelected(taskButton.index)
                        }
                    }
                }
            }
        }

        Column {
            anchors.centerIn: parent
            spacing: 10
            visible: root.surfaces.count === 0

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Hyper Shell"
                color: "#f3f5f7"
                font.pixelSize: 36
                font.weight: Font.DemiBold
                font.letterSpacing: -1.2
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Choose an application from the command rail."
                color: "#7f8896"
                font.pixelSize: 15
            }
        }

        Item {
            id: surfaceViewport
            anchors.top: taskStrip.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom

            Repeater {
                model: root.surfaces

                ShellSurfaceItem {
                    id: clientSurface
                    required property int index
                    required property var xdgSurface

                    anchors.fill: parent
                    anchors.margins: 1
                    shellSurface: clientSurface.xdgSurface
                    visible: clientSurface.index === root.activeIndex
                    focus: visible

                    onSurfaceDestroyed: root.surfaceRemoved(clientSurface.index)
                }
            }
        }
    }
}
