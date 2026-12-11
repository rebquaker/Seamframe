// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Seamframe

RowLayout {
    id: root
    property string label
    property string description: ""
    property bool checked: false
    signal toggled(bool on)

    Layout.fillWidth: true
    spacing: 12
    onCheckedChanged: sw.checked = checked
    Component.onCompleted: sw.checked = checked

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 2
        Text {
            text: root.label
            color: Theme.text
            font.family: Theme.fontFamily
            font.pixelSize: 13
            Layout.fillWidth: true
            wrapMode: Text.Wrap
        }
        Text {
            visible: root.description.length > 0
            text: root.description
            color: Theme.textMuted
            font.family: Theme.fontFamily
            font.pixelSize: 11
            Layout.fillWidth: true
            wrapMode: Text.Wrap
        }
    }
    Switch {
        id: sw
        onToggled: root.toggled(checked)
    }
}
