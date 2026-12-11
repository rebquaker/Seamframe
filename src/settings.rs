// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

//! Persistent user settings (JSON in %APPDATA%\Seamframe\settings.json).

use serde::{Deserialize, Serialize};
use std::path::PathBuf;

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
#[serde(default)]
pub struct Settings {
    // ---------- Video capture ----------
    /// Friendly name of the capture device. Empty = auto (first device containing "fifine"/"capture"/...).
    pub video_device: String,
    /// Requested capture format. 0 = automatic (best available).
    pub video_width: u32,
    pub video_height: u32,
    pub video_fps: f32,
    /// Native subtype to prefer ("MJPG", "YUY2", "NV12", ...). Empty = automatic.
    pub video_subtype: String,
    /// 0 = auto, 1 = limited (16-235), 2 = full (0-255)
    pub color_range: u32,
    /// 0 = auto, 1 = BT.709, 2 = BT.601
    pub color_matrix: u32,

    // ---------- Audio ----------
    pub audio_enabled: bool,
    /// Capture card audio input name. Empty = auto.
    pub audio_input: String,
    /// Output device name. Empty = system default.
    pub audio_output: String,
    /// 0.0 .. 2.0
    pub volume: f32,
    pub muted: bool,
    /// Extra audio delay to line up with processed video (ms).
    pub audio_delay_ms: f32,

    // ---------- Frame generation ----------
    /// 0 = off, 1 = frame blending, 2 = motion-compensated interpolation
    pub framegen_mode: u32,
    /// 0 = fast, 1 = balanced, 2 = quality (motion search radius)
    pub framegen_quality: u32,
    /// Extra buffer for frame pacing (ms). Higher = smoother, more latency.
    pub pacing_buffer_ms: f32,
    /// Visualize motion vectors (debug).
    pub show_motion_vectors: bool,

    // ---------- Upscaling / filters ----------
    /// 0 = bilinear, 1 = bicubic (Catmull-Rom), 2 = FSR 1.0 EASU
    pub upscale_mode: u32,
    /// 0.0 .. 1.0 RCAS sharpening amount (0 = off)
    pub sharpness: f32,
    /// 0.0 .. 1.0 compression-artifact / noise reduction
    pub denoise: f32,
    /// 0.0 .. 1.0 debanding strength
    pub deband: f32,
    pub brightness: f32,
    pub contrast: f32,
    pub saturation: f32,
    pub vibrance: f32,
    pub gamma: f32,

    // ---------- Display ----------
    /// 0 = fit (letterbox), 1 = stretch, 2 = fill (crop), 3 = integer scale
    pub scale_mode: u32,
    /// 0 = VSync (FIFO), 1 = Mailbox (low latency vsync), 2 = Immediate (tearing)
    pub present_mode: u32,
    /// 0 = unlimited
    pub fps_limit: u32,
    pub show_osd: bool,
    /// UI language: "" = automatic (system), "en", "pt", "es".
    pub language: String,
    pub start_fullscreen: bool,
    /// Side-by-side comparator: left half raw capture, right half processed.
    pub compare_split: bool,
    /// Look for a new release on GitHub at start-up and every few hours.
    pub check_updates: bool,
}

impl Default for Settings {
    fn default() -> Self {
        Self {
            video_device: String::new(),
            video_width: 0,
            video_height: 0,
            video_fps: 0.0,
            video_subtype: String::new(),
            color_range: 0,
            color_matrix: 0,
            audio_enabled: true,
            audio_input: String::new(),
            audio_output: String::new(),
            volume: 1.0,
            muted: false,
            audio_delay_ms: 0.0,
            framegen_mode: 2,
            framegen_quality: 1,
            pacing_buffer_ms: 6.0,
            show_motion_vectors: false,
            upscale_mode: 2,
            sharpness: 0.35,
            denoise: 0.15,
            deband: 0.0,
            brightness: 0.0,
            contrast: 1.0,
            saturation: 1.0,
            vibrance: 0.0,
            gamma: 1.0,
            scale_mode: 0,
            present_mode: 0,
            fps_limit: 0,
            show_osd: true,
            language: String::new(),
            start_fullscreen: true,
            compare_split: false,
            check_updates: true,
        }
    }
}

