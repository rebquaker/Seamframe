// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

import QtQuick
import QtQuick.Window
import Seamframe

// Main window. The video itself is drawn by Rust/wgpu into a native child surface that
// covers this window; the settings panel and overlays are separate top-level windows above it.
Window {
    id: win
    // Must stay constant (not translated): the native video surface finds this window by title.
    title: "Seamframe"
    width: 1280
    height: 720
    minimumWidth: 640
    minimumHeight: 360
    color: "black"
    visible: true

    property var settings: JSON.parse(ctl.settingsJson)
    property var stats: JSON.parse(ctl.statsJson)
    property var devices: JSON.parse(ctl.devicesJson)
    readonly property string statusText: ctl.statusText
    readonly property bool hasSignal: (stats.source_fps || 0) >= 1
    property bool cursorVisible: true

    Binding {
        target: I18n
        property: "lang"
        value: I18n.resolve(win.settings.language)
    }

    function setSetting(key, value) {
        ctl.setSetting(key, JSON.stringify(value))
    }
    function setSettings(obj) {
        ctl.setSetting("*", JSON.stringify(obj))
    }
    function toggleFullscreen() {
        win.visibility = (win.visibility === Window.FullScreen) ? Window.Windowed : Window.FullScreen
    }
    function togglePanel() {
        if (panel.visible && panel.shown)
            panel.close()
        else
            panel.open()
    }
    function refreshOnOpen() {
        ctl.refreshDevices()
    }
    function showCursor() {
        win.cursorVisible = true
        cursorTimer.restart()
    }
    // Flips a boolean setting and confirms it with a toast.
    function toggleSetting(key, labelKey, icon) {
        const v = !settings[key]
        setSetting(key, v)
        toast.show(icon, I18n.t(labelKey) + ": " + I18n.t(v ? "on" : "off"))
    }

    AppController {
        id: ctl
    }

    Component.onCompleted: {
        if (settings.start_fullscreen)
            win.visibility = Window.FullScreen
    }

    // Embed the native video surface once the window really exists.
    Timer {
        id: attachTimer
        interval: 150
        running: true
        repeat: true
        onTriggered: {
            if (ctl.attachVideo(win.title)) {
                running = false
                ctl.resizeVideo()
            }
        }
    }

    onWidthChanged: ctl.resizeVideo()
    onHeightChanged: ctl.resizeVideo()
    onVisibilityChanged: ctl.resizeVideo()
    onClosing: {
        panel.visible = false
        ctl.shutdown()
    }

    function handleKey(event) {
        switch (event.key) {
        case Qt.Key_F1:
        case Qt.Key_Tab:
        case Qt.Key_Menu:
            togglePanel(); event.accepted = true; break
        case Qt.Key_F11:
            toggleFullscreen(); event.accepted = true; break
        case Qt.Key_Return:
        case Qt.Key_Enter:
            if (event.modifiers & Qt.AltModifier) { toggleFullscreen(); event.accepted = true }
            break
        case Qt.Key_F2:
            toggleSetting("show_osd", "osd", Theme.icInfo); event.accepted = true; break
        case Qt.Key_F3: {
            const mode = settings.framegen_mode === 0 ? 2 : 0
            setSetting("framegen_mode", mode)
            toast.show(Theme.icBolt, I18n.t("framegen") + ": " + I18n.t(mode === 0 ? "fg_off_short" : "fg_motion_short"))
            event.accepted = true
            break
        }
        case Qt.Key_F4:
            if (!(event.modifiers & Qt.AltModifier)) {
                toggleSetting("show_motion_vectors", "motion_vectors", Theme.icEye); event.accepted = true
            }
            break
        case Qt.Key_C:
            toggleSetting("compare_split", "compare", Theme.icCompare); event.accepted = true; break
        case Qt.Key_M:
            toggleSetting("muted", "mute", Theme.icMute); event.accepted = true; break
        case Qt.Key_Escape:
            if (panel.visible) panel.close()
            else if (win.visibility === Window.FullScreen) win.visibility = Window.Windowed
            event.accepted = true
            break
        }
    }

    Item {
        anchors.fill: parent
        focus: true
        Keys.onPressed: (event) => win.handleKey(event)
    }

    // Mouse events reach this window because the video surface is hit-test transparent.
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: win.cursorVisible ? Qt.ArrowCursor : Qt.BlankCursor
        onPositionChanged: win.showCursor()
        onDoubleClicked: win.toggleFullscreen()
        onClicked: (mouse) => {
            win.showCursor()
            if (mouse.button === Qt.RightButton)
                win.togglePanel()
        }
    }

    Timer {
        id: cursorTimer
        interval: 2500
        running: true
        onTriggered: win.cursorVisible = panel.visible
    }

    // First-run hint once video is flowing.
    Timer {
        interval: 1500
        running: true
        onTriggered: if (win.hasSignal) toast.show(Theme.icKeyboard, I18n.t("hint_f1"))
    }

    SettingsPanel {
        id: panel
        host: win
        controller: ctl
    }
    Osd {
        host: win
    }
    NoSignal {
        host: win
        panel: panel
    }
    Toast {
        id: toast
        host: win
    }
    CompareBadge {
        host: win
        side: 0
    }
    CompareBadge {
        host: win
        side: 1
    }
}
