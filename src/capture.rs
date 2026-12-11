// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

//! Video capture from a UVC capture card (Fifine etc.) through Media Foundation's Source Reader.

use crate::engine::{CapturedFrame, PixelFormat, Shared, VideoFormatInfo};
use std::sync::Arc;
use std::sync::atomic::Ordering;
use std::time::{Duration, Instant};
use windows::Win32::Media::MediaFoundation::*;
use windows::Win32::System::Com::{COINIT_MULTITHREADED, CoInitializeEx, CoTaskMemFree, CoUninitialize};
use windows::core::{GUID, Interface, PWSTR};

const FIRST_VIDEO: u32 = MF_SOURCE_READER_FIRST_VIDEO_STREAM.0 as u32;

/// Keywords used to auto-detect the capture card.
const AUTO_KEYWORDS: &[&str] = &["fifine", "capture", "hdmi", "usb3", "usb video", "cam link", "uvc"];

/// COM + Media Foundation init for the current thread. Only undoes what it actually did
/// (the Qt GUI thread is already initialised as STA, so CoInitializeEx may fail there).
struct ComGuard {
    com: bool,
    mf: bool,
}
impl ComGuard {
    fn new() -> Self {
        unsafe {
            let com = CoInitializeEx(None, COINIT_MULTITHREADED).is_ok();
            let mf = MFStartup(MF_VERSION, MFSTARTUP_FULL).is_ok();
            ComGuard { com, mf }
        }
    }
}
impl Drop for ComGuard {
    fn drop(&mut self) {
        unsafe {
            if self.mf {
                let _ = MFShutdown();
            }
            if self.com {
                CoUninitialize();
            }
        }
    }
}

fn subtype_name(g: &GUID) -> String {
    let known: &[(GUID, &str)] = &[
        (MFVideoFormat_MJPG, "MJPG"),
        (MFVideoFormat_NV12, "NV12"),
        (MFVideoFormat_YUY2, "YUY2"),
        (MFVideoFormat_RGB32, "RGB32"),
        (MFVideoFormat_RGB24, "RGB24"),
        (MFVideoFormat_I420, "I420"),
        (MFVideoFormat_H264, "H264"),
        (MFVideoFormat_HEVC, "HEVC"),
        (MFVideoFormat_UYVY, "UYVY"),
        (MFVideoFormat_ARGB32, "ARGB32"),
    ];
    for (k, n) in known {
        if k == g {
            return n.to_string();
        }
    }
    // FourCC style subtypes: first 4 bytes are the fourcc.
    let b = g.data1.to_le_bytes();
    if b.iter().all(|c| c.is_ascii_graphic()) {
        return String::from_utf8_lossy(&b).to_string();
    }
    format!("{g:?}")
}

struct DeviceEntry {
    name: String,
    activate: IMFActivate,
}

fn enum_devices() -> windows::core::Result<Vec<DeviceEntry>> {
    unsafe {
        let mut attrs: Option<IMFAttributes> = None;
        MFCreateAttributes(&mut attrs, 1)?;
        let attrs = attrs.unwrap();
        attrs.SetGUID(&MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE, &MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE_VIDCAP_GUID)?;
        let mut list: *mut Option<IMFActivate> = std::ptr::null_mut();
        let mut count = 0u32;
        MFEnumDeviceSources(&attrs, &mut list, &mut count)?;
        let mut out = Vec::new();
        for i in 0..count as usize {
            if let Some(act) = (*list.add(i)).take() {
                let mut pw = PWSTR::null();
                let mut len = 0u32;
                let name = if act.GetAllocatedString(&MF_DEVSOURCE_ATTRIBUTE_FRIENDLY_NAME, &mut pw, &mut len).is_ok() {
                    let s = pw.to_string().unwrap_or_default();
                    CoTaskMemFree(Some(pw.0 as _));
                    s
                } else {
                    format!("Device {i}")
                };
                out.push(DeviceEntry { name, activate: act });
            }
        }
        if !list.is_null() {
            CoTaskMemFree(Some(list as _));
        }
        Ok(out)
    }
}

pub fn list_video_devices() -> windows::core::Result<Vec<String>> {
    let _com = ComGuard::new();
    Ok(enum_devices()?.into_iter().map(|d| d.name).collect())
}

