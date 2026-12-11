// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

//! Engine: owns the shared state and the worker threads (capture, audio, render).

use crate::settings::Settings;
use parking_lot::{Condvar, Mutex, RwLock};
use serde::Serialize;
use std::collections::VecDeque;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, OnceLock};
use std::thread::JoinHandle;
use std::time::{Duration, Instant};

/// Raw pixel layout of a captured frame.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
pub enum PixelFormat {
    /// Y plane (w x h, 1 byte) followed by interleaved UV plane (w/2 x h/2, 2 bytes).
    Nv12,
    /// Packed Y0 U Y1 V (2 bytes per pixel).
    Yuy2,
    /// B G R X (4 bytes per pixel).
    Bgrx,
}

impl PixelFormat {
    pub fn name(&self) -> &'static str {
        match self {
            PixelFormat::Nv12 => "NV12",
            PixelFormat::Yuy2 => "YUY2",
            PixelFormat::Bgrx => "RGB32",
        }
    }
}

/// One frame from the capture card, tightly packed rows.
pub struct CapturedFrame {
    pub width: u32,
    pub height: u32,
    pub format: PixelFormat,
    pub data: Vec<u8>,
    /// Device timestamp in seconds (from Media Foundation), monotonic.
    pub pts: f64,
    /// Local arrival time.
    pub arrival: Instant,
}

/// Small bounded queue: capture thread pushes, render thread drains.
pub struct FrameQueue {
    q: Mutex<VecDeque<CapturedFrame>>,
    cv: Condvar,
    pool: Mutex<Vec<Vec<u8>>>,
}

impl FrameQueue {
    const MAX: usize = 4;

    fn new() -> Self {
        Self { q: Mutex::new(VecDeque::new()), cv: Condvar::new(), pool: Mutex::new(Vec::new()) }
    }

    pub fn push(&self, f: CapturedFrame) {
        let mut q = self.q.lock();
        while q.len() >= Self::MAX {
            if let Some(old) = q.pop_front() {
                self.recycle(old.data);
            }
        }
        q.push_back(f);
        self.cv.notify_all();
    }

    pub fn drain(&self) -> Vec<CapturedFrame> {
        self.q.lock().drain(..).collect()
    }

    /// Wait until a frame is available or the timeout elapses.
    pub fn wait(&self, timeout: Duration) {
        let mut q = self.q.lock();
        if q.is_empty() {
            self.cv.wait_for(&mut q, timeout);
        }
    }

    pub fn take_buffer(&self, len: usize) -> Vec<u8> {
        let mut v = self.pool.lock().pop().unwrap_or_default();
        v.resize(len, 0);
        v
    }

    pub fn recycle(&self, v: Vec<u8>) {
        let mut p = self.pool.lock();
        if p.len() < 8 {
            p.push(v);
        }
    }
}

#[derive(Clone, Debug, Default, Serialize)]
pub struct VideoFormatInfo {
    pub width: u32,
    pub height: u32,
    pub fps: f32,
    pub subtype: String,
    pub label: String,
}

#[derive(Clone, Debug, Default, Serialize)]
pub struct DeviceLists {
    pub video: Vec<String>,
    pub formats: Vec<VideoFormatInfo>,
    pub audio_in: Vec<String>,
    pub audio_out: Vec<String>,
}

#[derive(Clone, Debug, Default, Serialize)]
pub struct Stats {
    pub capture_device: String,
    pub capture_format: String,
    pub source_width: u32,
    pub source_height: u32,
    pub source_fps: f32,
    /// Frames keep arriving but the picture is uniform (black, blue...): many USB cards
    /// send this when nothing is connected to their HDMI input.
    pub input_blank: bool,
    pub output_fps: f32,
    pub generated_fps: f32,
    pub output_width: u32,
    pub output_height: u32,
    pub frame_time_ms: f32,
    pub pacing_delay_ms: f32,
    pub audio_buffer_ms: f32,
    pub audio_status: String,
    pub gpu_name: String,
    pub present_mode: String,
}

pub struct Shared {
    pub settings: RwLock<Settings>,
    pub settings_ver: AtomicU64,
    pub frames: FrameQueue,
    pub stats: Mutex<Stats>,
    pub devices: Mutex<DeviceLists>,
    pub status: Mutex<String>,
    pub shutdown: AtomicBool,
    pub capture_restart: AtomicBool,
    pub audio_restart: AtomicBool,
    /// Volume as f32 bits (already includes mute).
    pub volume_bits: std::sync::atomic::AtomicU32,
}

