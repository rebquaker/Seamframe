// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

import QtQuick
import Seamframe

// Vertical navigation rail entry: icon above a short label.
Item {
    id: b
    property string icon
    property string text
    property bool selected: false
    signal clicked

    implicitWidth: 84
    implicitHeight: 66

    Rectangle {
        anchors.fill: parent
        anchors.margins: 6
        radius: Theme.radiusSmall
        color: b.selected ? Theme.accentSoft : (area.containsMouse ? Theme.surfaceHi : "transparent")
        Behavior on color { ColorAnimation { duration: 120 } }
    }
    Rectangle {
        visible: b.selected
        width: 3
        height: 26
        radius: 2
        color: Theme.accent
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
    }
    Column {
        anchors.centerIn: parent
        spacing: 5
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: b.icon
            font.family: Theme.iconFamily
            font.pixelSize: 19
            color: b.selected ? Theme.accent : Theme.textDim
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: b.text
            font.family: Theme.fontFamily
            font.pixelSize: 11
            color: b.selected ? Theme.text : Theme.textDim
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: b.clicked()
    }
}
