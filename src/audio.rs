// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

//! Audio passthrough: capture card audio input -> chosen output device.
//! Uses a ring buffer with gentle resampling to absorb clock drift between the two devices,
//! plus a configurable delay to line audio up with the (buffered) processed video.

use crate::engine::Shared;
use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use cpal::{FromSample, Sample, SampleFormat, SizedSample, StreamConfig};
use parking_lot::Mutex;
use std::collections::VecDeque;
use std::sync::Arc;
use std::sync::atomic::Ordering;
use std::time::Duration;

const AUTO_KEYWORDS: &[&str] = &["fifine", "capture", "hdmi", "usb3", "digital audio interface", "cam link", "video"];
/// Base latency target of the ring buffer (ms) before the user delay is added.
const BASE_TARGET_MS: f64 = 30.0;

fn device_name(d: &cpal::Device) -> String {
    d.description().map(|x| x.name().to_string()).unwrap_or_else(|_| "?".into())
}

pub fn list_audio_devices() -> (Vec<String>, Vec<String>) {
    let host = cpal::default_host();
    let ins = host
        .input_devices()
        .map(|it| it.map(|d| device_name(&d)).collect())
        .unwrap_or_default();
    let outs = host
        .output_devices()
        .map(|it| it.map(|d| device_name(&d)).collect())
        .unwrap_or_default();
    (ins, outs)
}

fn find_input(host: &cpal::Host, wanted: &str) -> Option<cpal::Device> {
    let devs: Vec<cpal::Device> = host.input_devices().ok()?.collect();
    if !wanted.is_empty() {
        if let Some(d) = devs.iter().find(|d| device_name(d) == wanted) {
            return Some(d.clone());
        }
    }
    let names: Vec<String> = devs.iter().map(|d| device_name(d).to_lowercase()).collect();
    for kw in AUTO_KEYWORDS {
        if let Some(i) = names.iter().position(|n| n.contains(kw)) {
            return Some(devs[i].clone());
        }
    }
    // Never fall back to the default microphone: that would be surprising.
    None
}

fn find_output(host: &cpal::Host, wanted: &str) -> Option<cpal::Device> {
    if !wanted.is_empty() {
        if let Ok(mut it) = host.output_devices() {
            if let Some(d) = it.find(|d| device_name(d) == wanted) {
                return Some(d);
            }
        }
    }
    host.default_output_device()
}

struct Ring {
    data: VecDeque<[f32; 2]>,
    in_rate: f64,
    primed: bool,
}

struct Streams {
    _input: cpal::Stream,
    _output: cpal::Stream,
    ring: Arc<Mutex<Ring>>,
    desc: String,
}

fn build_input<T>(dev: &cpal::Device, cfg: &StreamConfig, ring: Arc<Mutex<Ring>>) -> Result<cpal::Stream, String>
where
    T: SizedSample,
    f32: FromSample<T>,
{
    let ch = cfg.channels as usize;
    let max_frames = cfg.sample_rate as usize; // 1 s cap
    dev.build_input_stream::<T, _, _>(
        cfg.clone(),
        move |data: &[T], _| {
            let mut r = ring.lock();
            for f in data.chunks(ch) {
                let l = f32::from_sample(f[0]);
                let rr = if ch > 1 { f32::from_sample(f[1]) } else { l };
                r.data.push_back([l, rr]);
            }
            while r.data.len() > max_frames {
                r.data.pop_front();
            }
        },
        |e| log::warn!("audio input stream error: {e}"),
        None,
    )
    .map_err(|e| format!("error|{e}"))
}

fn build_output<T>(
    dev: &cpal::Device,
    cfg: &StreamConfig,
    ring: Arc<Mutex<Ring>>,
    shared: Arc<Shared>,
    delay_ms: f64,
) -> Result<cpal::Stream, String>
where
    T: SizedSample + FromSample<f32>,
{
    let ch = cfg.channels as usize;
    let out_rate = cfg.sample_rate as f64;
    let mut frac = 0.0f64;
    let target_ms = BASE_TARGET_MS + delay_ms;
    dev.build_output_stream::<T, _, _>(
        cfg.clone(),
        move |out: &mut [T], _| {
            let vol = shared.volume();
            let mut r = ring.lock();
            let in_rate = r.in_rate;
            let fill_ms = r.data.len() as f64 / in_rate * 1000.0;
            if !r.primed && fill_ms >= target_ms {
                r.primed = true;
            }
            // Too much buffered (e.g. after a hiccup): jump back to target.
            if fill_ms > target_ms + 150.0 {
                let keep = (target_ms / 1000.0 * in_rate) as usize;
                let drop_n = r.data.len().saturating_sub(keep);
                r.data.drain(..drop_n);
            }
            let fill_ms = r.data.len() as f64 / in_rate * 1000.0;
            // Drift control: +-0.5% speed max.
            let corr = ((fill_ms - target_ms) / 1000.0 * 0.5).clamp(-0.005, 0.005);
            let step = in_rate / out_rate * (1.0 + corr);
            for frame in out.chunks_mut(ch) {
                let (l, rr) = if r.primed && r.data.len() >= 2 {
                    while frac >= 1.0 && r.data.len() > 2 {
                        r.data.pop_front();
                        frac -= 1.0;
                    }
                    let a = r.data[0];
                    let b = r.data[1];
                    let f = frac.min(1.0) as f32;
                    frac += step;
                    (a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f)
                } else {
                    r.primed = false;
                    (0.0, 0.0)
                };
                let (l, rr) = ((l * vol).clamp(-1.0, 1.0), (rr * vol).clamp(-1.0, 1.0));
                if ch == 1 {
                    frame[0] = T::from_sample((l + rr) * 0.5);
                } else {
                    for (i, s) in frame.iter_mut().enumerate() {
                        *s = T::from_sample(match i {
                            0 => l,
                            1 => rr,
                            _ => 0.0,
                        });
                    }
                }
            }
        },
        |e| log::warn!("audio output stream error: {e}"),
        None,
    )
    .map_err(|e| format!("error|{e}"))
}