fn pick_device(devs: Vec<DeviceEntry>, wanted: &str) -> Option<DeviceEntry> {
    if !wanted.is_empty() {
        if let Some(i) = devs.iter().position(|d| d.name == wanted) {
            return devs.into_iter().nth(i);
        }
    }
    let lower: Vec<String> = devs.iter().map(|d| d.name.to_lowercase()).collect();
    for kw in AUTO_KEYWORDS {
        if let Some(i) = lower.iter().position(|n| n.contains(kw)) {
            return devs.into_iter().nth(i);
        }
    }
    devs.into_iter().next()
}

#[derive(Clone)]
struct NativeType {
    index: u32,
    info: VideoFormatInfo,
    subtype: GUID,
}

fn read_native_types(reader: &IMFSourceReader) -> Vec<NativeType> {
    let mut out = Vec::new();
    let mut i = 0u32;
    loop {
        let mt = match unsafe { reader.GetNativeMediaType(FIRST_VIDEO, i) } {
            Ok(m) => m,
            Err(_) => break,
        };
        unsafe {
            let subtype = mt.GetGUID(&MF_MT_SUBTYPE).unwrap_or_default();
            let size = mt.GetUINT64(&MF_MT_FRAME_SIZE).unwrap_or(0);
            let rate = mt.GetUINT64(&MF_MT_FRAME_RATE).unwrap_or(0);
            let (w, h) = ((size >> 32) as u32, (size & 0xffff_ffff) as u32);
            let (num, den) = ((rate >> 32) as u32, (rate & 0xffff_ffff) as u32);
            let fps = if den > 0 { num as f32 / den as f32 } else { 0.0 };
            let st = subtype_name(&subtype);
            let label = format!("{w}x{h} @ {fps:.2} fps ({st})");
            out.push(NativeType {
                index: i,
                info: VideoFormatInfo { width: w, height: h, fps, subtype: st, label },
                subtype,
            });
        }
        i += 1;
    }
    out
}

fn choose_type(types: &[NativeType], s: &crate::settings::Settings) -> Option<NativeType> {
    if types.is_empty() {
        return None;
    }
    // Exact match first.
    if s.video_width > 0 && s.video_height > 0 {
        let matches: Vec<&NativeType> = types
            .iter()
            .filter(|t| t.info.width == s.video_width && t.info.height == s.video_height)
            .filter(|t| s.video_fps <= 0.0 || (t.info.fps - s.video_fps).abs() < 0.6)
            .filter(|t| s.video_subtype.is_empty() || t.info.subtype == s.video_subtype)
            .collect();
        if let Some(t) = matches.first() {
            return Some((*t).clone());
        }
    }
    // Auto: prefer up to 1080p area, then highest fps, then area, then uncompressed formats.
    let cap = 1920u64 * 1080;
    let decodable = |t: &&NativeType| {
        t.subtype == MFVideoFormat_MJPG
            || t.subtype == MFVideoFormat_NV12
            || t.subtype == MFVideoFormat_YUY2
            || t.subtype == MFVideoFormat_RGB32
    };
    let pool: Vec<&NativeType> = {
        let d: Vec<&NativeType> = types.iter().filter(decodable).collect();
        if d.is_empty() { types.iter().collect() } else { d }
    };
    pool.into_iter()
        .max_by(|a, b| {
            let ka = (
                (a.info.width as u64 * a.info.height as u64).min(cap),
                (a.info.fps * 100.0) as i64,
                a.info.width as u64 * a.info.height as u64,
                (a.subtype != MFVideoFormat_MJPG) as u8,
            );
            let kb = (
                (b.info.width as u64 * b.info.height as u64).min(cap),
                (b.info.fps * 100.0) as i64,
                b.info.width as u64 * b.info.height as u64,
                (b.subtype != MFVideoFormat_MJPG) as u8,
            );
            ka.cmp(&kb)
        })
        .cloned()
}

fn try_output(reader: &IMFSourceReader, sub: &GUID) -> bool {
    unsafe {
        let Ok(mt) = MFCreateMediaType() else { return false };
        if mt.SetGUID(&MF_MT_MAJOR_TYPE, &MFMediaType_Video).is_err() || mt.SetGUID(&MF_MT_SUBTYPE, sub).is_err() {
            return false;
        }
        reader.SetCurrentMediaType(FIRST_VIDEO, None, &mt).is_ok()
    }
}

struct OpenDevice {
    reader: IMFSourceReader,
    source: IMFMediaSource,
    width: u32,
    height: u32,
    format: PixelFormat,
    name: String,
    label: String,
}

