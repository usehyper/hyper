import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root

    Column {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: 18
        width: 360
        spacing: 10

        Repeater {
            model: notificationManager

            delegate: Rectangle {
                required property int notificationId
                required property string appName
                required property string summary
                required property string body
                required property int urgency
                required property var actions

                width: 360
                height: content.implicitHeight + 30
                radius: 14
                color: "#1a1f29f2"
                border.color: urgency >= 2 ? "#91584f" : "#343c49"

                ColumnLayout {
                    id: content
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 15
                    spacing: 7

                    RowLayout {
                        Layout.fillWidth: true

                        Text {
                            text: appName.length > 0 ? appName : "Notification"
                            color: "#8f99a8"
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        HyperButton {
                            text: "Close"
                            onClicked: notificationManager.dismiss(notificationId)
                        }
                    }

                    Text {
                        text: summary
                        color: "#f4f6f8"
                        font.pixelSize: 15
                        font.weight: Font.DemiBold
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                        Layout.fillWidth: true
                    }

                    Text {
                        visible: body.length > 0
                        text: body
                        color: "#b5bdc8"
                        font.pixelSize: 13
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                        maximumLineCount: 5
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    RowLayout {
                        visible: actions.length > 0
                        spacing: 8

                        Repeater {
                            model: actions
                            HyperButton {
                                required property var modelData
                                text: modelData.label
                                onClicked: notificationManager.invokeAction(
                                    notificationId, modelData.key)
                            }
                        }
                    }
                }
            }
        }
    }
}
