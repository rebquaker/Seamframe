// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

import QtQuick
import QtQuick.Window
import Seamframe

// Label under each half of the side-by-side comparator (side 0 = raw, 1 = processed).
Window {
    id: badge
    required property var host
    property int side: 0

    title: "Seamframe Compare"
    transientParent: host
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
           | Qt.WindowTransparentForInput | Qt.WindowDoesNotAcceptFocus
    color: "transparent"
    visible: host.visible && host.hasSignal && host.settings.compare_split
    width: pill.width
    height: pill.height
    x: host.x + host.width * (side === 0 ? 0.25 : 0.75) - width / 2
    y: host.y + host.height - height - 28

    Rectangle {
        id: pill
        width: label.implicitWidth + 28
        height: 30
        radius: 15
        color: badge.side === 0 ? "#D9353B42" : "#D91B6B45"
        border.color: badge.side === 0 ? "#40FFFFFF" : Theme.accent
        Text {
            id: label
            anchors.centerIn: parent
            text: badge.side === 0 ? I18n.t("compare_raw") : I18n.t("compare_processed")
            color: "white"
            font.family: Theme.fontFamily
            font.pixelSize: 12
            font.weight: Font.DemiBold
            font.letterSpacing: 1.5
        }
    }
}
