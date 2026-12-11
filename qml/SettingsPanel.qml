// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import Seamframe

// Settings panel: separate top-level window docked on the right of the main window,
// with a navigation rail, quick presets and grouped cards.
Window {
    id: panel
    required property var host
    required property var controller

    readonly property var s: host.settings
    readonly property var st: host.stats
    readonly property var dev: host.devices
    property int page: 0
    property bool shown: false
    property bool resetArmed: false

    title: "Seamframe Settings"
    transientParent: host
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    color: Theme.bg
    visible: false
    width: 580
    height: Math.max(520, host.height - 48)
    x: host.x + host.width - width - 24
    y: host.y + 24

    Material.theme: Material.Dark
    Material.accent: Theme.accent
    Material.background: Theme.surface

    function open() {
        host.refreshOnOpen()
        closeTimer.stop()
        visible = true
        shown = true
        requestActivate()
    }
    function close() {
        shown = false
        resetArmed = false
        closeTimer.restart()
    }
    function set(k, v) { host.setSetting(k, v) }

    function indexOfName(list, name) {
        if (!list || !name) return 0
        const i = list.indexOf(name)
        return i < 0 ? 0 : i + 1
    }
    function formatIndex() {
        const f = dev.formats || []
        if (!s.video_width) return 0
        for (let i = 0; i < f.length; i++) {
            if (f[i].width === s.video_width && f[i].height === s.video_height
                    && Math.abs(f[i].fps - s.video_fps) < 0.6 && f[i].subtype === s.video_subtype)
                return i + 1
        }
        return 0
    }

    readonly property var pages: [
        { icon: Theme.icVideo, key: "nav_video" },
        { icon: Theme.icVolume, key: "nav_audio" },
        { icon: Theme.icBolt, key: "nav_framegen" },
        { icon: Theme.icImage, key: "nav_image" },
        { icon: Theme.icDisplay, key: "nav_display" },
        { icon: Theme.icSettings, key: "nav_general" }
    ]

    readonly property var presets: [
        { key: "preset_latency", icon: Theme.icBolt,
          values: { framegen_mode: 0, present_mode: 1, pacing_buffer_ms: 0, upscale_mode: 2,
                    sharpness: 0.3, denoise: 0.1, deband: 0 } },
        { key: "preset_balanced", icon: Theme.icSettings,
          values: { framegen_mode: 2, framegen_quality: 1, present_mode: 0, pacing_buffer_ms: 6,
                    upscale_mode: 2, sharpness: 0.35, denoise: 0.15, deband: 0 } },
        { key: "preset_quality", icon: Theme.icStar,
          values: { framegen_mode: 2, framegen_quality: 2, present_mode: 0, pacing_buffer_ms: 10,
                    upscale_mode: 2, sharpness: 0.5, denoise: 0.25, deband: 0.25 } },
        { key: "preset_light", icon: Theme.icLeaf,
          values: { framegen_mode: 2, framegen_quality: 0, present_mode: 0, pacing_buffer_ms: 6,
                    upscale_mode: 1, sharpness: 0.2, denoise: 0, deband: 0 } }
    ]
    function presetActive(p) {
        for (const k in p.values) {
            if (Math.abs(s[k] - p.values[k]) > 0.001) return false
        }
        return true
    }

    Timer {
        id: closeTimer
        interval: 170
        onTriggered: {
            panel.visible = false
            panel.host.requestActivate()
        }
    }
    Timer {
        id: resetDisarm
        interval: 3000
        onTriggered: panel.resetArmed = false
    }

    // ---- small inline building blocks ------------------------------------------------
    component Page: ScrollView {
        id: pageView
        default property alias cards: pageCol.data
        clip: true
        contentWidth: availableWidth
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        ColumnLayout {
            id: pageCol
            x: 18
            width: pageView.availableWidth - 36
            spacing: 14
            Item { implicitHeight: 4 }
        }
    }

    component StatTile: Rectangle {
        id: tile
        property string label
        property string value
        property string unit
        Layout.fillWidth: true
        implicitHeight: 64
        radius: Theme.radiusSmall
        color: Theme.surfaceHi
        Column {
            anchors.left: parent.left
            anchors.leftMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Text {
                text: tile.label
                color: Theme.textMuted
                font.family: Theme.fontFamily
                font.pixelSize: 11
            }
            Row {
                spacing: 4
                Text {
                    id: tileValue
                    text: tile.value
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 20
                    font.weight: Font.DemiBold
                }
                Text {
                    text: tile.unit
                    color: Theme.textDim
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    anchors.baseline: tileValue.baseline
                }
            }
        }
    }

    component InfoLine: RowLayout {
        id: line
        property string label
        property string value
        Layout.fillWidth: true
        spacing: 12
        Text {
            text: line.label
            color: Theme.textMuted
            font.family: Theme.fontFamily
            font.pixelSize: 12
            Layout.preferredWidth: 90
            Layout.alignment: Qt.AlignTop
        }
        Text {
            text: line.value
            color: Theme.textDim
            font.family: Theme.fontFamily
            font.pixelSize: 12
            Layout.fillWidth: true
            wrapMode: Text.WrapAnywhere
        }
    }

    component KeyRow: RowLayout {
        id: kr
        property string keys
        property string label
        Layout.fillWidth: true
        spacing: 12
        Rectangle {
            Layout.preferredWidth: 110
            implicitHeight: 24
            radius: 6
            color: Theme.surfaceHi
            border.color: Theme.border
            Text {
                anchors.centerIn: parent
                text: kr.keys
                color: Theme.text
                font.family: Theme.monoFamily
                font.pixelSize: 11
            }
        }
        Text {
            text: kr.label
            color: Theme.textDim
            font.family: Theme.fontFamily
            font.pixelSize: 12
            Layout.fillWidth: true
            wrapMode: Text.Wrap
        }
    }

    // ---- content ---------------------------------------------------------------------
    Item {
        id: root
        anchors.fill: parent
        focus: true
        opacity: panel.shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 160 } }
        transform: Translate {
            x: panel.shown ? 0 : 36
            Behavior on x { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
        }

        Keys.onPressed: (event) => {
            if (event.key === Qt.Key_Escape || event.key === Qt.Key_F1 || event.key === Qt.Key_Tab) {
                panel.close(); event.accepted = true
            } else {
                panel.host.handleKey(event)
            }
        }

        Rectangle {
            anchors.fill: parent
            color: "transparent"
            border.color: Theme.border
            radius: 4
            z: 10
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            // ---- header
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 72
                color: Theme.surface
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 18
                    anchors.rightMargin: 10
                    spacing: 12
                    Image {
                        Layout.preferredWidth: 38
                        Layout.preferredHeight: 38
                        source: "qrc:/qt/qml/Seamframe/assets/seamframe-256.png"
                        sourceSize: Qt.size(76, 76)
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                        mipmap: true
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3
                        RowLayout {
                            spacing: 8
                            Text {
                                text: "Seamframe"
                                color: Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 18
                                font.weight: Font.DemiBold
                            }
                            Text {
                                text: "v" + panel.controller.appVersion
                                color: Theme.textMuted
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                Layout.alignment: Qt.AlignBaseline
                            }
                            // Discreet "new version" pill; opens the General page.
                            AbstractButton {
                                id: updatePill
                                visible: panel.host.updateAvailable
                                implicitHeight: 18
                                implicitWidth: pillText.implicitWidth + 14
                                Accessible.name: I18n.t("update_pill", panel.host.updateInfo.latest)
                                onClicked: panel.page = panel.pages.length - 1
                                background: Rectangle {
                                    radius: 9
                                    color: updatePill.hovered ? Theme.accent : Theme.accentSoft
                                }
                                contentItem: Text {
                                    id: pillText
                                    text: I18n.t("update_pill", panel.host.updateInfo.latest)
                                    color: updatePill.hovered ? Theme.bg : Theme.accent
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }
                        }
                        Rectangle {
                            radius: 10
                            implicitHeight: 20
                            implicitWidth: chipRow.implicitWidth + 16
                            color: panel.host.hasSignal ? Theme.accentSoft : Theme.warnSoft
                            Row {
                                id: chipRow
                                anchors.centerIn: parent
                                spacing: 6
                                Rectangle {
                                    width: 6
                                    height: 6
                                    radius: 3
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: panel.host.hasSignal ? Theme.accent : Theme.warn
                                }
                                Text {
                                    text: panel.host.hasSignal
                                          ? (panel.st.source_width + "×" + panel.st.source_height + "  ·  "
                                             + (panel.st.source_fps || 0).toFixed(1) + " → "
                                             + (panel.st.output_fps || 0).toFixed(0) + " fps")
                                          : I18n.t(panel.host.inputBlank ? "no_hdmi_signal" : "no_signal")
                                    color: panel.host.hasSignal ? Theme.accent : Theme.warn
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                }
                            }
                        }
                    }
                    ToolButton {
                        contentItem: Text {
                            text: Theme.icClose
                            font.family: Theme.iconFamily
                            font.pixelSize: 12
                            color: Theme.textDim
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                        onClicked: panel.close()
                    }
                }
            }

            // ---- presets
            ColumnLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 18
                Layout.rightMargin: 18
                Layout.topMargin: 14
                Layout.bottomMargin: 14
                spacing: 8
                Text {
                    text: I18n.t("presets")
                    color: Theme.textMuted
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    font.capitalization: Font.AllUppercase
                    font.letterSpacing: 1
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Repeater {
                        model: panel.presets
                        PresetButton {
                            required property var modelData
                            icon: modelData.icon
                            text: I18n.t(modelData.key)
                            active: panel.presetActive(modelData)
                            onClicked: panel.host.setSettings(modelData.values)
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: Theme.border
            }

            // ---- body: rail + pages
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                Rectangle {
                    Layout.fillHeight: true
                    implicitWidth: 84
                    color: Theme.rail
                    Column {
                        anchors.fill: parent
                        anchors.topMargin: 8
                        Repeater {
                            model: panel.pages
                            NavButton {
                                required property var modelData
                                required property int index
                                width: 84
                                icon: modelData.icon
                                text: I18n.t(modelData.key)
                                selected: panel.page === index
                                onClicked: panel.page = index
                            }
                        }
                    }
                }

                StackLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    currentIndex: panel.page

                    // ======================================================== VIDEO
                    Page {
                        Card {
                            title: I18n.t("card_capture")
                            icon: Theme.icVideo
                            ComboRow {
                                label: I18n.t("device")
                                model: [I18n.t("auto_detect")].concat(panel.dev.video || [])
                                currentIndex: panel.indexOfName(panel.dev.video, panel.s.video_device)
                                onActivated: (i) => panel.set("video_device", i === 0 ? "" : panel.dev.video[i - 1])
                            }
                            ComboRow {
                                label: I18n.t("format")
                                model: [I18n.t("auto_format")].concat((panel.dev.formats || []).map(f => f.label))
                                currentIndex: panel.formatIndex()
                                hint: I18n.t("format_hint")
                                onActivated: (i) => {
                                    if (i === 0) {
                                        panel.host.setSettings({ video_width: 0, video_height: 0, video_fps: 0, video_subtype: "" })
                                    } else {
                                        const f = panel.dev.formats[i - 1]
                                        panel.host.setSettings({ video_width: f.width, video_height: f.height,
                                                                 video_fps: f.fps, video_subtype: f.subtype })
                                    }
                                }
                            }
                            Button {
                                flat: true
                                text: I18n.t("refresh_devices")
                                onClicked: panel.controller.refreshDevices()
                            }
                        }
                        Card {
                            title: I18n.t("card_color")
                            icon: Theme.icImage
                            ComboRow {
                                label: I18n.t("color_range")
                                model: [I18n.t("auto"), I18n.t("range_limited"), I18n.t("range_full")]
                                currentIndex: panel.s.color_range
                                hint: I18n.t("color_range_hint")
                                onActivated: (i) => panel.set("color_range", i)
                            }
                            ComboRow {
                                label: I18n.t("color_matrix")
                                model: [I18n.t("auto"), "BT.709 (HD)", "BT.601 (SD)"]
                                currentIndex: panel.s.color_matrix
                                onActivated: (i) => panel.set("color_matrix", i)
                            }
                        }
                        Card {
                            title: I18n.t("card_status")
                            icon: Theme.icInfo
                            InfoLine { label: I18n.t("status_device"); value: panel.st.capture_device || "-" }
                            InfoLine { label: I18n.t("status_format"); value: panel.st.capture_format || "-" }
                            InfoLine { label: I18n.t("status_gpu"); value: panel.st.gpu_name || "-" }
                            InfoLine { label: I18n.t("status_state"); value: I18n.status(panel.host.statusText) }
                        }
                    }

                    // ======================================================== AUDIO
                    Page {
                        Card {
                            title: I18n.t("card_audio")
                            icon: Theme.icVolume
                            SwitchRow {
                                label: I18n.t("audio_enabled")
                                checked: panel.s.audio_enabled
                                onToggled: (on) => panel.set("audio_enabled", on)
                            }
                            ComboRow {
                                label: I18n.t("audio_input")
                                model: [I18n.t("auto")].concat(panel.dev.audio_in || [])
                                currentIndex: panel.indexOfName(panel.dev.audio_in, panel.s.audio_input)
                                hint: I18n.t("audio_input_hint")
                                onActivated: (i) => panel.set("audio_input", i === 0 ? "" : panel.dev.audio_in[i - 1])
                            }
                            ComboRow {
                                label: I18n.t("audio_output")
                                model: [I18n.t("system_default")].concat(panel.dev.audio_out || [])
                                currentIndex: panel.indexOfName(panel.dev.audio_out, panel.s.audio_output)
                                onActivated: (i) => panel.set("audio_output", i === 0 ? "" : panel.dev.audio_out[i - 1])
                            }
                        }
                        Card {
                            title: I18n.t("card_levels")
                            icon: Theme.icSettings
                            SliderRow {
                                label: I18n.t("volume")
                                from: 0; to: 2; stepSize: 0.01
                                displayScale: 100; decimals: 0; suffix: "%"
                                defaultValue: 1
                                value: panel.s.volume
                                onMoved: (v) => panel.set("volume", v)
                            }
                            SwitchRow {
                                label: I18n.t("mute_label")
                                checked: panel.s.muted
                                onToggled: (on) => panel.set("muted", on)
                            }
                            SliderRow {
                                label: I18n.t("audio_delay")
                                from: 0; to: 300; stepSize: 1; decimals: 0; suffix: " ms"
                                defaultValue: 0
                                value: panel.s.audio_delay_ms
                                hint: I18n.t("audio_delay_hint")
                                onMoved: (v) => panel.set("audio_delay_ms", v)
                            }
                        }
                        Card {
                            title: I18n.t("card_status")
                            icon: Theme.icInfo
                            InfoLine { label: I18n.t("status_state"); value: I18n.audio(panel.st.audio_status) }
                            InfoLine { label: I18n.t("audio_buffer"); value: (panel.st.audio_buffer_ms || 0).toFixed(0) + " ms" }
                        }
                    }

                    // ======================================================== FRAMEGEN
                    Page {
                        Card {
                            title: I18n.t("card_performance")
                            icon: Theme.icSpeed
                            GridLayout {
                                Layout.fillWidth: true
                                columns: 2
                                rowSpacing: 8
                                columnSpacing: 8
                                StatTile { label: I18n.t("perf_source"); value: (panel.st.source_fps || 0).toFixed(1); unit: "fps" }
                                StatTile { label: I18n.t("perf_output"); value: (panel.st.output_fps || 0).toFixed(1); unit: "fps" }
                                StatTile { label: I18n.t("perf_generated"); value: (panel.st.generated_fps || 0).toFixed(0); unit: "" }
                                StatTile { label: I18n.t("perf_delay"); value: (panel.st.pacing_delay_ms || 0).toFixed(1); unit: "ms" }
                            }
                        }
                        Card {
                            title: I18n.t("card_framegen")
                            icon: Theme.icBolt
                            ComboRow {
                                label: I18n.t("fg_mode")
                                model: [I18n.t("fg_off"), I18n.t("fg_blend"), I18n.t("fg_motion")]
                                currentIndex: panel.s.framegen_mode
                                hint: I18n.t("fg_mode_hint")
                                onActivated: (i) => panel.set("framegen_mode", i)
                            }
                            ComboRow {
                                label: I18n.t("fg_quality")
                                model: [I18n.t("q_fast"), I18n.t("q_balanced"), I18n.t("q_quality")]
                                currentIndex: panel.s.framegen_quality
                                onActivated: (i) => panel.set("framegen_quality", i)
                            }
                            SliderRow {
                                label: I18n.t("pacing")
                                from: 0; to: 50; stepSize: 1; decimals: 0; suffix: " ms"
                                defaultValue: 6
                                value: panel.s.pacing_buffer_ms
                                hint: I18n.t("pacing_hint")
                                onMoved: (v) => panel.set("pacing_buffer_ms", v)
                            }
                            SwitchRow {
                                label: I18n.t("motion_vectors_label")
                                checked: panel.s.show_motion_vectors
                                onToggled: (on) => panel.set("show_motion_vectors", on)
                            }
                        }
                        Card {
                            title: I18n.t("card_tech")
                            icon: Theme.icInfo
                            Text {
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                text: I18n.t("fg_note")
                                color: Theme.textDim
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                lineHeight: 1.2
                            }
                        }
                    }

                    // ======================================================== IMAGE
                    Page {
                        Card {
                            title: I18n.t("card_compare")
                            icon: Theme.icCompare
                            SwitchRow {
                                label: I18n.t("compare_label")
                                description: I18n.t("compare_desc")
                                checked: panel.s.compare_split
                                onToggled: (on) => panel.set("compare_split", on)
                            }
                        }
                        Card {
                            title: I18n.t("card_scaling")
                            icon: Theme.icFullscreen
                            ComboRow {
                                label: I18n.t("upscaler")
                                model: [I18n.t("up_bilinear"), I18n.t("up_bicubic"), I18n.t("up_fsr")]
                                currentIndex: panel.s.upscale_mode
                                onActivated: (i) => panel.set("upscale_mode", i)
                            }
                            SliderRow {
                                label: I18n.t("sharpness")
                                defaultValue: 0.35
                                value: panel.s.sharpness
                                onMoved: (v) => panel.set("sharpness", v)
                            }
                        }
                        Card {
                            title: I18n.t("card_cleanup")
                            icon: Theme.icEye
                            SliderRow {
                                label: I18n.t("denoise")
                                defaultValue: 0.15
                                value: panel.s.denoise
                                onMoved: (v) => panel.set("denoise", v)
                            }
                            SliderRow {
                                label: I18n.t("deband")
                                defaultValue: 0
                                value: panel.s.deband
                                onMoved: (v) => panel.set("deband", v)
                            }
                        }
                        Card {
                            title: I18n.t("card_color_adjust")
                            icon: Theme.icImage
                            SliderRow {
                                label: I18n.t("brightness")
                                from: -0.5; to: 0.5; defaultValue: 0
                                value: panel.s.brightness
                                onMoved: (v) => panel.set("brightness", v)
                            }
                            SliderRow {
                                label: I18n.t("contrast")
                                from: 0.5; to: 2; defaultValue: 1
                                value: panel.s.contrast
                                onMoved: (v) => panel.set("contrast", v)
                            }
                            SliderRow {
                                label: I18n.t("saturation")
                                from: 0; to: 2; defaultValue: 1
                                value: panel.s.saturation
                                onMoved: (v) => panel.set("saturation", v)
                            }
                            SliderRow {
                                label: I18n.t("vibrance")
                                from: -1; to: 1; defaultValue: 0
                                value: panel.s.vibrance
                                onMoved: (v) => panel.set("vibrance", v)
                            }
                            SliderRow {
                                label: I18n.t("gamma")
                                from: 0.5; to: 2; defaultValue: 1
                                value: panel.s.gamma
                                onMoved: (v) => panel.set("gamma", v)
                            }
                            Button {
                                flat: true
                                text: I18n.t("reset_color")
                                onClicked: panel.host.setSettings({ brightness: 0, contrast: 1, saturation: 1, vibrance: 0, gamma: 1 })
                            }
                        }
                    }

                    // ======================================================== DISPLAY
                    Page {
                        Card {
                            title: I18n.t("card_display")
                            icon: Theme.icDisplay
                            ComboRow {
                                label: I18n.t("scale")
                                model: [I18n.t("scale_fit"), I18n.t("scale_stretch"), I18n.t("scale_fill"), I18n.t("scale_integer")]
                                currentIndex: panel.s.scale_mode
                                onActivated: (i) => panel.set("scale_mode", i)
                            }
                            ComboRow {
                                label: I18n.t("sync")
                                model: [I18n.t("sync_vsync"), I18n.t("sync_mailbox"), I18n.t("sync_immediate")]
                                currentIndex: panel.s.present_mode
                                onActivated: (i) => panel.set("present_mode", i)
                            }
                            SliderRow {
                                label: I18n.t("fps_limit")
                                from: 0; to: 240; stepSize: 1; decimals: 0
                                zeroText: I18n.t("unlimited")
                                defaultValue: 0
                                value: panel.s.fps_limit
                                onMoved: (v) => panel.set("fps_limit", Math.round(v))
                            }
                        }
                        Card {
                            title: I18n.t("card_window")
                            icon: Theme.icFullscreen
                            SwitchRow {
                                label: I18n.t("start_fullscreen")
                                checked: panel.s.start_fullscreen
                                onToggled: (on) => panel.set("start_fullscreen", on)
                            }
                            RowLayout {
                                spacing: 8
                                Button {
                                    text: I18n.t("fullscreen_btn")
                                    onClicked: panel.host.toggleFullscreen()
                                }
                                Button {
                                    text: I18n.t("quit")
                                    flat: true
                                    onClicked: panel.host.close()
                                }
                            }
                        }
                    }

                    // ======================================================== GENERAL
                    Page {
                        Card {
                            title: I18n.t("card_language")
                            icon: Theme.icGlobe
                            ComboRow {
                                label: I18n.t("language")
                                model: I18n.languages.map(l => l.code === "" ? I18n.t("lang_auto") : l.name)
                                currentIndex: Math.max(0, I18n.languages.findIndex(l => l.code === (panel.s.language || "")))
                                onActivated: (i) => panel.set("language", I18n.languages[i].code)
                            }
                        }
                        Card {
                            title: I18n.t("card_overlay")
                            icon: Theme.icInfo
                            SwitchRow {
                                label: I18n.t("show_osd")
                                checked: panel.s.show_osd
                                onToggled: (on) => panel.set("show_osd", on)
                            }
                        }
                        Card {
                            title: I18n.t("card_shortcuts")
                            icon: Theme.icKeyboard
                            KeyRow { keys: "Esc / F1 / Tab"; label: I18n.t("sc_panel") }
                            KeyRow { keys: "F11 / Alt+Enter"; label: I18n.t("sc_fullscreen") }
                            KeyRow { keys: "F2"; label: I18n.t("sc_osd") }
                            KeyRow { keys: "F3"; label: I18n.t("sc_framegen") }
                            KeyRow { keys: "F4"; label: I18n.t("sc_vectors") }
                            KeyRow { keys: "C"; label: I18n.t("sc_compare") }
                            KeyRow { keys: "M"; label: I18n.t("sc_mute") }
                        }
                        Card {
                            id: updatesCard
                            readonly property var u: panel.host.updateInfo
                            readonly property bool busy: u.state === "checking" || u.state === "downloading"
                                                         || u.state === "restarting"
                            title: I18n.t("card_updates")
                            icon: Theme.icUpdate
                            InfoLine {
                                label: I18n.t("installed_version")
                                value: "v" + panel.controller.appVersion
                            }
                            InfoLine {
                                label: I18n.t("update_status")
                                value: I18n.update(updatesCard.u)
                            }
                            ProgressBar {
                                Layout.fillWidth: true
                                visible: updatesCard.u.state === "downloading"
                                value: updatesCard.u.progress || 0
                            }
                            Text {
                                Layout.fillWidth: true
                                visible: updatesCard.u.state === "available" && !updatesCard.u.can_install
                                text: I18n.t("update_manual_hint")
                                color: Theme.textMuted
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                wrapMode: Text.Wrap
                            }
                            RowLayout {
                                spacing: 8
                                Button {
                                    visible: updatesCard.u.state === "available" && updatesCard.u.can_install
                                    highlighted: true
                                    text: I18n.t("update_install")
                                    onClicked: panel.controller.installUpdate()
                                }
                                Button {
                                    visible: updatesCard.u.state === "available" && !updatesCard.u.can_install
                                    highlighted: true
                                    text: I18n.t("update_download")
                                    onClicked: Qt.openUrlExternally(updatesCard.u.url)
                                }
                                Button {
                                    visible: (updatesCard.u.url || "").length > 0
                                    flat: true
                                    text: I18n.t("release_notes")
                                    onClicked: Qt.openUrlExternally(updatesCard.u.url)
                                }
                                Button {
                                    flat: true
                                    enabled: !updatesCard.busy
                                    text: I18n.t("check_now")
                                    onClicked: panel.controller.checkUpdates()
                                }
                            }
                            SwitchRow {
                                label: I18n.t("auto_check_updates")
                                description: I18n.t("auto_check_updates_desc")
                                checked: panel.s.check_updates
                                onToggled: (on) => panel.set("check_updates", on)
                            }
                        }
                        Card {
                            title: I18n.t("card_about")
                            icon: Theme.icInfo
                            Text {
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                text: "Seamframe " + panel.controller.appVersion + "\n" + I18n.t("about_text")
                                color: Theme.textDim
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                lineHeight: 1.2
                            }
                        }
                    }
                }
            }

            // ---- footer
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 52
                color: Theme.surface
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 18
                    Button {
                        flat: true
                        text: panel.resetArmed ? I18n.t("confirm_restore") : I18n.t("restore_defaults")
                        Material.foreground: panel.resetArmed ? Theme.warn : Theme.textDim
                        onClicked: {
                            if (panel.resetArmed) {
                                panel.resetArmed = false
                                panel.controller.resetSettings()
                            } else {
                                panel.resetArmed = true
                                resetDisarm.restart()
                            }
                        }
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: "✓ " + I18n.t("autosaved")
                        color: Theme.textMuted
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                    }
                }
            }
        }
    }
}