fn open_device(shared: &Shared) -> Result<OpenDevice, String> {
    let s = shared.settings();
    let devs = enum_devices().map_err(|e| format!("enum_failed|{e}"))?;
    let dev = pick_device(devs, &s.video_device).ok_or("no_device")?;
    unsafe {
        let source: IMFMediaSource = dev.activate.ActivateObject().map_err(|e| format!("open_failed|{}|{e}", dev.name))?;
        let mut attrs: Option<IMFAttributes> = None;
        MFCreateAttributes(&mut attrs, 4).map_err(|e| format!("reader_failed|{e}"))?;
        let attrs = attrs.unwrap();
        // Lets the reader insert the MJPEG decoder / colour converter as needed.
        let _ = attrs.SetUINT32(&MF_SOURCE_READER_ENABLE_ADVANCED_VIDEO_PROCESSING, 1);
        let _ = attrs.SetUINT32(&MF_READWRITE_DISABLE_CONVERTERS, 0);
        let _ = attrs.SetUINT32(&MF_LOW_LATENCY, 1);
        let reader = MFCreateSourceReaderFromMediaSource(&source, &attrs).map_err(|e| format!("reader_failed|{e}"))?;
        let _ = reader.SetStreamSelection(MF_SOURCE_READER_ALL_STREAMS.0 as u32, false);
        let _ = reader.SetStreamSelection(FIRST_VIDEO, true);

        let types = read_native_types(&reader);
        {
            let mut d = shared.devices.lock();
            let mut infos: Vec<VideoFormatInfo> = types.iter().map(|t| t.info.clone()).collect();
            infos.sort_by(|a, b| {
                (b.width * b.height, (b.fps * 100.0) as i64, b.subtype.clone()).cmp(&(a.width * a.height, (a.fps * 100.0) as i64, a.subtype.clone()))
            });
            infos.dedup_by(|a, b| a.label == b.label);
            d.formats = infos;
        }
        let chosen = choose_type(&types, &s).ok_or("no_formats")?;
        let native = reader.GetNativeMediaType(FIRST_VIDEO, chosen.index).map_err(|e| format!("reader_failed|{e}"))?;
        // Select the native format on the device itself.
        reader
            .SetCurrentMediaType(FIRST_VIDEO, None, &native)
            .map_err(|e| format!("format_rejected|{}|{e}", chosen.info.label))?;

        // Output format: keep raw if already GPU-friendly, otherwise decode to NV12 / YUY2 / RGB32.
        let format = if chosen.subtype == MFVideoFormat_NV12 {
            PixelFormat::Nv12
        } else if chosen.subtype == MFVideoFormat_YUY2 {
            PixelFormat::Yuy2
        } else if chosen.subtype == MFVideoFormat_RGB32 {
            PixelFormat::Bgrx
        } else if try_output(&reader, &MFVideoFormat_NV12) {
            PixelFormat::Nv12
        } else if try_output(&reader, &MFVideoFormat_YUY2) {
            PixelFormat::Yuy2
        } else if try_output(&reader, &MFVideoFormat_RGB32) {
            PixelFormat::Bgrx
        } else {
            return Err(format!("cannot_decode|{}", chosen.info.subtype));
        };

        let cur = reader.GetCurrentMediaType(FIRST_VIDEO).map_err(|e| format!("reader_failed|{e}"))?;
        let size = cur.GetUINT64(&MF_MT_FRAME_SIZE).unwrap_or(0);
        let (mut width, mut height) = ((size >> 32) as u32, (size & 0xffff_ffff) as u32);
        if width == 0 || height == 0 {
            width = chosen.info.width;
            height = chosen.info.height;
        }
        let label = format!("{} -> {}", chosen.info.label, format.name());
        Ok(OpenDevice { reader, source, width, height, format, name: dev.name, label })
    }
}

