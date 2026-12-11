// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window
import Seamframe

// Performance overlay: a thin horizontal strip across the top of the video.
// Transparent to input.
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
    x: host.x
    y: host.y
    width: host.width
    height: 28

    // One "label value" entry of the strip.
    component OsdItem: Row {
        id: it
        property string label
        property string value
        property color valueColor: Theme.text
        spacing: 5
        Text {
            visible: it.label.length > 0
            text: it.label
            color: Theme.textMuted
            font.family: Theme.fontFamily
            font.pixelSize: 11
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            text: it.value
            color: it.valueColor
            font.family: Theme.fontFamily
            font.pixelSize: 12
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    component Sep: Rectangle {
        width: 1
        height: 12
        color: Theme.border
    }

    Rectangle {
        anchors.fill: parent
        color: "#B30E1114"

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 1
            color: "#33FFFFFF"
        }

        // Left: output rate and frame generation.
        Row {
            anchors.left: parent.left
            anchors.leftMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            spacing: 12

            Row {
                spacing: 6
                anchors.verticalCenter: parent.verticalCenter
                Rectangle {
                    width: 7
                    height: 7
                    radius: 3.5
                    color: osd.fpsColor
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: osd.outFps.toFixed(0) + " fps"
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            Sep { anchors.verticalCenter: parent.verticalCenter }
            OsdItem {
                anchors.verticalCenter: parent.verticalCenter
                label: I18n.t("perf_source")
                value: (osd.st.source_fps || 0).toFixed(1) + " fps"
            }
            Sep { anchors.verticalCenter: parent.verticalCenter }
            OsdItem {
                anchors.verticalCenter: parent.verticalCenter
                label: I18n.t("framegen")
                value: [I18n.t("fg_off_short"), I18n.t("fg_blend_short"), I18n.t("fg_motion_short")][osd.s.framegen_mode]
                       + (osd.s.framegen_mode > 0 ? "  " + I18n.t("osd_generated", (osd.st.generated_fps || 0).toFixed(0)) : "")
                valueColor: osd.s.framegen_mode > 0 ? Theme.accent : Theme.textDim
            }
        }

        // Right: resolution, scaler and timings.
        Row {
            anchors.right: parent.right
            anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            spacing: 12

            OsdItem {
                anchors.verticalCenter: parent.verticalCenter
                value: (osd.st.source_width || 0) + "×" + (osd.st.source_height || 0) + " → "
                       + (osd.st.output_width || 0) + "×" + (osd.st.output_height || 0)
            }
            Sep { anchors.verticalCenter: parent.verticalCenter }
            OsdItem {
                anchors.verticalCenter: parent.verticalCenter
                value: [I18n.t("up_bilinear"), I18n.t("up_bicubic"), "FSR 1.0"][osd.s.upscale_mode]
                valueColor: Theme.textDim
            }
            Sep { anchors.verticalCenter: parent.verticalCenter }
            OsdItem {
                anchors.verticalCenter: parent.verticalCenter
                label: "GPU"
                value: (osd.st.frame_time_ms || 0).toFixed(1) + " ms"
                valueColor: Theme.textDim
            }
            Sep { anchors.verticalCenter: parent.verticalCenter }
            OsdItem {
                anchors.verticalCenter: parent.verticalCenter
                label: I18n.t("audio_buffer")
                value: (osd.st.audio_buffer_ms || 0).toFixed(0) + " ms"
                valueColor: Theme.textDim
            }
            Sep { anchors.verticalCenter: parent.verticalCenter }
            OsdItem {
                anchors.verticalCenter: parent.verticalCenter
                value: osd.st.present_mode || ""
                valueColor: Theme.textMuted
            }
        }
    }
}
