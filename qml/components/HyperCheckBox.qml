import QtQuick
import QtQuick.Controls

CheckBox {
    id: control
    spacing: 9

    indicator: Rectangle {
        implicitWidth: 18
        implicitHeight: 18
        x: control.leftPadding
        y: (control.height - height) / 2
        radius: 5
        color: control.checked ? "#58a6d8" : "#202732"
        border.color: control.checked ? "#78bde8" : "#46515f"

        Text {
            anchors.centerIn: parent
            visible: control.checked
            text: "✓"
            color: "#081018"
            font.pixelSize: 13
            font.weight: Font.Bold
        }
    }

    contentItem: Text {
        leftPadding: control.indicator.width + control.spacing
        text: control.text
        color: "#cbd1da"
        font.pixelSize: 12
        verticalAlignment: Text.AlignVCenter
    }
}