/// Copies the sample into a tightly packed buffer.
fn copy_sample(sample: &IMFSample, dev: &OpenDevice, shared: &Shared) -> Option<Vec<u8>> {
    let (w, h) = (dev.width as usize, dev.height as usize);
    let (row_bytes, rows, chroma_rows): (usize, usize, usize) = match dev.format {
        PixelFormat::Nv12 => (w, h, h / 2),
        PixelFormat::Yuy2 => (w * 2, h, 0),
        PixelFormat::Bgrx => (w * 4, h, 0),
    };
    let total = row_bytes * (rows + chroma_rows);
    unsafe {
        let buf = sample.GetBufferByIndex(0).ok()?;
        let mut out = shared.frames.take_buffer(total);

        if let Ok(b2) = buf.cast::<IMF2DBuffer2>() {
            let mut scan0: *mut u8 = std::ptr::null_mut();
            let mut pitch: i32 = 0;
            let mut start: *mut u8 = std::ptr::null_mut();
            let mut len: u32 = 0;
            if b2.Lock2DSize(MF2DBuffer_LockFlags_Read, &mut scan0, &mut pitch, &mut start, &mut len).is_ok() {
                let ok = copy_planes(scan0, pitch as isize, start, len as usize, &mut out, row_bytes, rows, chroma_rows);
                let _ = b2.Unlock2D();
                if ok {
                    return Some(out);
                }
            }
        }
        // Fallback: contiguous buffer, assume tightly packed rows (or stride from length).
        let mut ptr: *mut u8 = std::ptr::null_mut();
        let mut max = 0u32;
        let mut cur = 0u32;
        if buf.Lock(&mut ptr, Some(&mut max), Some(&mut cur)).is_ok() {
            let len = cur as usize;
            let all_rows = rows + chroma_rows;
            let pitch = if all_rows > 0 { (len / all_rows).max(row_bytes) } else { row_bytes };
            let ok = copy_planes(ptr, pitch as isize, ptr, len, &mut out, row_bytes, rows, chroma_rows);
            let _ = buf.Unlock();
            if ok {
                return Some(out);
            }
        }
        shared.frames.recycle(out);
        None
    }
}

#[allow(clippy::too_many_arguments)]
unsafe fn copy_planes(
    scan0: *const u8,
    pitch: isize,
    start: *const u8,
    len: usize,
    out: &mut [u8],
    row_bytes: usize,
    rows: usize,
    chroma_rows: usize,
) -> bool {
    if scan0.is_null() || pitch.unsigned_abs() < row_bytes {
        return false;
    }
    let end = unsafe { start.add(len) };
    let in_range = |p: *const u8, n: usize| p >= start && unsafe { p.add(n) } <= end;
    for y in 0..rows {
        let src = unsafe { scan0.offset(pitch * y as isize) };
        if !in_range(src, row_bytes) {
            return false;
        }
        unsafe { std::ptr::copy_nonoverlapping(src, out.as_mut_ptr().add(y * row_bytes), row_bytes) };
    }
    if chroma_rows > 0 {
        // NV12: chroma plane follows the (possibly height-aligned) luma plane.
        let luma_rows_in_buf = if pitch > 0 { (len / pitch as usize) * 2 / 3 } else { rows };
        let luma_rows_in_buf = luma_rows_in_buf.max(rows);
        let uv0 = unsafe { scan0.offset(pitch * luma_rows_in_buf as isize) };
        for y in 0..chroma_rows {
            let src = unsafe { uv0.offset(pitch * y as isize) };
            if !in_range(src, row_bytes) {
                return false;
            }
            unsafe { std::ptr::copy_nonoverlapping(src, out.as_mut_ptr().add((rows + y) * row_bytes), row_bytes) };
        }
    }
    true
}

