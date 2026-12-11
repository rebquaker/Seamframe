// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

import QtQuick
import QtQuick.Window
import Seamframe

// Shown while the card streams frames with no picture (nothing on its HDMI input):
// a large translucent Seamframe mark in the middle, with a short caption.
// Transparent to input, so clicks and keys still reach the main window.
Window {
    id: bi
    required property var host

    readonly property bool active: host.visible && host.inputBlank
    readonly property real markSize: Math.round(Math.min(host.width, host.height) * 0.26)

    title: "Seamframe Idle"
    transientParent: host
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
           | Qt.WindowTransparentForInput | Qt.WindowDoesNotAcceptFocus
    color: "transparent"
    visible: active || content.opacity > 0
    width: Math.max(markSize, caption.implicitWidth) + 40
    height: markSize + caption.implicitHeight + 40
    x: host.x + (host.width - width) / 2
    y: host.y + (host.height - height) / 2

    Item {
        id: content
        anchors.fill: parent
        opacity: bi.active ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 600; easing.type: Easing.InOutQuad } }

        Image {
            id: mark
            anchors.horizontalCenter: parent.horizontalCenter
            y: 20
            width: bi.markSize
            height: bi.markSize
            source: "qrc:/qt/qml/Seamframe/assets/seamframe-mark-512.png"
            sourceSize: Qt.size(512, 512)
            fillMode: Image.PreserveAspectFit
            smooth: true
            mipmap: true
            opacity: 0.22

            // Slow "breathing", like a device on standby.
            SequentialAnimation on opacity {
                loops: Animation.Infinite
                running: bi.active
                NumberAnimation { to: 0.30; duration: 2200; easing.type: Easing.InOutSine }
                NumberAnimation { to: 0.16; duration: 2200; easing.type: Easing.InOutSine }
            }
        }
        Text {
            id: caption
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: mark.bottom
            anchors.topMargin: 8
            text: I18n.t("no_hdmi_signal")
            color: Theme.textDim
            opacity: 0.7
            font.family: Theme.fontFamily
            font.pixelSize: Math.max(13, Math.round(bi.markSize * 0.07))
            font.letterSpacing: 0.5
        }
    }
}
