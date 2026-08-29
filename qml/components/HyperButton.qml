import QtQuick
import QtQuick.Controls

Button {
    id: control
    property bool danger: false

    implicitHeight: 32
    leftPadding: 14
    rightPadding: 14

    contentItem: Text {
        text: control.text
        color: control.enabled ? "#eef1f5" : "#747d8a"
        font.pixelSize: 12
        font.weight: Font.Medium
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }

    background: Rectangle {
        radius: 8
        color: control.down ? (control.danger ? "#773f3b" : "#414b59")
              : control.hovered ? (control.danger ? "#693936" : "#35404d")
              : control.danger ? "#552f2e" : "#28313d"
        border.color: control.danger ? "#86514c" : "#43505f"
    }
}