impl Settings {
    fn appdata() -> PathBuf {
        std::env::var_os("APPDATA")
            .map(PathBuf::from)
            .unwrap_or_else(|| PathBuf::from("."))
    }

    pub fn path() -> PathBuf {
        Self::appdata().join("Seamframe").join("settings.json")
    }

    pub fn load() -> Self {
        // One-time migration from the project's old name.
        let path = Self::path();
        let legacy = Self::appdata().join("CapCardFrameGen").join("settings.json");
        if !path.exists() && legacy.exists() {
            if let Some(dir) = path.parent() {
                let _ = std::fs::create_dir_all(dir);
            }
            let _ = std::fs::copy(&legacy, &path);
        }
        match std::fs::read_to_string(Self::path()) {
            Ok(s) => serde_json::from_str(&s).unwrap_or_else(|e| {
                log::warn!("invalid settings.json ({e}), using defaults");
                Self::default()
            }),
            Err(_) => Self::default(),
        }
    }

    pub fn save(&self) {
        let path = Self::path();
        if let Some(dir) = path.parent() {
            let _ = std::fs::create_dir_all(dir);
        }
        match serde_json::to_string_pretty(self) {
            Ok(s) => {
                if let Err(e) = std::fs::write(&path, s) {
                    log::warn!("failed to save settings: {e}");
                }
            }
            Err(e) => log::warn!("failed to serialize settings: {e}"),
        }
    }

    /// Set one field from a JSON value (used by the QML panel). Returns the updated settings.
    pub fn with_value(&self, key: &str, value: serde_json::Value) -> Result<Self, String> {
        let mut obj = serde_json::to_value(self).map_err(|e| e.to_string())?;
        let map = obj.as_object_mut().ok_or("settings is not an object")?;
        if !map.contains_key(key) {
            return Err(format!("unknown setting: {key}"));
        }
        map.insert(key.to_string(), value);
        let mut s: Settings = serde_json::from_value(obj).map_err(|e| e.to_string())?;
        s.sanitize();
        Ok(s)
    }

    pub fn sanitize(&mut self) {
        self.volume = self.volume.clamp(0.0, 2.0);
        self.audio_delay_ms = self.audio_delay_ms.clamp(0.0, 500.0);
        self.pacing_buffer_ms = self.pacing_buffer_ms.clamp(0.0, 100.0);
        self.sharpness = self.sharpness.clamp(0.0, 1.0);
        self.denoise = self.denoise.clamp(0.0, 1.0);
        self.deband = self.deband.clamp(0.0, 1.0);
        self.brightness = self.brightness.clamp(-0.5, 0.5);
        self.contrast = self.contrast.clamp(0.5, 2.0);
        self.saturation = self.saturation.clamp(0.0, 2.0);
        self.vibrance = self.vibrance.clamp(-1.0, 1.0);
        self.gamma = self.gamma.clamp(0.5, 2.0);
        self.framegen_mode = self.framegen_mode.min(2);
        self.framegen_quality = self.framegen_quality.min(2);
        self.upscale_mode = self.upscale_mode.min(2);
        self.scale_mode = self.scale_mode.min(3);
        self.present_mode = self.present_mode.min(2);
        self.color_range = self.color_range.min(2);
        self.color_matrix = self.color_matrix.min(2);
        self.fps_limit = self.fps_limit.min(1000);
        if !matches!(self.language.as_str(), "" | "en" | "pt" | "es") {
            self.language.clear();
        }
    }

    pub fn capture_changed(&self, o: &Settings) -> bool {
        self.video_device != o.video_device
            || self.video_width != o.video_width
            || self.video_height != o.video_height
            || self.video_fps != o.video_fps
            || self.video_subtype != o.video_subtype
    }

    pub fn audio_changed(&self, o: &Settings) -> bool {
        self.audio_enabled != o.audio_enabled
            || self.audio_input != o.audio_input
            || self.audio_output != o.audio_output
            || self.audio_delay_ms != o.audio_delay_ms
    }
}
