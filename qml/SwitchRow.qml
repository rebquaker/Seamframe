// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

RowLayout {
    id: root
    property string label
    property bool checked: false
    signal toggled(bool on)

    Layout.fillWidth: true
    onCheckedChanged: sw.checked = checked
    Component.onCompleted: sw.checked = checked

    Text {
        text: root.label
        color: "#E8EAED"
        font.pixelSize: 13
        Layout.fillWidth: true
        wrapMode: Text.Wrap
    }
    Switch {
        id: sw
        onToggled: root.toggled(checked)
    }
}
