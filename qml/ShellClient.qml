import QtQuick
import QtQuick.Window

Window {
    id: root
    visible: true
    visibility: Window.FullScreen
    color: "#090b0f"
    title: "Hyper Shell"

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#121722" }
            GradientStop { position: 0.55; color: "#090b0f" }
            GradientStop { position: 1.0; color: "#050608" }
        }
    }

    NotificationCenter {
        anchors.fill: parent
        anchors.topMargin: systemBar.height
        z: 100
    }

    SystemBar {
        id: systemBar
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 54
        surfaceCount: compositorConnection.surfaceCount
        surfaces: compositorConnection.surfaces
        systemOnline: compositorConnection.connected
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
            compositorConnection.activate(applicationId)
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

    Shortcut {
        sequence: "Ctrl+Alt+S"
        onActivated: quickSettings.visible = !quickSettings.visible
    }

    AppRail {
        anchors.top: systemBar.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        width: 88
        activeApplicationId: compositorConnection.activeApplicationId
        onLaunchRequested: function(applicationId) {
            applicationManager.launch(applicationId)
        }
    }

    Rectangle {
        anchors.top: systemBar.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.leftMargin: 88
        anchors.right: parent.right
        color: "#0b0e13"
        border.color: "#282e38"

        Column {
            anchors.centerIn: parent
            spacing: 10

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Hyper Shell"
                color: "#f3f5f7"
                font.pixelSize: 36
                font.weight: Font.DemiBold
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "wlroots compositor core online"
                color: "#7f8896"
                font.pixelSize: 15
            }
        }
    }

}
