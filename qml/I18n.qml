// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

pragma Singleton
import QtQuick

// Translations. Bindings that call t() re-evaluate when `lang` changes.
// To add a language: add a table below, then list it in `languages`.
QtObject {
    id: i18n

    // "en", "pt" or "es". Set from Main.qml (settings.language, or the system locale).
    property string lang: "en"

    readonly property var languages: [
        { code: "", name: "" },               // automatic (label comes from t("lang_auto"))
        { code: "en", name: "English" },
        { code: "pt", name: "Português (Brasil)" },
        { code: "es", name: "Español" }
    ]

    function resolve(code) {
        if (code === "en" || code === "pt" || code === "es")
            return code
        const sys = Qt.locale().name.toLowerCase()
        if (sys.startsWith("pt")) return "pt"
        if (sys.startsWith("es")) return "es"
        return "en"
    }

    function t(key, a1, a2) {
        const table = strings[lang] || strings.en
        let s = table[key]
        if (s === undefined) s = strings.en[key]
        if (s === undefined) return key
        if (a1 !== undefined) s = s.replace("%1", a1)
        if (a2 !== undefined) s = s.replace("%2", a2)
        return s
    }

    // Engine status arrives as "code|arg1|arg2".
    function status(raw) {
        if (!raw) return ""
        const p = raw.split("|")
        const key = "st_" + p[0]
        const s = t(key, p[1], p.slice(2).join("|"))
        return s === key ? raw : s
    }

    // Audio status: "disabled", "ok|description", "no_input", "no_output", "error|detail".
    function audio(raw) {
        if (!raw) return "-"
        const p = raw.split("|")
        if (p[0] === "ok") return p.slice(1).join("|")
        const key = "au_" + p[0]
        const s = t(key, p.slice(1).join("|"))
        return s === key ? raw : s
    }

    // Update check state (src/updater.rs) as one line of text.
    function update(u) {
        if (!u || !u.state) return ""
        switch (u.state) {
        case "available":
            return t("up_available", u.latest) + (u.error ? "  ·  " + t("up_failed", u.error) : "")
        case "downloading":
            return t("up_downloading", Math.round((u.progress || 0) * 100))
        case "error":
            return t("up_error", u.error)
        default:
            return t("up_" + u.state, u.latest)
        }
    }

    readonly property var strings: ({
        en: {
            on: "on", off: "off", auto: "Automatic",
            osd: "OSD", framegen: "Frame generation", motion_vectors: "Motion vectors",
            compare: "Comparison", mute: "Mute",
            hint_f1: "Press Esc, F1 or right-click for settings",
            fg_off_short: "off", fg_blend_short: "blending", fg_motion_short: "motion interpolation",
            no_signal: "No signal", waiting_signal: "Waiting for signal",
            nosignal_tips: "Check that the console is on, the HDMI cable is connected to the capture card and the card is on a USB 3 port.",
            open_settings: "Open settings",

            presets: "Presets",
            preset_latency: "Low latency", preset_balanced: "Balanced",
            preset_quality: "Quality", preset_light: "Light",

            nav_video: "Video", nav_audio: "Audio", nav_framegen: "FrameGen",
            nav_image: "Image", nav_display: "Display", nav_general: "General",
            restore_defaults: "Restore defaults", confirm_restore: "Click again to confirm",
            autosaved: "Saved automatically",

            card_capture: "Capture card", device: "Device", auto_detect: "Automatic (detects Fifine / capture cards)",
            format: "Format", auto_format: "Automatic (best up to 1080p, highest fps)",
            format_hint: "USB 2.0 cards usually only deliver 1080p60 as MJPG.",
            refresh_devices: "Refresh devices",
            card_color: "Colour", color_range: "Colour range",
            range_limited: "Limited (16-235)", range_full: "Full (0-255)",
            color_range_hint: "Greyish blacks: use Limited. Crushed shadows: use Full.",
            color_matrix: "Colour matrix",
            card_status: "Status", status_device: "Device", status_format: "Format",
            status_gpu: "GPU", status_state: "State",

            card_audio: "Capture audio", audio_enabled: "Play capture card audio",
            audio_input: "Input (capture card)", audio_input_hint: "In automatic mode the default microphone is never used.",
            audio_output: "Output", system_default: "System default",
            card_levels: "Level and sync", volume: "Volume", mute_label: "Mute (M)",
            audio_delay: "Audio delay",
            audio_delay_hint: "Compensates for video processing. Frame generation adds about one source frame.",
            audio_buffer: "Buffer",

            card_framegen: "Frame generation", fg_mode: "Mode (F3)",
            fg_off: "Off (lowest latency)", fg_blend: "Frame blending",
            fg_motion: "Motion interpolation (recommended)",
            fg_mode_hint: "Output follows the monitor refresh rate: 30 fps becomes 60/120/144 fps.",
            fg_quality: "Motion estimation quality",
            q_fast: "Fast", q_balanced: "Balanced", q_quality: "Quality (fast motion)",
            pacing: "Pacing buffer",
            pacing_hint: "Raise it if you see stutter (USB jitter); lower it for less latency.",
            motion_vectors_label: "Show motion vectors (F4, debug)",
            card_performance: "Live performance",
            perf_source: "Source", perf_output: "Output", perf_generated: "Generated/s", perf_delay: "Pacing delay",
            card_tech: "About the technology",
            fg_note: "DLSS and FSR 2/3 need motion vectors and depth from the game engine, which an HDMI signal does not carry. Seamframe uses its own GPU optical flow (bidirectional hierarchical block matching) for frame generation, and AMD FSR 1.0 (EASU + RCAS) for upscaling, which works on any image.",

            card_compare: "Comparison", compare_label: "Side by side (C)",
            compare_desc: "Left half shows the raw capture, right half the processed output.",
            compare_raw: "RAW", compare_processed: "SEAMFRAME",
            card_scaling: "Scaling", upscaler: "Upscaler",
            up_bilinear: "Bilinear", up_bicubic: "Bicubic (Catmull-Rom)", up_fsr: "AMD FSR 1.0 (EASU)",
            sharpness: "Sharpness (FSR RCAS)",
            card_cleanup: "Cleanup", denoise: "Noise / MJPG artefact reduction", deband: "Deband (gradient steps)",
            card_color_adjust: "Colour adjustments", brightness: "Brightness", contrast: "Contrast",
            saturation: "Saturation", vibrance: "Vibrance", gamma: "Gamma", reset_color: "Reset colour",

            card_display: "Display", scale: "Scaling mode",
            scale_fit: "Fit (letterbox)", scale_stretch: "Stretch", scale_fill: "Fill (crop edges)",
            scale_integer: "Integer (pixel perfect)",
            sync: "Synchronisation", sync_vsync: "VSync (no tearing)",
            sync_mailbox: "Mailbox (vsync, lower latency)", sync_immediate: "Immediate (lowest latency, tearing)",
            fps_limit: "FPS limit", unlimited: "unlimited",
            card_window: "Window", start_fullscreen: "Start in fullscreen",
            fullscreen_btn: "Fullscreen (F11)", quit: "Quit",

            card_language: "Language", language: "Interface language", lang_auto: "Automatic (system)",
            card_overlay: "Overlay", show_osd: "Show OSD (F2)",
            card_shortcuts: "Keyboard shortcuts",
            sc_panel: "Settings panel", sc_fullscreen: "Fullscreen", sc_osd: "OSD",
            sc_framegen: "Frame generation on/off", sc_vectors: "Motion vectors",
            sc_compare: "Side-by-side comparison", sc_mute: "Mute",
            card_updates: "Updates", installed_version: "Installed", update_status: "Status",
            check_now: "Check now", release_notes: "Release notes",
            update_install: "Update and restart", update_download: "Download",
            update_manual_hint: "This copy can't update itself (development build or read-only folder). Download the new version from GitHub.",
            auto_check_updates: "Check for updates automatically",
            auto_check_updates_desc: "At start-up and every 6 hours, on GitHub. Nothing is installed without your click.",
            update_pill: "v%1 available", update_toast: "Seamframe %1 is available · Esc › General to update",
            up_idle: "Not checked yet", up_checking: "Checking...", up_up_to_date: "Up to date",
            up_available: "Version %1 is available", up_downloading: "Downloading... %1%",
            up_installing: "Installing...", up_restarting: "Restarting to finish the update...",
            up_error: "Could not check: %1", up_failed: "update failed: %1",
            no_hdmi_signal: "No HDMI signal",
            card_about: "About",
            about_text: "Open-source capture card viewer with real-time frame generation.\nLicensed under the GNU GPL v2 or later. FSR 1.0 shaders © AMD (MIT).",

            osd_source: "source %1 fps", osd_generated: "+%1 generated/s",

            st_starting: "Starting...",
            st_capturing: "Capturing from \"%1\" (%2)",
            st_no_device: "No capture card found. Retrying...",
            st_open_failed: "Could not open \"%1\": %2. Retrying...",
            st_no_formats: "The device does not report any video format. Retrying...",
            st_format_rejected: "Format not accepted (%1): %2. Retrying...",
            st_cannot_decode: "Cannot decode %1. Retrying...",
            st_enum_failed: "Could not list devices: %1. Retrying...",
            st_reader_failed: "Could not start capture: %1. Retrying...",
            st_read_error: "Capture read error: %1",
            st_disconnected: "Capture card disconnected",
            st_gpu_failed: "GPU initialisation failed: %1",
            st_surface_failed: "Could not create the video surface",

            au_disabled: "Disabled",
            au_no_input: "Capture card audio input not found (select it in the panel)",
            au_no_output: "No audio output",
            au_error: "Error: %1"
        },

        pt: {
            on: "ligado", off: "desligado", auto: "Automático",
            osd: "OSD", framegen: "Geração de quadros", motion_vectors: "Vetores de movimento",
            compare: "Comparador", mute: "Mudo",
            hint_f1: "Pressione Esc, F1 ou clique com o botão direito para as configurações",
            fg_off_short: "desligada", fg_blend_short: "mistura", fg_motion_short: "interpolação por movimento",
            no_signal: "Sem sinal", waiting_signal: "Aguardando sinal",
            nosignal_tips: "Verifique se o console está ligado, se o cabo HDMI está na placa de captura e se a placa está numa porta USB 3.",
            open_settings: "Abrir configurações",

            presets: "Predefinições",
            preset_latency: "Latência mínima", preset_balanced: "Equilibrado",
            preset_quality: "Qualidade", preset_light: "Leve",

            nav_video: "Vídeo", nav_audio: "Áudio", nav_framegen: "FrameGen",
            nav_image: "Imagem", nav_display: "Exibição", nav_general: "Geral",
            restore_defaults: "Restaurar padrões", confirm_restore: "Clique de novo para confirmar",
            autosaved: "Salvo automaticamente",

            card_capture: "Placa de captura", device: "Dispositivo", auto_detect: "Automático (detecta Fifine / placas de captura)",
            format: "Formato", auto_format: "Automático (melhor até 1080p, maior fps)",
            format_hint: "Placas USB 2.0 costumam entregar 1080p60 apenas em MJPG.",
            refresh_devices: "Atualizar dispositivos",
            card_color: "Cor", color_range: "Faixa de cor",
            range_limited: "Limitada (16-235)", range_full: "Completa (0-255)",
            color_range_hint: "Preto acinzentado: use Limitada. Sombras esmagadas: use Completa.",
            color_matrix: "Matriz de cor",
            card_status: "Status", status_device: "Dispositivo", status_format: "Formato",
            status_gpu: "GPU", status_state: "Estado",

            card_audio: "Áudio da captura", audio_enabled: "Reproduzir o áudio da placa",
            audio_input: "Entrada (placa de captura)", audio_input_hint: "No modo automático o microfone padrão nunca é usado.",
            audio_output: "Saída", system_default: "Padrão do sistema",
            card_levels: "Nível e sincronia", volume: "Volume", mute_label: "Mudo (M)",
            audio_delay: "Atraso do áudio",
            audio_delay_hint: "Compensa o processamento do vídeo. A geração de quadros adiciona cerca de um quadro da fonte.",
            audio_buffer: "Buffer",

            card_framegen: "Geração de quadros", fg_mode: "Modo (F3)",
            fg_off: "Desligado (menor latência)", fg_blend: "Mistura de quadros",
            fg_motion: "Interpolação por movimento (recomendado)",
            fg_mode_hint: "A saída acompanha a taxa do monitor: 30 fps viram 60/120/144 fps.",
            fg_quality: "Qualidade da estimativa de movimento",
            q_fast: "Rápida", q_balanced: "Equilibrada", q_quality: "Qualidade (movimentos rápidos)",
            pacing: "Buffer de ritmo",
            pacing_hint: "Aumente se notar engasgos (jitter do USB); diminua para menos latência.",
            motion_vectors_label: "Mostrar vetores de movimento (F4, debug)",
            card_performance: "Desempenho ao vivo",
            perf_source: "Fonte", perf_output: "Saída", perf_generated: "Gerados/s", perf_delay: "Atraso de ritmo",
            card_tech: "Sobre a tecnologia",
            fg_note: "DLSS e FSR 2/3 precisam de vetores de movimento e profundidade do motor do jogo, que não existem num sinal HDMI. O Seamframe usa fluxo óptico próprio em GPU (block matching hierárquico bidirecional) para gerar quadros e AMD FSR 1.0 (EASU + RCAS) para o upscale, que funciona em qualquer imagem.",

            card_compare: "Comparador", compare_label: "Lado a lado (C)",
            compare_desc: "A metade esquerda mostra a captura crua, a direita a saída processada.",
            compare_raw: "RAW", compare_processed: "SEAMFRAME",
            card_scaling: "Escala", upscaler: "Upscaler",
            up_bilinear: "Bilinear", up_bicubic: "Bicúbico (Catmull-Rom)", up_fsr: "AMD FSR 1.0 (EASU)",
            sharpness: "Nitidez (FSR RCAS)",
            card_cleanup: "Limpeza", denoise: "Redução de ruído / artefatos MJPG", deband: "Deband (degraus em gradientes)",
            card_color_adjust: "Ajustes de cor", brightness: "Brilho", contrast: "Contraste",
            saturation: "Saturação", vibrance: "Vibrance", gamma: "Gama", reset_color: "Restaurar cor",

            card_display: "Exibição", scale: "Modo de escala",
            scale_fit: "Ajustar (barras pretas)", scale_stretch: "Esticar", scale_fill: "Preencher (corta bordas)",
            scale_integer: "Inteira (pixel perfeito)",
            sync: "Sincronização", sync_vsync: "VSync (sem tearing)",
            sync_mailbox: "Mailbox (vsync com menos latência)", sync_immediate: "Imediato (menor latência, tearing)",
            fps_limit: "Limite de FPS", unlimited: "sem limite",
            card_window: "Janela", start_fullscreen: "Iniciar em tela cheia",
            fullscreen_btn: "Tela cheia (F11)", quit: "Sair",

            card_language: "Idioma", language: "Idioma da interface", lang_auto: "Automático (sistema)",
            card_overlay: "Sobreposição", show_osd: "Mostrar OSD (F2)",
            card_shortcuts: "Atalhos de teclado",
            sc_panel: "Painel de configurações", sc_fullscreen: "Tela cheia", sc_osd: "OSD",
            sc_framegen: "Liga/desliga a geração de quadros", sc_vectors: "Vetores de movimento",
            sc_compare: "Comparador lado a lado", sc_mute: "Mudo",
            card_updates: "Atualizações", installed_version: "Instalada", update_status: "Status",
            check_now: "Verificar agora", release_notes: "Notas da versão",
            update_install: "Atualizar e reiniciar", update_download: "Baixar",
            update_manual_hint: "Esta cópia não pode se atualizar sozinha (build de desenvolvimento ou pasta somente leitura). Baixe a nova versão no GitHub.",
            auto_check_updates: "Verificar atualizações automaticamente",
            auto_check_updates_desc: "Ao abrir e a cada 6 horas, no GitHub. Nada é instalado sem o seu clique.",
            update_pill: "v%1 disponível", update_toast: "Seamframe %1 disponível · Esc › Geral para atualizar",
            up_idle: "Ainda não verificado", up_checking: "Verificando...", up_up_to_date: "Atualizado",
            up_available: "A versão %1 está disponível", up_downloading: "Baixando... %1%",
            up_installing: "Instalando...", up_restarting: "Reiniciando para concluir a atualização...",
            up_error: "Não foi possível verificar: %1", up_failed: "falha na atualização: %1",
            no_hdmi_signal: "Sem sinal HDMI",
            card_about: "Sobre",
            about_text: "Visualizador open-source de placa de captura com geração de quadros em tempo real.\nLicenciado sob a GNU GPL v2 ou posterior. Shaders FSR 1.0 © AMD (MIT).",

            osd_source: "fonte %1 fps", osd_generated: "+%1 gerados/s",

            st_starting: "Iniciando...",
            st_capturing: "Capturando de \"%1\" (%2)",
            st_no_device: "Nenhuma placa de captura encontrada. Tentando novamente...",
            st_open_failed: "Não foi possível abrir \"%1\": %2. Tentando novamente...",
            st_no_formats: "O dispositivo não informa formatos de vídeo. Tentando novamente...",
            st_format_rejected: "Formato não aceito (%1): %2. Tentando novamente...",
            st_cannot_decode: "Não foi possível decodificar %1. Tentando novamente...",
            st_enum_failed: "Falha ao listar dispositivos: %1. Tentando novamente...",
            st_reader_failed: "Falha ao iniciar a captura: %1. Tentando novamente...",
            st_read_error: "Erro de leitura da captura: %1",
            st_disconnected: "Placa de captura desconectada",
            st_gpu_failed: "Falha ao iniciar a GPU: %1",
            st_surface_failed: "Falha ao criar a superfície de vídeo",

            au_disabled: "Desativado",
            au_no_input: "Entrada de áudio da placa não encontrada (selecione no painel)",
            au_no_output: "Nenhuma saída de áudio",
            au_error: "Erro: %1"
        },

        es: {
            on: "activado", off: "desactivado", auto: "Automático",
            osd: "OSD", framegen: "Generación de fotogramas", motion_vectors: "Vectores de movimiento",
            compare: "Comparador", mute: "Silencio",
            hint_f1: "Pulsa Esc, F1 o haz clic derecho para la configuración",
            fg_off_short: "desactivada", fg_blend_short: "mezcla", fg_motion_short: "interpolación por movimiento",
            no_signal: "Sin señal", waiting_signal: "Esperando señal",
            nosignal_tips: "Comprueba que la consola esté encendida, que el cable HDMI esté en la capturadora y que esta esté en un puerto USB 3.",
            open_settings: "Abrir configuración",

            presets: "Preajustes",
            preset_latency: "Latencia mínima", preset_balanced: "Equilibrado",
            preset_quality: "Calidad", preset_light: "Ligero",

            nav_video: "Vídeo", nav_audio: "Audio", nav_framegen: "FrameGen",
            nav_image: "Imagen", nav_display: "Pantalla", nav_general: "General",
            restore_defaults: "Restaurar valores", confirm_restore: "Haz clic otra vez para confirmar",
            autosaved: "Guardado automáticamente",

            card_capture: "Capturadora", device: "Dispositivo", auto_detect: "Automático (detecta Fifine / capturadoras)",
            format: "Formato", auto_format: "Automático (mejor hasta 1080p, más fps)",
            format_hint: "Las capturadoras USB 2.0 suelen dar 1080p60 solo en MJPG.",
            refresh_devices: "Actualizar dispositivos",
            card_color: "Color", color_range: "Rango de color",
            range_limited: "Limitado (16-235)", range_full: "Completo (0-255)",
            color_range_hint: "Negros grisáceos: usa Limitado. Sombras aplastadas: usa Completo.",
            color_matrix: "Matriz de color",
            card_status: "Estado", status_device: "Dispositivo", status_format: "Formato",
            status_gpu: "GPU", status_state: "Estado",

            card_audio: "Audio de la captura", audio_enabled: "Reproducir el audio de la capturadora",
            audio_input: "Entrada (capturadora)", audio_input_hint: "En modo automático nunca se usa el micrófono predeterminado.",
            audio_output: "Salida", system_default: "Predeterminada del sistema",
            card_levels: "Nivel y sincronía", volume: "Volumen", mute_label: "Silencio (M)",
            audio_delay: "Retraso del audio",
            audio_delay_hint: "Compensa el procesamiento del vídeo. La generación de fotogramas añade cerca de un fotograma de la fuente.",
            audio_buffer: "Búfer",

            card_framegen: "Generación de fotogramas", fg_mode: "Modo (F3)",
            fg_off: "Desactivado (menor latencia)", fg_blend: "Mezcla de fotogramas",
            fg_motion: "Interpolación por movimiento (recomendado)",
            fg_mode_hint: "La salida sigue la frecuencia del monitor: 30 fps pasan a 60/120/144 fps.",
            fg_quality: "Calidad de la estimación de movimiento",
            q_fast: "Rápida", q_balanced: "Equilibrada", q_quality: "Calidad (movimientos rápidos)",
            pacing: "Búfer de ritmo",
            pacing_hint: "Súbelo si notas tirones (jitter del USB); bájalo para menos latencia.",
            motion_vectors_label: "Mostrar vectores de movimiento (F4, debug)",
            card_performance: "Rendimiento en vivo",
            perf_source: "Fuente", perf_output: "Salida", perf_generated: "Generados/s", perf_delay: "Retraso de ritmo",
            card_tech: "Sobre la tecnología",
            fg_note: "DLSS y FSR 2/3 necesitan vectores de movimiento y profundidad del motor del juego, que una señal HDMI no lleva. Seamframe usa su propio flujo óptico en GPU (block matching jerárquico bidireccional) para generar fotogramas y AMD FSR 1.0 (EASU + RCAS) para el escalado, que funciona con cualquier imagen.",

            card_compare: "Comparador", compare_label: "Lado a lado (C)",
            compare_desc: "La mitad izquierda muestra la captura sin procesar y la derecha la salida procesada.",
            compare_raw: "RAW", compare_processed: "SEAMFRAME",
            card_scaling: "Escalado", upscaler: "Escalador",
            up_bilinear: "Bilineal", up_bicubic: "Bicúbico (Catmull-Rom)", up_fsr: "AMD FSR 1.0 (EASU)",
            sharpness: "Nitidez (FSR RCAS)",
            card_cleanup: "Limpieza", denoise: "Reducción de ruido / artefactos MJPG", deband: "Deband (escalones en degradados)",
            card_color_adjust: "Ajustes de color", brightness: "Brillo", contrast: "Contraste",
            saturation: "Saturación", vibrance: "Intensidad", gamma: "Gamma", reset_color: "Restaurar color",

            card_display: "Pantalla", scale: "Modo de escalado",
            scale_fit: "Ajustar (bandas negras)", scale_stretch: "Estirar", scale_fill: "Rellenar (recorta bordes)",
            scale_integer: "Entero (pixel perfect)",
            sync: "Sincronización", sync_vsync: "VSync (sin tearing)",
            sync_mailbox: "Mailbox (vsync con menos latencia)", sync_immediate: "Inmediato (menor latencia, tearing)",
            fps_limit: "Límite de FPS", unlimited: "sin límite",
            card_window: "Ventana", start_fullscreen: "Iniciar en pantalla completa",
            fullscreen_btn: "Pantalla completa (F11)", quit: "Salir",

            card_language: "Idioma", language: "Idioma de la interfaz", lang_auto: "Automático (sistema)",
            card_overlay: "Superposición", show_osd: "Mostrar OSD (F2)",
            card_shortcuts: "Atajos de teclado",
            sc_panel: "Panel de configuración", sc_fullscreen: "Pantalla completa", sc_osd: "OSD",
            sc_framegen: "Activa/desactiva la generación de fotogramas", sc_vectors: "Vectores de movimiento",
            sc_compare: "Comparador lado a lado", sc_mute: "Silencio",
            card_updates: "Actualizaciones", installed_version: "Instalada", update_status: "Estado",
            check_now: "Buscar ahora", release_notes: "Notas de la versión",
            update_install: "Actualizar y reiniciar", update_download: "Descargar",
            update_manual_hint: "Esta copia no puede actualizarse sola (compilación de desarrollo o carpeta de solo lectura). Descarga la nueva versión en GitHub.",
            auto_check_updates: "Buscar actualizaciones automáticamente",
            auto_check_updates_desc: "Al abrir y cada 6 horas, en GitHub. No se instala nada sin tu clic.",
            update_pill: "v%1 disponible", update_toast: "Seamframe %1 disponible · Esc › General para actualizar",
            up_idle: "Aún no comprobado", up_checking: "Comprobando...", up_up_to_date: "Actualizado",
            up_available: "La versión %1 está disponible", up_downloading: "Descargando... %1%",
            up_installing: "Instalando...", up_restarting: "Reiniciando para terminar la actualización...",
            up_error: "No se pudo comprobar: %1", up_failed: "error al actualizar: %1",
            no_hdmi_signal: "Sin señal HDMI",
            card_about: "Acerca de",
            about_text: "Visor de código abierto para capturadoras con generación de fotogramas en tiempo real.\nLicencia GNU GPL v2 o posterior. Shaders FSR 1.0 © AMD (MIT).",

            osd_source: "fuente %1 fps", osd_generated: "+%1 generados/s",

            st_starting: "Iniciando...",
            st_capturing: "Capturando de \"%1\" (%2)",
            st_no_device: "No se encontró ninguna capturadora. Reintentando...",
            st_open_failed: "No se pudo abrir \"%1\": %2. Reintentando...",
            st_no_formats: "El dispositivo no informa formatos de vídeo. Reintentando...",
            st_format_rejected: "Formato no aceptado (%1): %2. Reintentando...",
            st_cannot_decode: "No se puede decodificar %1. Reintentando...",
            st_enum_failed: "No se pudieron listar los dispositivos: %1. Reintentando...",
            st_reader_failed: "No se pudo iniciar la captura: %1. Reintentando...",
            st_read_error: "Error de lectura de la captura: %1",
            st_disconnected: "Capturadora desconectada",
            st_gpu_failed: "Fallo al iniciar la GPU: %1",
            st_surface_failed: "No se pudo crear la superficie de vídeo",

            au_disabled: "Desactivado",
            au_no_input: "No se encontró la entrada de audio de la capturadora (selecciónala en el panel)",
            au_no_output: "Ninguna salida de audio",
            au_error: "Error: %1"
        }
    })
}
