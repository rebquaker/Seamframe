// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

import QtQuick
import QtQuick.Window
import Seamframe

// Compact performance overlay (top-left). Transparent to input.
Window {
    id: osd
    required property var host

    readonly property var st: host.stats
    readonly property var s: host.settings
    readonly property real outFps: st.output_fps || 0
    readonly property color fpsColor: outFps >= 55 ? Theme.accent : (outFps >= 29 ? Theme.warn : Theme.danger)

    title: "Seamframe OSD"
    transientParent: host
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
           | Qt.WindowTransparentForInput | Qt.WindowDoesNotAcceptFocus
    color: "transparent"
    visible: host.visible && host.hasSignal && s.show_osd
    x: host.x + 16
    y: host.y + 16
    width: box.width
    height: box.height

    Rectangle {
        id: box
        width: row.implicitWidth + 28
        height: row.implicitHeight + 18
        radius: Theme.radius
        color: Theme.overlay
        border.color: Theme.border

        Row {
            id: row
            x: 14
            y: 9
            spacing: 14

            Column {
                spacing: 0
                Row {
                    spacing: 6
                    Rectangle {
                        width: 8
                        height: 8
                        radius: 4
                        color: osd.fpsColor
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        id: fpsText
                        text: osd.outFps.toFixed(0)
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 26
                        font.weight: Font.DemiBold
                    }
                    Text {
                        text: "fps"
                        color: Theme.textDim
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        anchors.baseline: fpsText.baseline
                    }
                }
                Text {
                    text: I18n.t("osd_source", (osd.st.source_fps || 0).toFixed(1))
                    color: Theme.textDim
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                }
            }

            Rectangle {
                width: 1
                height: row.height
                color: Theme.border
            }

            Column {
                spacing: 3
                anchors.verticalCenter: parent.verticalCenter
                Text {
                    text: (osd.st.source_width || 0) + "×" + (osd.st.source_height || 0) + "  →  "
                          + (osd.st.output_width || 0) + "×" + (osd.st.output_height || 0)
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                }
                Text {
                    text: [I18n.t("up_bilinear"), I18n.t("up_bicubic"), "FSR 1.0"][osd.s.upscale_mode]
                          + "  ·  " + I18n.t("framegen") + ": "
                          + [I18n.t("fg_off_short"), I18n.t("fg_blend_short"), I18n.t("fg_motion_short")][osd.s.framegen_mode]
                    color: Theme.textDim
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                }
                Text {
                    text: I18n.t("osd_generated", (osd.st.generated_fps || 0).toFixed(0))
                          + "  ·  " + (osd.st.frame_time_ms || 0).toFixed(2) + " ms"
                          + "  ·  " + I18n.t("audio_buffer") + " " + (osd.st.audio_buffer_ms || 0).toFixed(0) + " ms"
                          + "  ·  " + (osd.st.present_mode || "")
                    color: Theme.textMuted
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                }
            }
        }
    }
}
