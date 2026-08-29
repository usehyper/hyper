import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: root
    property string pendingAction: ""
    signal closeRequested()

    width: 380
    height: panel.implicitHeight + 32
    radius: 16
    color: "#171c25f7"
    border.color: "#353e4b"

    ColumnLayout {
        id: panel
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 16
        spacing: 14

        RowLayout {
            Layout.fillWidth: true
            Text {
                text: "System controls"
                color: "#f3f5f7"
                font.pixelSize: 17
                font.weight: Font.DemiBold
                Layout.fillWidth: true
            }
            HyperButton {
                text: "Close"
                onClicked: root.closeRequested()
            }
        }

        ColumnLayout {
            visible: systemBroker.audioAvailable
            Layout.fillWidth: true
            spacing: 5
            RowLayout {
                Layout.fillWidth: true
                Text { text: "Volume"; color: "#cbd1da"; Layout.fillWidth: true }
                Text {
                    text: systemBroker.muted ? "Muted" : systemBroker.volumePercent + "%"
                    color: systemBroker.muted ? "#d7a652" : "#cbd1da"
                }
            }
            Slider {
                id: volumeSlider
                from: 0
                to: 100
                stepSize: 1
                Layout.fillWidth: true
                onMoved: systemBroker.setVolumePercent(Math.round(value))
                Binding {
                    target: volumeSlider
                    property: "value"
                    value: systemBroker.volumePercent
                    when: !volumeSlider.pressed
                }
            }
            HyperCheckBox {
                text: "Mute audio"
                checked: systemBroker.muted
                onClicked: systemBroker.setMuted(checked)
            }
        }

        Rectangle { Layout.fillWidth: true; height: 1; color: "#303845" }

        RowLayout {
            Layout.fillWidth: true
            ColumnLayout {
                Layout.fillWidth: true
                Text { text: "Network"; color: "#f0f2f5"; font.weight: Font.Medium }
                Text {
                    text: !systemBroker.networkAvailable ? "Backend unavailable"
                          : systemBroker.networkConnected ? systemBroker.networkName : "Offline"
                    color: "#929ba9"
                    font.pixelSize: 12
                }
            }
        }

        RowLayout {
            visible: systemBroker.bluetoothAvailable
            Layout.fillWidth: true
            ColumnLayout {
                Layout.fillWidth: true
                Text { text: "Bluetooth"; color: "#f0f2f5"; font.weight: Font.Medium }
                Text {
                    text: systemBroker.bluetoothConnected
                          ? systemBroker.bluetoothDeviceName : "No connected device"
                    color: "#929ba9"
                    font.pixelSize: 12
                }
            }
            Switch {
                checked: systemBroker.bluetoothEnabled
                onClicked: systemBroker.setBluetoothEnabled(checked)
            }
        }

        Rectangle { Layout.fillWidth: true; height: 1; color: "#303845" }

        RowLayout {
            visible: root.pendingAction.length === 0
            spacing: 8
            HyperButton { text: "Suspend"; onClicked: root.pendingAction = "suspend" }
            HyperButton { text: "Restart"; onClicked: root.pendingAction = "reboot" }
            HyperButton { text: "Shut down"; danger: true; onClicked: root.pendingAction = "powerOff" }
        }

        ColumnLayout {
            visible: root.pendingAction.length > 0
            Layout.fillWidth: true
            Text {
                text: root.pendingAction === "suspend" ? "Suspend this workstation?"
                      : root.pendingAction === "reboot" ? "Restart this workstation?"
                      : "Shut down this workstation?"
                color: "#f3f5f7"
                font.weight: Font.DemiBold
            }
            RowLayout {
                HyperButton { text: "Cancel"; onClicked: root.pendingAction = "" }
                HyperButton {
                    text: "Confirm"
                    danger: root.pendingAction !== "suspend"
                    onClicked: {
                        if (root.pendingAction === "suspend") systemBroker.suspend()
                        else if (root.pendingAction === "reboot") systemBroker.reboot()
                        else if (root.pendingAction === "powerOff") systemBroker.powerOff()
                        root.pendingAction = ""
                    }
                }
            }
        }
    }
}
