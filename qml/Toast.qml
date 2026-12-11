// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

import QtQuick
import QtQuick.Window
import Seamframe

// Short confirmation message at the top centre (e.g. after a keyboard shortcut).
Window {
    id: toast
    required property var host
    property string icon
    property string message

    function show(ic, msg, ms) {
        icon = ic
        message = msg
        hideTimer.interval = ms || 1800
        fade.stop()
        box.opacity = 1
        visible = true
        hideTimer.restart()
    }

    title: "Seamframe Toast"
    transientParent: host
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
           | Qt.WindowTransparentForInput | Qt.WindowDoesNotAcceptFocus
    color: "transparent"
    visible: false
    width: box.width
    height: box.height
    x: host.x + (host.width - width) / 2
    y: host.y + 44

    Timer {
        id: hideTimer
        interval: 1800
        onTriggered: fade.start()
    }
    NumberAnimation {
        id: fade
        target: box
        property: "opacity"
        to: 0
        duration: 250
        onFinished: toast.visible = false
    }

    Rectangle {
        id: box
        width: row.implicitWidth + 36
        height: 44
        radius: 22
        color: Theme.overlay
        border.color: Theme.border

        Row {
            id: row
            anchors.centerIn: parent
            spacing: 10
            Text {
                text: toast.icon
                font.family: Theme.iconFamily
                font.pixelSize: 15
                color: Theme.accent
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: toast.message
                font.family: Theme.fontFamily
                font.pixelSize: 14
                color: Theme.text
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }
}
