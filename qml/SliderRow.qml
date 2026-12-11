// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Seamframe

// Labelled slider. `value` comes from the settings; `moved(v)` is emitted on user changes.
// When `defaultValue` is set, a reset button appears while the value differs from it.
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
    property string zeroText: ""
    property string hint: ""
    property real defaultValue: NaN
    signal moved(real v)

    Layout.fillWidth: true
    spacing: 2

    onValueChanged: if (!slider.pressed) slider.value = value
    Component.onCompleted: slider.value = value

    RowLayout {
        Layout.fillWidth: true
        spacing: 6
        Text {
            text: root.label
            color: Theme.text
            font.family: Theme.fontFamily
            font.pixelSize: 13
            Layout.fillWidth: true
            elide: Text.ElideRight
        }
        Text {
            id: resetBtn
            visible: !isNaN(root.defaultValue) && Math.abs(slider.value - root.defaultValue) > root.stepSize / 2
            text: Theme.icRefresh
            font.family: Theme.iconFamily
            font.pixelSize: 11
            color: resetArea.containsMouse ? Theme.accent : Theme.textMuted
            MouseArea {
                id: resetArea
                anchors.fill: parent
                anchors.margins: -4
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    slider.value = root.defaultValue
                    root.moved(root.defaultValue)
                }
            }
        }
        Rectangle {
            radius: 6
            color: Theme.surfaceHi
            implicitWidth: valueText.implicitWidth + 14
            implicitHeight: valueText.implicitHeight + 4
            Text {
                id: valueText
                anchors.centerIn: parent
                text: (root.zeroText.length > 0 && slider.value === 0)
                      ? root.zeroText
                      : (slider.value * root.displayScale).toFixed(root.decimals) + root.suffix
                color: Theme.textDim
                font.family: Theme.monoFamily
                font.pixelSize: 12
            }
        }
    }
    Slider {
        id: slider
        Layout.fillWidth: true
        Layout.topMargin: -6
        Layout.bottomMargin: -6
        from: root.from
        to: root.to
        stepSize: root.stepSize
        onMoved: root.moved(value)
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