pub fn capture_thread(shared: Arc<Shared>) {
    let _com = ComGuard::new();
    while !shared.is_shutdown() {
        shared.capture_restart.store(false, Ordering::SeqCst);
        let dev = match open_device(&shared) {
            Ok(d) => d,
            Err(e) => {
                shared.set_status(e);
                wait_or_restart(&shared, Duration::from_secs(2));
                continue;
            }
        };
        shared.set_status(format!("capturing|{}|{}", dev.name, dev.label));
        {
            let mut st = shared.stats.lock();
            st.capture_device = dev.name.clone();
            st.capture_format = dev.label.clone();
            st.source_width = dev.width;
            st.source_height = dev.height;
        }

        let mut fps_count = 0u32;
        let mut fps_t0 = Instant::now();
        let mut errors = 0u32;
        let mut blank = BlankDetector::default();
        loop {
            if shared.is_shutdown() || shared.capture_restart.load(Ordering::SeqCst) {
                break;
            }
            let mut flags = 0u32;
            let mut ts = 0i64;
            let mut sample: Option<IMFSample> = None;
            let r = unsafe { dev.reader.ReadSample(FIRST_VIDEO, 0, None, Some(&mut flags), Some(&mut ts), Some(&mut sample)) };
            if let Err(e) = r {
                errors += 1;
                if errors > 30 {
                    shared.set_status(format!("read_error|{e}"));
                    break;
                }
                std::thread::sleep(Duration::from_millis(10));
                continue;
            }
            if flags & (MF_SOURCE_READERF_ERROR.0 as u32 | MF_SOURCE_READERF_ENDOFSTREAM.0 as u32) != 0 {
                shared.set_status("disconnected");
                break;
            }
            if flags & MF_SOURCE_READERF_CURRENTMEDIATYPECHANGED.0 as u32 != 0 {
                // Format changed on the fly; reopen to re-read dimensions.
                break;
            }
            let Some(sample) = sample else { continue };
            errors = 0;
            let arrival = Instant::now();
            if let Some(data) = copy_sample(&sample, &dev, &shared) {
                if let Some(state) = blank.feed(&data, dev.format, dev.width as usize, dev.height as usize, arrival) {
                    log::info!("capture input {}", if state { "is blank (no HDMI signal)" } else { "has a picture" });
                    shared.stats.lock().input_blank = state;
                }
                shared.frames.push(CapturedFrame {
                    width: dev.width,
                    height: dev.height,
                    format: dev.format,
                    data,
                    pts: ts as f64 * 1e-7,
                    arrival,
                });
                fps_count += 1;
            }
            let el = fps_t0.elapsed().as_secs_f32();
            if el >= 1.0 {
                shared.stats.lock().source_fps = fps_count as f32 / el;
                fps_count = 0;
                fps_t0 = Instant::now();
            }
        }
        // No more frames: make the UI show "no signal" instead of a stale rate.
        {
            let mut st = shared.stats.lock();
            st.source_fps = 0.0;
            st.input_blank = false;
        }
        unsafe {
            let _ = dev.source.Shutdown();
        }
        drop(dev);
        if !shared.is_shutdown() && !shared.capture_restart.load(Ordering::SeqCst) {
            wait_or_restart(&shared, Duration::from_millis(1500));
        }
    }
}

fn wait_or_restart(shared: &Shared, d: Duration) {
    let t0 = Instant::now();
    while t0.elapsed() < d && !shared.is_shutdown() && !shared.capture_restart.load(Ordering::SeqCst) {
        std::thread::sleep(Duration::from_millis(50));
    }
}

/// Detects a capture input that delivers frames without a picture. Many USB cards (MS2109,
/// MS2130 and similar) keep streaming a uniform black or blue frame when their HDMI input has
/// no signal, so a frame rate check alone cannot tell.
///
/// A frame counts as uniform when almost all sampled luma values sit within a few levels of
/// each other. The state flips to blank only after `HOLD` of uniform frames, so fades and
/// short black transitions do not trigger it, and back on the first frame with content.
#[derive(Default)]
struct BlankDetector {
    frame: u32,
    uniform_since: Option<Instant>,
    blank: bool,
}

impl BlankDetector {
    /// Analyse every Nth frame; the decision needs seconds, not frames.
    const EVERY: u32 = 4;
    const HOLD: Duration = Duration::from_millis(2500);
    /// Sampling step in pixels, both directions.
    const STEP: usize = 4;
    /// Max spread (in 8-bit levels) between the low and high percentiles.
    const MAX_SPREAD: usize = 10;
    /// Fraction of samples ignored at each end (noise, dead pixels).
    const TAIL: f64 = 0.0001;

    /// Returns Some(new_state) when the blank state changes.
    fn feed(&mut self, data: &[u8], format: PixelFormat, w: usize, h: usize, now: Instant) -> Option<bool> {
        self.frame = self.frame.wrapping_add(1);
        if self.frame % Self::EVERY != 0 {
            return None;
        }
        let uniform = is_uniform(data, format, w, h);
        let next = match (uniform, self.uniform_since) {
            (false, _) => {
                self.uniform_since = None;
                false
            }
            (true, None) => {
                self.uniform_since = Some(now);
                self.blank
            }
            (true, Some(t0)) => self.blank || now.duration_since(t0) >= Self::HOLD,
        };
        if next != self.blank {
            self.blank = next;
            Some(next)
        } else {
            None
        }
    }
}

