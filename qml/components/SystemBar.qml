import QtQuick
import QtQuick.Layouts

Rectangle {
    id: root
    signal quickSettingsRequested()
    signal surfaceActivationRequested(string applicationId)
    required property int surfaceCount
    required property var surfaces
    required property bool systemOnline
    required property bool networkConnected
    required property bool networkAvailable
    required property string networkName
    required property bool batteryAvailable
    required property int batteryPercent
    required property bool batteryCharging
    required property bool audioAvailable
    required property int volumePercent
    required property bool muted
    required property bool bluetoothAvailable
    required property bool bluetoothEnabled
    required property bool bluetoothConnected
    required property string bluetoothDeviceName

    color: "#11141bcc"
    border.color: "#2a303b"
    border.width: 1

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 22
        anchors.rightMargin: 22
        spacing: 18

        Text {
            text: "HYPER"
            color: "#f7f8fa"
            font.pixelSize: 17
            font.weight: Font.DemiBold
            font.letterSpacing: 2.2
        }

        Rectangle {
            Layout.preferredWidth: 1
            Layout.preferredHeight: 20
            color: "#343a45"
        }

        Text {
            text: root.surfaceCount === 0 ? "Ready" : root.surfaceCount + " active"
            color: "#929aa8"
            font.pixelSize: 13
        }

        Row {
            Layout.maximumWidth: 520
            spacing: 7
            visible: root.surfaceCount > 0

            Repeater {
                model: root.surfaces

                delegate: Rectangle {
                    id: surfaceButton
                    required property var modelData
                    width: Math.min(168, Math.max(88, surfaceTitle.implicitWidth + 24))
                    height: 30
                    radius: 9
                    color: surfaceButton.modelData.active ? "#29374a"
                        : (surfacePointer.containsMouse ? "#222934" : "#181d25")
                    border.color: surfaceButton.modelData.active ? "#7897c4" : "#303844"

                    Behavior on color { ColorAnimation { duration: 120 } }

                    Text {
                        id: surfaceTitle
                        anchors.centerIn: parent
                        width: parent.width - 20
                        text: surfaceButton.modelData.title || surfaceButton.modelData.applicationId
                        color: surfaceButton.modelData.active ? "#f4f7fb" : "#aeb6c2"
                        font.pixelSize: 11
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignHCenter
                    }

                    MouseArea {
                        id: surfacePointer
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.surfaceActivationRequested(
                            surfaceButton.modelData.applicationId)
                    }
                }
            }
        }

        Item { Layout.fillWidth: true }

        Text {
            text: !root.networkAvailable ? "Network unavailable"
                  : root.networkConnected ? root.networkName : "Offline"
            color: root.networkConnected ? "#cbd1da" : "#d7a652"
            font.pixelSize: 12
            elide: Text.ElideRight
            Layout.maximumWidth: 180
        }

        Text {
            visible: root.batteryAvailable
            text: (root.batteryCharging ? "Charging " : "Battery ") + root.batteryPercent + "%"
            color: root.batteryPercent <= 15 && !root.batteryCharging ? "#ef8d84" : "#cbd1da"
            font.pixelSize: 12
        }

        Text {
            visible: root.audioAvailable
            text: root.muted ? "Muted" : "Volume " + root.volumePercent + "%"
            color: root.muted ? "#d7a652" : "#cbd1da"
            font.pixelSize: 12
        }

        Text {
            visible: root.bluetoothAvailable
            text: root.bluetoothConnected
                  ? (root.bluetoothDeviceName.length > 0
                     ? root.bluetoothDeviceName : "Bluetooth connected")
                  : root.bluetoothEnabled ? "Bluetooth" : "Bluetooth off"
            color: root.bluetoothConnected ? "#cbd1da" : "#8f99a8"
            font.pixelSize: 12
            elide: Text.ElideRight
            Layout.maximumWidth: 150
        }

        Rectangle {
            implicitWidth: statusRow.implicitWidth + 22
            implicitHeight: 30
            radius: 15
            color: "#1d222c"
            border.color: "#303744"

            Row {
                id: statusRow
                anchors.centerIn: parent
                spacing: 8

                Rectangle {
                    width: 7
                    height: 7
                    radius: 4
                    color: root.systemOnline ? "#63d391" : "#d7a652"
                }

                Text {
                    text: root.systemOnline ? "SYSTEM ONLINE" : "RECONNECTING"
                    color: "#cbd1da"
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    font.letterSpacing: 0.7
                }
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.quickSettingsRequested()
            }
        }

        Text {
            text: Qt.formatTime(new Date(), "h:mm AP")
            color: "#f1f3f5"
            font.pixelSize: 13

            Timer {
                interval: 30000
                running: true
                repeat: true
                onTriggered: parent.text = Qt.formatTime(new Date(), "h:mm AP")
            }
        }
    }
}
