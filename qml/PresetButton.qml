// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

import QtQuick
import QtQuick.Layouts
import Seamframe

// Quick preset tile. `active` is true while the current settings match the preset.
Rectangle {
    id: p
    property string icon
    property string text
    property bool active: false
    signal clicked

    Layout.fillWidth: true
    implicitHeight: 58
    radius: Theme.radiusSmall
    color: p.active ? Theme.accentSoft : (area.containsMouse ? Theme.surfaceHi : Theme.surface)
    border.color: p.active ? Theme.accent : Theme.border
    Behavior on color { ColorAnimation { duration: 120 } }

    Column {
        anchors.centerIn: parent
        spacing: 4
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: p.icon
            font.family: Theme.iconFamily
            font.pixelSize: 16
            color: p.active ? Theme.accent : Theme.textDim
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: p.text
            font.family: Theme.fontFamily
            font.pixelSize: 11
            font.weight: p.active ? Font.DemiBold : Font.Normal
            color: p.active ? Theme.text : Theme.textDim
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: p.clicked()
    }
}