fn is_uniform(data: &[u8], format: PixelFormat, w: usize, h: usize) -> bool {
    let step = BlankDetector::STEP;
    if w < step || h < step {
        return false;
    }
    let (row_bytes, px_bytes) = match format {
        PixelFormat::Nv12 => (w, 1),
        PixelFormat::Yuy2 => (w * 2, 2),
        PixelFormat::Bgrx => (w * 4, 4),
    };
    if data.len() < row_bytes * h {
        return false;
    }
    let mut hist = [0u32; 256];
    let mut n = 0u32;
    for y in (0..h).step_by(step) {
        let row = &data[y * row_bytes..(y + 1) * row_bytes];
        for x in (0..w).step_by(step) {
            let p = x * px_bytes;
            let luma = match format {
                // NV12 luma plane and YUY2 (Y0 U Y1 V): the Y byte is first.
                PixelFormat::Nv12 | PixelFormat::Yuy2 => row[p] as usize,
                // B G R X; approximate Rec.709 weights.
                PixelFormat::Bgrx => (row[p] as usize + 5 * row[p + 1] as usize + 2 * row[p + 2] as usize) >> 3,
            };
            hist[luma] += 1;
            n += 1;
        }
    }
    let tail = ((n as f64 * BlankDetector::TAIL).ceil() as u32).max(1);
    let percentile = |from_top: bool| {
        let mut acc = 0u32;
        for i in 0..256 {
            let v = if from_top { 255 - i } else { i };
            acc += hist[v];
            if acc >= tail {
                return v;
            }
        }
        if from_top { 0 } else { 255 }
    };
    let (lo, hi) = (percentile(false), percentile(true));
    hi.saturating_sub(lo) <= BlankDetector::MAX_SPREAD
}

#[cfg(test)]
mod blank_tests {
    use super::*;

    fn nv12(w: usize, h: usize, fill: u8) -> Vec<u8> {
        let mut v = vec![fill; w * h];
        v.extend(std::iter::repeat_n(128u8, w * h / 2));
        v
    }

    #[test]
    fn uniform_frames() {
        let (w, h) = (1920, 1080);
        assert!(is_uniform(&nv12(w, h, 16), PixelFormat::Nv12, w, h));
        // Light noise (+-3 levels) still counts as uniform.
        let mut noisy = nv12(w, h, 16);
        for (i, px) in noisy[..w * h].iter_mut().enumerate() {
            *px = 16 + (i % 7) as u8;
        }
        assert!(is_uniform(&noisy, PixelFormat::Nv12, w, h));
        // A blue screen in BGRX.
        let blue: Vec<u8> = std::iter::repeat_n([200u8, 40, 10, 255], w * h).flatten().collect();
        assert!(is_uniform(&blue, PixelFormat::Bgrx, w, h));
    }

    #[test]
    fn content_is_not_uniform() {
        let (w, h) = (1920, 1080);
        // Black frame with a small 48x48 loading icon in a corner.
        let mut f = nv12(w, h, 16);
        for y in 1000..1048 {
            for x in 1840..1888 {
                f[y * w + x] = 235;
            }
        }
        assert!(!is_uniform(&f, PixelFormat::Nv12, w, h));
        // A gradient.
        let mut g = nv12(w, h, 0);
        for y in 0..h {
            for x in 0..w {
                g[y * w + x] = (x * 255 / w) as u8;
            }
        }
        assert!(!is_uniform(&g, PixelFormat::Nv12, w, h));
    }

    #[test]
    fn hold_before_blank_and_instant_recovery() {
        let (w, h) = (640, 360);
        let black = nv12(w, h, 16);
        let mut pic = nv12(w, h, 16);
        pic[..w * h / 2].fill(200);
        let mut d = BlankDetector::default();
        let t0 = Instant::now();
        let mut changes = vec![];
        for i in 0..200u32 {
            let t = t0 + Duration::from_millis(i as u64 * 16);
            let frame = if i < 190 { &black } else { &pic };
            if let Some(s) = d.feed(frame, PixelFormat::Nv12, w, h, t) {
                changes.push((i, s));
            }
        }
        assert_eq!(changes.len(), 2, "{changes:?}");
        let (on_at, on) = changes[0];
        assert!(on && on_at as u64 * 16 >= 2500, "{changes:?}");
        assert_eq!(changes[1].1, false);
        assert!(changes[1].0 >= 190 && changes[1].0 < 190 + BlankDetector::EVERY);
    }
}
