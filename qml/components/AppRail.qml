pragma ComponentBehavior: Bound

import QtQuick

Rectangle {
    id: root
    signal launchRequested(string applicationId)
    property string activeApplicationId: ""

    color: "#0d1016e8"
    border.color: "#252b35"
    border.width: 1

    Column {
        anchors.top: parent.top
        anchors.topMargin: 22
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 12

        Repeater {
            model: applicationManager.applications

            delegate: Rectangle {
                id: appButton
                required property var modelData
                width: 62
                height: 54
                radius: 14
                color: appButton.modelData.applicationId === root.activeApplicationId
                    ? "#2d3a4d" : (pointer.containsMouse ? "#252c38" : "#171b23")
                border.color: appButton.modelData.applicationId === root.activeApplicationId
                    ? "#8aa7d4" : (appButton.modelData.state === "running"
                    ? "#63d391"
                    : (appButton.modelData.state === "starting" ? "#d7a652"
                    : (pointer.containsMouse ? "#59677c" : "#2a303a")
                    ))

                Behavior on color { ColorAnimation { duration: 120 } }

                Text {
                    anchors.centerIn: parent
                    text: appButton.modelData.shortLabel
                    color: "#d8dde5"
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                    font.letterSpacing: 0.6
                }

                MouseArea {
                    id: pointer
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.launchRequested(appButton.modelData.applicationId)
                }
            }
        }
    }
}
