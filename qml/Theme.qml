// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

pragma Singleton
import QtQuick

// Central design tokens (colours, sizes, icon glyphs) shared by every window.
QtObject {
    // Surfaces
    readonly property color bg: "#0E1114"
    readonly property color rail: "#0A0C0F"
    readonly property color surface: "#161B20"
    readonly property color surfaceHi: "#1F262D"
    readonly property color border: "#262D34"
    readonly property color overlay: "#D90E1114"

    // Text
    readonly property color text: "#E8EAED"
    readonly property color textDim: "#9AA0A6"
    readonly property color textMuted: "#6B7178"

    // Accents
    readonly property color accent: "#3DDC84"
    readonly property color accentSoft: "#263DDC84"
    readonly property color warn: "#FFB74D"
    readonly property color warnSoft: "#26FFB74D"
    readonly property color danger: "#EF5350"

    // Shape and type
    readonly property int radius: 12
    readonly property int radiusSmall: 8
    readonly property string fontFamily: "Segoe UI"
    readonly property string monoFamily: "Consolas"
    // Present on Windows 10 and 11.
    readonly property string iconFamily: "Segoe MDL2 Assets"

    // Icon glyphs (Segoe MDL2 Assets)
    readonly property string icVideo: ""
    readonly property string icVolume: ""
    readonly property string icMute: ""
    readonly property string icBolt: ""
    readonly property string icImage: ""
    readonly property string icDisplay: ""
    readonly property string icSettings: ""
    readonly property string icClose: ""
    readonly property string icRefresh: ""
    readonly property string icFullscreen: ""
    readonly property string icPower: ""
    readonly property string icGlobe: ""
    readonly property string icKeyboard: ""
    readonly property string icInfo: ""
    readonly property string icWarning: ""
    readonly property string icCompare: ""
    readonly property string icEye: ""
    readonly property string icSpeed: ""
    readonly property string icStar: ""
    readonly property string icUpdate: "\uE896"
    readonly property string icLeaf: ""
}