fn start_streams(shared: &Arc<Shared>) -> Result<Streams, String> {
    let s = shared.settings();
    let host = cpal::default_host();
    let input = find_input(&host, &s.audio_input).ok_or("no_input")?;
    let output = find_output(&host, &s.audio_output).ok_or("no_output")?;
    let in_cfg = input.default_input_config().map_err(|e| format!("error|{e}"))?;
    let out_cfg = output.default_output_config().map_err(|e| format!("error|{e}"))?;

    let ring = Arc::new(Mutex::new(Ring {
        data: VecDeque::with_capacity(96_000),
        in_rate: in_cfg.sample_rate() as f64,
        primed: false,
    }));

    let icfg = in_cfg.config();
    let input_stream = match in_cfg.sample_format() {
        SampleFormat::F32 => build_input::<f32>(&input, &icfg, ring.clone()),
        SampleFormat::I16 => build_input::<i16>(&input, &icfg, ring.clone()),
        SampleFormat::I32 => build_input::<i32>(&input, &icfg, ring.clone()),
        SampleFormat::U16 => build_input::<u16>(&input, &icfg, ring.clone()),
        SampleFormat::U8 => build_input::<u8>(&input, &icfg, ring.clone()),
        f => Err(format!("error|unsupported input sample format {f:?}")),
    }?;
    let ocfg = out_cfg.config();
    let delay = s.audio_delay_ms as f64;
    let output_stream = match out_cfg.sample_format() {
        SampleFormat::F32 => build_output::<f32>(&output, &ocfg, ring.clone(), shared.clone(), delay),
        SampleFormat::I16 => build_output::<i16>(&output, &ocfg, ring.clone(), shared.clone(), delay),
        SampleFormat::I32 => build_output::<i32>(&output, &ocfg, ring.clone(), shared.clone(), delay),
        SampleFormat::U16 => build_output::<u16>(&output, &ocfg, ring.clone(), shared.clone(), delay),
        SampleFormat::U8 => build_output::<u8>(&output, &ocfg, ring.clone(), shared.clone(), delay),
        f => Err(format!("error|unsupported output sample format {f:?}")),
    }?;
    input_stream.play().map_err(|e| format!("error|{e}"))?;
    output_stream.play().map_err(|e| format!("error|{e}"))?;
    let desc = format!(
        "{} ({} Hz, {} ch) -> {} ({} Hz)",
        device_name(&input),
        in_cfg.sample_rate(),
        in_cfg.channels(),
        device_name(&output),
        out_cfg.sample_rate()
    );
    Ok(Streams { _input: input_stream, _output: output_stream, ring, desc })
}

pub fn audio_thread(shared: Arc<Shared>) {
    while !shared.is_shutdown() {
        shared.audio_restart.store(false, Ordering::SeqCst);
        let enabled = shared.settings().audio_enabled;
        let streams = if enabled {
            match start_streams(&shared) {
                Ok(s) => {
                    log::info!("Audio: {}", s.desc);
                    shared.stats.lock().audio_status = format!("ok|{}", s.desc);
                    Some(s)
                }
                Err(e) => {
                    log::warn!("audio: {e}");
                    shared.stats.lock().audio_status = e;
                    None
                }
            }
        } else {
            shared.stats.lock().audio_status = "disabled".into();
            None
        };
        // Wait for restart / shutdown. Retry failed opens every 3 s.
        let mut waited = 0u32;
        loop {
            std::thread::sleep(Duration::from_millis(100));
            waited += 100;
            if let Some(s) = &streams {
                let r = s.ring.lock();
                let ms = r.data.len() as f64 / r.in_rate * 1000.0;
                drop(r);
                shared.stats.lock().audio_buffer_ms = ms as f32;
            }
            if shared.is_shutdown() || shared.audio_restart.load(Ordering::SeqCst) {
                break;
            }
            if streams.is_none() && enabled && waited >= 3000 {
                break;
            }
        }
        drop(streams);
    }
}
