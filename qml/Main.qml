// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

import QtQuick
import QtQuick.Window
import QtQuick.Controls
import Seamframe

// Main window. The video itself is drawn by Rust/wgpu into a native child surface that
// covers this window; the settings panel and OSD are separate top-level windows above it.
Window {
    id: win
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
    property bool cursorVisible: true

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
        if (panel.visible) {
            panel.close()
        } else {
            panel.open()
        }
    }
    function refreshOnOpen() {
        ctl.refreshDevices()
    }
    function showCursor() {
        win.cursorVisible = true
        cursorTimer.restart()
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
        osd.visible = false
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
            if (event.modifiers & Qt.AltModifier) { toggleFullscreen(); event.accepted = true }
            break
        case Qt.Key_F2:
            setSetting("show_osd", !settings.show_osd); event.accepted = true; break
        case Qt.Key_F3:
            setSetting("framegen_mode", settings.framegen_mode === 0 ? 2 : 0); event.accepted = true; break
        case Qt.Key_F4:
            if (!(event.modifiers & Qt.AltModifier)) {
                setSetting("show_motion_vectors", !settings.show_motion_vectors); event.accepted = true
            }
            break
        case Qt.Key_C:
            setSetting("compare_split", !settings.compare_split); event.accepted = true; break
        case Qt.Key_M:
            setSetting("muted", !settings.muted); event.accepted = true; break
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

    SettingsPanel {
        id: panel
        host: win
        controller: ctl
    }

    Osd {
        id: osd
        host: win
        controller: ctl
    }
}
