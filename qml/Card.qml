// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

import QtQuick
import QtQuick.Layouts
import Seamframe

// Rounded group box with an optional icon + title header.
Rectangle {
    id: card
    property string title
    property string icon
    default property alias content: body.data

    Layout.fillWidth: true
    implicitHeight: col.implicitHeight + 32
    radius: Theme.radius
    color: Theme.surface
    border.color: Theme.border

    ColumnLayout {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 16
        spacing: 12

        RowLayout {
            visible: card.title.length > 0
            spacing: 8
            Text {
                visible: card.icon.length > 0
                text: card.icon
                font.family: Theme.iconFamily
                font.pixelSize: 14
                color: Theme.accent
            }
            Text {
                text: card.title
                font.family: Theme.fontFamily
                font.pixelSize: 13
                font.weight: Font.DemiBold
                font.letterSpacing: 0.3
                color: Theme.text
            }
        }

        ColumnLayout {
            id: body
            Layout.fillWidth: true
            spacing: 14
        }
    }
}
