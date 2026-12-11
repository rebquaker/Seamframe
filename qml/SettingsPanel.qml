// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

import QtQuick
import QtQuick.Window
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Settings panel: separate top-level window docked on the right side of the main window.
Window {
    id: panel
    required property var host
    required property var controller

    readonly property var s: host.settings
    readonly property var st: host.stats
    readonly property var dev: host.devices

    title: "Seamframe Configuracoes"
    transientParent: host
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    color: "#F2121619"
    visible: false
    width: 440
    height: Math.max(400, host.height - 48)
    x: host.x + host.width - width - 24
    y: host.y + 24

    Material.theme: Material.Dark
    Material.accent: "#3DDC84"

    function open() {
        host.refreshOnOpen()
        visible = true
        requestActivate()
    }
    function close() {
        visible = false
        host.requestActivate()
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

    Item {
        anchors.fill: parent
        focus: true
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
            border.color: "#2A3036"
            radius: 4
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 8

            // Header
            RowLayout {
                Layout.fillWidth: true
                Column {
                    Layout.fillWidth: true
                    Text {
                        text: "Seamframe"
                        color: "#E8EAED"
                        font.pixelSize: 20
                        font.bold: true
                    }
                    Text {
                        text: (st.output_fps || 0).toFixed(0) + " fps saida  |  " + (st.source_fps || 0).toFixed(1) + " fps fonte"
                        color: "#9AA0A6"
                        font.pixelSize: 12
                    }
                }
                ToolButton {
                    text: "✕"
                    onClicked: panel.close()
                }
            }

            TabBar {
                id: tabs
                Layout.fillWidth: true
                TabButton { text: "Video" }
                TabButton { text: "Audio" }
                TabButton { text: "FrameGen" }
                TabButton { text: "Imagem" }
                TabButton { text: "Tela" }
            }

            StackLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                currentIndex: tabs.currentIndex

                // ---------------------------------------------------------------- VIDEO
                ScrollView {
                    clip: true
                    contentWidth: availableWidth
                    ColumnLayout {
                        width: parent.width
                        spacing: 10

                        Section { title: "Placa de captura" }
                        ComboRow {
                            label: "Dispositivo"
                            model: ["Automatico (detecta Fifine/captura)"].concat(dev.video || [])
                            currentIndex: panel.indexOfName(dev.video, s.video_device)
                            onActivated: (i) => panel.set("video_device", i === 0 ? "" : dev.video[i - 1])
                        }
                        ComboRow {
                            label: "Formato"
                            model: ["Automatico (melhor ate 1080p, maior fps)"].concat((dev.formats || []).map(f => f.label))
                            currentIndex: panel.formatIndex()
                            hint: "Placas USB 2.0 costumam entregar 1080p60 apenas em MJPG."
                            onActivated: (i) => {
                                if (i === 0) {
                                    panel.host.setSettings({ video_width: 0, video_height: 0, video_fps: 0, video_subtype: "" })
                                } else {
                                    const f = dev.formats[i - 1]
                                    panel.host.setSettings({ video_width: f.width, video_height: f.height, video_fps: f.fps, video_subtype: f.subtype })
                                }
                            }
                        }
                        Button {
                            text: "Atualizar dispositivos"
                            onClicked: panel.controller.refreshDevices()
                        }

                        Section { title: "Cor" }
                        ComboRow {
                            label: "Faixa de cor"
                            model: ["Automatico", "Limitada (16-235)", "Completa (0-255)"]
                            currentIndex: s.color_range
                            hint: "Se o preto parecer cinza use Limitada; se as sombras sumirem use Completa."
                            onActivated: (i) => panel.set("color_range", i)
                        }
                        ComboRow {
                            label: "Matriz de cor"
                            model: ["Automatico", "BT.709 (HD)", "BT.601 (SD)"]
                            currentIndex: s.color_matrix
                            onActivated: (i) => panel.set("color_matrix", i)
                        }

                        Section { title: "Status" }
                        Text {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            color: "#9AA0A6"
                            font.pixelSize: 12
                            text: "Dispositivo: " + (st.capture_device || "-") + "\nFormato: " + (st.capture_format || "-")
                                  + "\nGPU: " + (st.gpu_name || "-") + "\n" + panel.controller.statusText
                        }
                    }
                }

                // ---------------------------------------------------------------- AUDIO
                ScrollView {
                    clip: true
                    contentWidth: availableWidth
                    ColumnLayout {
                        width: parent.width
                        spacing: 10

                        Section { title: "Audio da placa" }
                        SwitchRow {
                            label: "Reproduzir audio da captura"
                            checked: s.audio_enabled
                            onToggled: (on) => panel.set("audio_enabled", on)
                        }
                        ComboRow {
                            label: "Entrada (placa de captura)"
                            model: ["Automatico"].concat(dev.audio_in || [])
                            currentIndex: panel.indexOfName(dev.audio_in, s.audio_input)
                            hint: "No modo automatico o microfone padrao nunca e usado."
                            onActivated: (i) => panel.set("audio_input", i === 0 ? "" : dev.audio_in[i - 1])
                        }
                        ComboRow {
                            label: "Saida"
                            model: ["Padrao do sistema"].concat(dev.audio_out || [])
                            currentIndex: panel.indexOfName(dev.audio_out, s.audio_output)
                            onActivated: (i) => panel.set("audio_output", i === 0 ? "" : dev.audio_out[i - 1])
                        }
                        SliderRow {
                            label: "Volume"
                            from: 0; to: 2; stepSize: 0.01
                            displayScale: 100; decimals: 0; suffix: "%"
                            value: s.volume
                            onMoved: (v) => panel.set("volume", v)
                        }
                        SwitchRow {
                            label: "Mudo (M)"
                            checked: s.muted
                            onToggled: (on) => panel.set("muted", on)
                        }
                        SliderRow {
                            label: "Atraso do audio"
                            from: 0; to: 300; stepSize: 1; decimals: 0; suffix: " ms"
                            value: s.audio_delay_ms
                            hint: "Compensa o atraso do processamento de video (framegen adiciona ~1 quadro da fonte)."
                            onMoved: (v) => panel.set("audio_delay_ms", v)
                        }
                        Text {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            color: "#9AA0A6"
                            font.pixelSize: 12
                            text: (st.audio_status || "-") + "\nBuffer: " + (st.audio_buffer_ms || 0).toFixed(0) + " ms"
                        }
                    }
                }

                // ---------------------------------------------------------------- FRAMEGEN
                ScrollView {
                    clip: true
                    contentWidth: availableWidth
                    ColumnLayout {
                        width: parent.width
                        spacing: 10

                        Section { title: "Geracao de quadros" }
                        ComboRow {
                            label: "Modo (F3)"
                            model: ["Desligado (menor latencia)", "Mistura de quadros (blend)", "Interpolacao por movimento (recomendado)"]
                            currentIndex: s.framegen_mode
                            hint: "A saida acompanha a taxa do monitor: 30 fps -> 60/120/144 fps. Adiciona ~1 quadro de latencia da fonte."
                            onActivated: (i) => panel.set("framegen_mode", i)
                        }
                        ComboRow {
                            label: "Qualidade da estimativa de movimento"
                            model: ["Rapida", "Equilibrada", "Qualidade (movimentos rapidos)"]
                            currentIndex: s.framegen_quality
                            onActivated: (i) => panel.set("framegen_quality", i)
                        }
                        SliderRow {
                            label: "Buffer de ritmo"
                            from: 0; to: 50; stepSize: 1; decimals: 0; suffix: " ms"
                            value: s.pacing_buffer_ms
                            hint: "Aumente se notar engasgos (USB com jitter); diminua para menos latencia."
                            onMoved: (v) => panel.set("pacing_buffer_ms", v)
                        }
                        SwitchRow {
                            label: "Mostrar vetores de movimento (F4, debug)"
                            checked: s.show_motion_vectors
                            onToggled: (on) => panel.set("show_motion_vectors", on)
                        }
                        Section { title: "Desempenho" }
                        Text {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            color: "#9AA0A6"
                            font.pixelSize: 12
                            text: "Fonte: " + (st.source_fps || 0).toFixed(1) + " fps\nSaida: " + (st.output_fps || 0).toFixed(1)
                                  + " fps\nQuadros gerados: " + (st.generated_fps || 0).toFixed(1) + " /s\nAtraso de ritmo: "
                                  + (st.pacing_delay_ms || 0).toFixed(1) + " ms"
                        }
                        Text {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            color: "#6F757B"
                            font.pixelSize: 11
                            text: "Nota: DLSS e FSR 2/3 precisam de vetores de movimento e profundidade do motor do jogo, "
                                  + "que nao existem num sinal HDMI capturado. Aqui a geracao de quadros usa fluxo optico "
                                  + "proprio em GPU (block matching hierarquico bidirecional), e o upscale usa AMD FSR 1.0 "
                                  + "(EASU + RCAS), que funciona sobre qualquer imagem."
                        }
                    }
                }

                // ---------------------------------------------------------------- IMAGEM
                ScrollView {
                    clip: true
                    contentWidth: availableWidth
                    ColumnLayout {
                        width: parent.width
                        spacing: 10

                        Section { title: "Comparador" }
                        SwitchRow {
                            label: "Comparar lado a lado (C): esquerda RAW, direita processado"
                            checked: s.compare_split
                            onToggled: (on) => panel.set("compare_split", on)
                        }
                        Section { title: "Escala" }
                        ComboRow {
                            label: "Upscaler"
                            model: ["Bilinear", "Bicubico (Catmull-Rom)", "AMD FSR 1.0 (EASU)"]
                            currentIndex: s.upscale_mode
                            onActivated: (i) => panel.set("upscale_mode", i)
                        }
                        SliderRow {
                            label: "Nitidez (FSR RCAS)"
                            value: s.sharpness
                            onMoved: (v) => panel.set("sharpness", v)
                        }
                        Section { title: "Limpeza" }
                        SliderRow {
                            label: "Reducao de ruido / artefatos MJPEG"
                            value: s.denoise
                            onMoved: (v) => panel.set("denoise", v)
                        }
                        SliderRow {
                            label: "Deband (degraus em gradientes)"
                            value: s.deband
                            onMoved: (v) => panel.set("deband", v)
                        }
                        Section { title: "Cor" }
                        SliderRow {
                            label: "Brilho"
                            from: -0.5; to: 0.5
                            value: s.brightness
                            onMoved: (v) => panel.set("brightness", v)
                        }
                        SliderRow {
                            label: "Contraste"
                            from: 0.5; to: 2
                            value: s.contrast
                            onMoved: (v) => panel.set("contrast", v)
                        }
                        SliderRow {
                            label: "Saturacao"
                            from: 0; to: 2
                            value: s.saturation
                            onMoved: (v) => panel.set("saturation", v)
                        }
                        SliderRow {
                            label: "Vibrance"
                            from: -1; to: 1
                            value: s.vibrance
                            onMoved: (v) => panel.set("vibrance", v)
                        }
                        SliderRow {
                            label: "Gama"
                            from: 0.5; to: 2
                            value: s.gamma
                            onMoved: (v) => panel.set("gamma", v)
                        }
                        Button {
                            text: "Restaurar cor"
                            onClicked: panel.host.setSettings({ brightness: 0, contrast: 1, saturation: 1, vibrance: 0, gamma: 1 })
                        }
                    }
                }

                // ---------------------------------------------------------------- TELA
                ScrollView {
                    clip: true
                    contentWidth: availableWidth
                    ColumnLayout {
                        width: parent.width
                        spacing: 10

                        Section { title: "Exibicao" }
                        ComboRow {
                            label: "Escala"
                            model: ["Ajustar (barras pretas)", "Esticar", "Preencher (corta bordas)", "Inteira (pixel perfeito)"]
                            currentIndex: s.scale_mode
                            onActivated: (i) => panel.set("scale_mode", i)
                        }
                        ComboRow {
                            label: "Sincronizacao"
                            model: ["VSync (sem tearing)", "Mailbox (vsync com menos latencia)", "Imediato (menor latencia, tearing)"]
                            currentIndex: s.present_mode
                            onActivated: (i) => panel.set("present_mode", i)
                        }
                        SliderRow {
                            label: "Limite de FPS (0 = sem limite)"
                            from: 0; to: 240; stepSize: 1; decimals: 0
                            value: s.fps_limit
                            onMoved: (v) => panel.set("fps_limit", Math.round(v))
                        }
                        SwitchRow {
                            label: "Mostrar OSD (F2)"
                            checked: s.show_osd
                            onToggled: (on) => panel.set("show_osd", on)
                        }
                        SwitchRow {
                            label: "Iniciar em tela cheia"
                            checked: s.start_fullscreen
                            onToggled: (on) => panel.set("start_fullscreen", on)
                        }
                        RowLayout {
                            Button {
                                text: "Tela cheia (F11)"
                                onClicked: panel.host.toggleFullscreen()
                            }
                            Button {
                                text: "Sair"
                                onClicked: panel.host.close()
                            }
                        }
                        Section { title: "Atalhos" }
                        Text {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            color: "#9AA0A6"
                            font.pixelSize: 12
                            text: "F1 / Tab / botao direito: painel\nF11 / Alt+Enter / duplo clique: tela cheia\n"
                                  + "F2: OSD   F3: liga/desliga framegen   F4: vetores\nC: comparador RAW x processado   M: mudo\nEsc: fecha painel / sai da tela cheia"
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Button {
                    text: "Restaurar padroes"
                    flat: true
                    onClicked: panel.controller.resetSettings()
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: "Salvo automaticamente"
                    color: "#6F757B"
                    font.pixelSize: 11
                }
            }
        }
    }
}
