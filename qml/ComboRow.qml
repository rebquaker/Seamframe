// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Seamframe

ColumnLayout {
    id: root
    property string label
    property var model: []
    property int currentIndex: 0
    property string hint: ""
    signal activated(int index)

    Layout.fillWidth: true
    spacing: 2

    onCurrentIndexChanged: combo.currentIndex = currentIndex
    onModelChanged: combo.currentIndex = currentIndex
    Component.onCompleted: combo.currentIndex = currentIndex

    Text {
        text: root.label
        color: Theme.text
        font.family: Theme.fontFamily
        font.pixelSize: 13
    }
    ComboBox {
        id: combo
        Layout.fillWidth: true
        model: root.model
        onActivated: (index) => root.activated(index)
    }
    Text {
        visible: root.hint.length > 0
        text: root.hint
        color: Theme.textMuted
        font.family: Theme.fontFamily
        font.pixelSize: 11
        wrapMode: Text.Wrap
        Layout.fillWidth: true
    }
}
