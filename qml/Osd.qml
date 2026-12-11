// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

import QtQuick
import QtQuick.Window

// Small on-screen statistics overlay (top-left). Transparent to input.
Window {
    id: osd
    required property var host
    required property var controller

    readonly property var st: host.stats
    readonly property bool noSignal: !st.source_fps || st.source_fps < 1

    title: "Seamframe OSD"
    transientParent: host
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
           | Qt.WindowTransparentForInput | Qt.WindowDoesNotAcceptFocus
    color: "transparent"
    visible: host.visible && (host.settings.show_osd || noSignal)
    x: host.x + 16
    y: host.y + 16
    width: box.width
    height: box.height

    Rectangle {
        id: box
        width: col.implicitWidth + 24
        height: col.implicitHeight + 16
        radius: 8
        color: "#B0101418"
        border.color: "#30FFFFFF"

        Column {
            id: col
            x: 12
            y: 8
            spacing: 2

            Text {
                visible: osd.noSignal
                text: "Sem sinal - " + osd.controller.statusText
                color: "#FFB74D"
                font.pixelSize: 15
                font.bold: true
                width: Math.min(implicitWidth, 640)
                wrapMode: Text.Wrap
            }
            Text {
                visible: !osd.noSignal
                color: "#3DDC84"
                font.pixelSize: 18
                font.bold: true
                text: (osd.st.output_fps || 0).toFixed(0) + " fps"
                      + "  <font color='#9AA0A6' size='2'>(fonte " + (osd.st.source_fps || 0).toFixed(1)
                      + " | gerados " + (osd.st.generated_fps || 0).toFixed(0) + ")</font>"
                textFormat: Text.RichText
            }
            Text {
                visible: !osd.noSignal
                color: "#E8EAED"
                font.pixelSize: 12
                text: (osd.st.source_width || 0) + "x" + (osd.st.source_height || 0) + " -> "
                      + (osd.st.output_width || 0) + "x" + (osd.st.output_height || 0)
                      + "  |  " + ["Bilinear", "Bicubico", "FSR 1.0"][osd.host.settings.upscale_mode]
                      + "  |  FG: " + ["off", "blend", "motion"][osd.host.settings.framegen_mode]
            }
            Text {
                visible: !osd.noSignal
                color: "#9AA0A6"
                font.pixelSize: 11
                text: "GPU " + (osd.st.frame_time_ms || 0).toFixed(2) + " ms (cpu)  |  atraso ritmo "
                      + (osd.st.pacing_delay_ms || 0).toFixed(0) + " ms  |  audio buf "
                      + (osd.st.audio_buffer_ms || 0).toFixed(0) + " ms  |  " + (osd.st.present_mode || "")
            }
            Text {
                visible: !osd.noSignal && osd.host.settings.compare_split
                color: "#FFD54F"
                font.pixelSize: 12
                font.bold: true
                text: "COMPARADOR:  esquerda = RAW (sem processamento)  |  direita = processado"
            }
            Text {
                color: "#6F757B"
                font.pixelSize: 10
                text: "F1/botao direito: painel   F11/duplo clique: tela cheia   F2: OSD   F3: framegen   C: comparar   M: mudo"
            }
        }
    }
}
