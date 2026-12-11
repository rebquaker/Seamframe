// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

import QtQuick
import QtQuick.Layouts

ColumnLayout {
    property alias title: label.text
    Layout.fillWidth: true
    Layout.topMargin: 14
    spacing: 4

    Text {
        id: label
        color: "#3DDC84"
        font.pixelSize: 13
        font.bold: true
        font.capitalization: Font.AllUppercase
        font.letterSpacing: 1
    }
    Rectangle {
        Layout.fillWidth: true
        height: 1
        color: "#2A3036"
    }
}
