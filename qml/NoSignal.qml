// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

import QtQuick
import QtQuick.Window
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import Seamframe

// Centred card shown while no frames arrive from the capture card. When frames arrive but
// carry no picture, BlankInput.qml shows the translucent logo instead.
Window {
    id: ns
    required property var host
    required property var panel

    title: "Seamframe Status"
    transientParent: host
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.WindowDoesNotAcceptFocus
    color: "transparent"
    visible: host.visible && !host.framesArriving
    width: 480
    height: card.height
    x: host.x + (host.width - width) / 2
    y: host.y + (host.height - height) / 2

    Material.theme: Material.Dark
    Material.accent: Theme.accent

    Rectangle {
        id: card
        width: parent.width
        height: col.implicitHeight + 56
        radius: 18
        color: Theme.surface
        border.color: Theme.border

        ColumnLayout {
            id: col
            x: 28
            y: 28
            width: parent.width - 56
            spacing: 12

            Rectangle {
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: 64
                implicitHeight: 64
                radius: 32
                color: Theme.warnSoft
                Text {
                    anchors.centerIn: parent
                    text: Theme.icVideo
                    font.family: Theme.iconFamily
                    font.pixelSize: 26
                    color: Theme.warn
                }
                SequentialAnimation on opacity {
                    loops: Animation.Infinite
                    running: ns.visible
                    NumberAnimation { to: 0.45; duration: 900; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 1.0; duration: 900; easing.type: Easing.InOutSine }
                }
            }
            Text {
                Layout.alignment: Qt.AlignHCenter
                text: I18n.t("waiting_signal")
                color: Theme.text
                font.family: Theme.fontFamily
                font.pixelSize: 20
                font.weight: Font.DemiBold
            }
            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: I18n.status(ns.host.statusText)
                color: Theme.textDim
                font.family: Theme.fontFamily
                font.pixelSize: 13
            }
            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: I18n.t("nosignal_tips")
                color: Theme.textMuted
                font.family: Theme.fontFamily
                font.pixelSize: 12
            }
            Button {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: 4
                highlighted: true
                text: I18n.t("open_settings") + "  (F1)"
                onClicked: ns.panel.open()
            }
        }
    }
}
