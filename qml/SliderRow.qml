// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Labelled slider. `value` comes from the settings; `moved(v)` is emitted on user changes.
ColumnLayout {
    id: root
    property string label
    property real value
    property real from: 0
    property real to: 1
    property real stepSize: 0.01
    property int decimals: 2
    property string suffix: ""
    property real displayScale: 1
    property string hint: ""
    signal moved(real v)

    Layout.fillWidth: true
    spacing: 0

    onValueChanged: if (!slider.pressed) slider.value = value
    Component.onCompleted: slider.value = value

    RowLayout {
        Layout.fillWidth: true
        Text {
            text: root.label
            color: "#E8EAED"
            font.pixelSize: 13
            Layout.fillWidth: true
        }
        Text {
            text: (slider.value * root.displayScale).toFixed(root.decimals) + root.suffix
            color: "#9AA0A6"
            font.pixelSize: 12
            font.family: "Consolas"
        }
    }
    Slider {
        id: slider
        Layout.fillWidth: true
        from: root.from
        to: root.to
        stepSize: root.stepSize
        onMoved: root.moved(value)
    }
    Text {
        visible: root.hint.length > 0
        text: root.hint
        color: "#6F757B"
        font.pixelSize: 11
        wrapMode: Text.Wrap
        Layout.fillWidth: true
    }
}