impl Shared {
    /// Status for the UI, as "code|arg1|arg2" (translated by qml/I18n.qml).
    pub fn set_status(&self, s: impl Into<String>) {
        let s = s.into();
        log::info!("{s}");
        *self.status.lock() = s;
    }

    pub fn settings(&self) -> Settings {
        self.settings.read().clone()
    }

    pub fn is_shutdown(&self) -> bool {
        self.shutdown.load(Ordering::Relaxed)
    }

    pub fn volume(&self) -> f32 {
        f32::from_bits(self.volume_bits.load(Ordering::Relaxed))
    }

    fn update_volume(&self, s: &Settings) {
        let v = if s.muted { 0.0 } else { s.volume };
        self.volume_bits.store(v.to_bits(), Ordering::Relaxed);
    }
}

pub struct Engine {
    pub shared: Arc<Shared>,
    threads: Mutex<Vec<JoinHandle<()>>>,
    render_started: AtomicBool,
    pub video_hwnd: Mutex<isize>,
}

static ENGINE: OnceLock<Engine> = OnceLock::new();

impl Engine {
    pub fn global() -> &'static Engine {
        ENGINE.get_or_init(|| {
            let settings = Settings::load();
            let shared = Arc::new(Shared {
                settings: RwLock::new(settings.clone()),
                settings_ver: AtomicU64::new(1),
                frames: FrameQueue::new(),
                stats: Mutex::new(Stats::default()),
                devices: Mutex::new(DeviceLists::default()),
                status: Mutex::new("starting".into()),
                shutdown: AtomicBool::new(false),
                capture_restart: AtomicBool::new(false),
                audio_restart: AtomicBool::new(false),
                volume_bits: std::sync::atomic::AtomicU32::new(0),
            });
            shared.update_volume(&settings);
            Engine {
                shared,
                threads: Mutex::new(Vec::new()),
                render_started: AtomicBool::new(false),
                video_hwnd: Mutex::new(0),
            }
        })
    }

    pub fn try_global() -> Option<&'static Engine> {
        ENGINE.get()
    }

    /// Start capture + audio + render once the video HWND exists.
    pub fn start(&self, video_hwnd: isize) {
        if self.render_started.swap(true, Ordering::SeqCst) {
            return;
        }
        *self.video_hwnd.lock() = video_hwnd;
        self.refresh_devices();
        let mut th = self.threads.lock();

        let sh = self.shared.clone();
        th.push(
            std::thread::Builder::new()
                .name("capture".into())
                .spawn(move || crate::capture::capture_thread(sh))
                .expect("spawn capture"),
        );

        let sh = self.shared.clone();
        th.push(
            std::thread::Builder::new()
                .name("audio".into())
                .spawn(move || crate::audio::audio_thread(sh))
                .expect("spawn audio"),
        );

        let sh = self.shared.clone();
        th.push(
            std::thread::Builder::new()
                .name("render".into())
                .spawn(move || crate::render::render_thread(sh, video_hwnd))
                .expect("spawn render"),
        );
    }

    pub fn refresh_devices(&self) {
        let video = crate::capture::list_video_devices().unwrap_or_else(|e| {
            log::warn!("failed to list video devices: {e}");
            Vec::new()
        });
        let (audio_in, audio_out) = crate::audio::list_audio_devices();
        let mut d = self.shared.devices.lock();
        d.video = video;
        d.audio_in = audio_in;
        d.audio_out = audio_out;
    }

    pub fn apply_settings(&self, new: Settings) {
        let old = self.shared.settings();
        if old == new {
            return;
        }
        let capture = new.capture_changed(&old);
        let audio = new.audio_changed(&old);
        self.shared.update_volume(&new);
        *self.shared.settings.write() = new.clone();
        self.shared.settings_ver.fetch_add(1, Ordering::SeqCst);
        if capture {
            self.shared.capture_restart.store(true, Ordering::SeqCst);
        }
        if audio {
            self.shared.audio_restart.store(true, Ordering::SeqCst);
        }
        new.save();
    }

    pub fn shutdown(&self) {
        if self.shared.shutdown.swap(true, Ordering::SeqCst) {
            return;
        }
        // Watchdog: if a worker thread hangs (e.g. a driver call blocked on the capture card),
        // never leave a window-less process behind holding the device.
        std::thread::spawn(|| {
            std::thread::sleep(Duration::from_secs(3));
            log::warn!("shutdown took too long, forcing exit");
            std::process::exit(0);
        });
        self.shared.settings.read().save();
        self.shared.frames.cv.notify_all();
        let handles: Vec<_> = self.threads.lock().drain(..).collect();
        for h in handles {
            let _ = h.join();
        }
    }
}
