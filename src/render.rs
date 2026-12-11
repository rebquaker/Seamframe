// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

//! GPU pipeline (wgpu): upload -> YUV->RGB -> pre-filters -> motion estimation ->
//! frame interpolation -> upscaling (FSR1 EASU / bicubic / bilinear) -> RCAS -> present.

use crate::engine::{CapturedFrame, PixelFormat, Shared};
use crate::settings::Settings;
use crate::video_window::client_size;
use std::num::NonZeroIsize;
use std::sync::Arc;
use std::sync::atomic::Ordering;
use std::time::{Duration, Instant};

const HIST: usize = 4;
const LEVELS: usize = 3; // pyramid: 1/2, 1/4, 1/8 of source
const RGBA16: wgpu::TextureFormat = wgpu::TextureFormat::Rgba16Float;

pub fn render_thread(shared: Arc<Shared>, hwnd: isize) {
    match Renderer::new(shared.clone(), hwnd) {
        Ok(mut r) => r.run(),
        Err(e) => shared.set_status(format!("Falha ao iniciar GPU: {e}")),
    }
}

// ----------------------------------------------------------------------------------------
// Uniform parameter blocks (all vec4-aligned to match WGSL).

#[repr(C)]
#[derive(Clone, Copy, bytemuck::Pod, bytemuck::Zeroable)]
struct U4F4 {
    u: [u32; 4],
    f: [f32; 4],
}

#[repr(C)]
#[derive(Clone, Copy, bytemuck::Pod, bytemuck::Zeroable)]
struct U4U4 {
    a: [u32; 4],
    b: [u32; 4],
}

#[repr(C)]
#[derive(Clone, Copy, bytemuck::Pod, bytemuck::Zeroable)]
struct U4F4F4 {
    u: [u32; 4],
    a: [f32; 4],
    b: [f32; 4],
}

#[repr(C)]
#[derive(Clone, Copy, bytemuck::Pod, bytemuck::Zeroable)]
struct MotionParams {
    lvl: [u32; 4],
    parent: [u32; 4],
    f: [f32; 4],
}

#[repr(C)]
#[derive(Clone, Copy, bytemuck::Pod, bytemuck::Zeroable)]
struct F4U4 {
    f: [f32; 4],
    u: [u32; 4],
}

// ----------------------------------------------------------------------------------------

struct Tex {
    tex: wgpu::Texture,
    view: wgpu::TextureView,
    w: u32,
    h: u32,
}

fn make_tex(device: &wgpu::Device, label: &str, w: u32, h: u32, format: wgpu::TextureFormat, storage: bool) -> Tex {
    let mut usage = wgpu::TextureUsages::TEXTURE_BINDING | wgpu::TextureUsages::COPY_DST;
    if storage {
        usage |= wgpu::TextureUsages::STORAGE_BINDING;
    }
    let tex = device.create_texture(&wgpu::TextureDescriptor {
        label: Some(label),
        size: wgpu::Extent3d { width: w.max(1), height: h.max(1), depth_or_array_layers: 1 },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format,
        usage,
        view_formats: &[],
        texture_binding_view_dimension: None,
    });
    let view = tex.create_view(&Default::default());
    Tex { tex, view, w: w.max(1), h: h.max(1) }
}

struct Slot {
    /// Converted to RGB only (no filters) - used by the side-by-side comparator.
    raw: Tex,
    frame: Tex,
    pyr: Vec<Tex>,
    mv_f: Tex,
    mv_b: Tex,
    ts: f64,
    seq: u64,
    valid: bool,
    has_pyr: bool,
    /// seq of the frame the motion field was computed against (the predecessor).
    mv_from: u64,
}

struct SourceRes {
    w: u32,
    h: u32,
    format: PixelFormat,
    raw_a: Tex,
    raw_b: Option<Tex>,
    interp: Tex,
    slots: Vec<Slot>,
    /// Per level (coarse levels) temporary fields, forward & backward.
    tmp_f: Vec<Tex>,
    tmp_b: Vec<Tex>,
    raw_f: Tex,
    raw_b_field: Tex,
    grid: (u32, u32),
}

struct OutRes {
    w: u32,
    h: u32,
    up: Tex,
    sharp: Tex,
    raw_up: Tex,
}

struct Pipelines {
    conv_nv12: wgpu::ComputePipeline,
    conv_yuy2: wgpu::ComputePipeline,
    conv_bgrx: wgpu::ComputePipeline,
    prefilter: wgpu::ComputePipeline,
    luma: wgpu::ComputePipeline,
    down: wgpu::ComputePipeline,
    search: wgpu::ComputePipeline,
    smooth: wgpu::ComputePipeline,
    interp: wgpu::ComputePipeline,
    up_bilinear: wgpu::ComputePipeline,
    up_bicubic: wgpu::ComputePipeline,
    up_easu: wgpu::ComputePipeline,
    rcas: wgpu::ComputePipeline,
    present: wgpu::RenderPipeline,
}

/// Hands out distinct uniform buffers within one submission.
struct UniformPool {
    bufs: Vec<wgpu::Buffer>,
    next: usize,
}

impl UniformPool {
    fn get(&mut self, device: &wgpu::Device, queue: &wgpu::Queue, data: &[u8]) -> wgpu::Buffer {
        if self.next >= self.bufs.len() {
            self.bufs.push(device.create_buffer(&wgpu::BufferDescriptor {
                label: Some("uniform"),
                size: 256,
                usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
                mapped_at_creation: false,
            }));
        }
        let b = self.bufs[self.next].clone();
        self.next += 1;
        queue.write_buffer(&b, 0, data);
        b
    }
    fn reset(&mut self) {
        self.next = 0;
    }
}

/// Maps device timestamps to the local clock, absorbing USB arrival jitter.
struct FrameClock {
    offset: Option<f64>,
    last_pts: f64,
    last_ts: f64,
    period: f64,
}

impl FrameClock {
    fn map(&mut self, pts: f64, arrival: f64) -> f64 {
        let pts_ok = pts > 0.0 && pts > self.last_pts && pts - self.last_pts < 1.0;
        let ts = if pts_ok || self.offset.is_none() {
            let raw = arrival - pts;
            let off = match self.offset {
                Some(o) if pts_ok && (raw - o).abs() < 0.25 => {
                    // Lowest observed latency wins; allow slow upward drift (1 ms/s).
                    let dt = (pts - self.last_pts).max(0.0);
                    raw.min(o + dt * 0.001)
                }
                _ => raw,
            };
            self.offset = Some(off);
            pts + off
        } else {
            arrival
        };
        if self.last_pts > 0.0 && pts_ok {
            let d = (pts - self.last_pts).clamp(1.0 / 240.0, 0.1);
            self.period = if self.period <= 0.0 { d } else { self.period * 0.9 + d * 0.1 };
        }
        self.last_pts = pts;
        // Keep timestamps monotonic.
        let ts = ts.max(self.last_ts + 1e-4);
        self.last_ts = ts;
        ts
    }
}

struct Renderer {
    shared: Arc<Shared>,
    hwnd: isize,
    _instance: wgpu::Instance,
    device: wgpu::Device,
    queue: wgpu::Queue,
    surface: wgpu::Surface<'static>,
    config: wgpu::SurfaceConfiguration,
    caps: wgpu::SurfaceCapabilities,
    srgb_surface: bool,
    pipes: Pipelines,
    linear: wgpu::Sampler,
    dummy_field: Tex,
    pool: UniformPool,
    src: Option<SourceRes>,
    out: Option<OutRes>,
    settings: Settings,
    settings_ver: u64,
    clock: FrameClock,
    t0: Instant,
    next_slot: usize,
    frame_index: u32,
    // stats
    stat_t0: Instant,
    presents: u32,
    generated: u32,
    frame_ms_acc: f64,
}

fn shader(device: &wgpu::Device, label: &str, src: &str) -> wgpu::ShaderModule {
    device.create_shader_module(wgpu::ShaderModuleDescriptor {
        label: Some(label),
        source: wgpu::ShaderSource::Wgsl(src.into()),
    })
}

fn compute(device: &wgpu::Device, module: &wgpu::ShaderModule, entry: &str) -> wgpu::ComputePipeline {
    device.create_compute_pipeline(&wgpu::ComputePipelineDescriptor {
        label: Some(entry),
        layout: None,
        module,
        entry_point: Some(entry),
        compilation_options: Default::default(),
        cache: None,
    })
}

impl Renderer {
    fn new(shared: Arc<Shared>, hwnd: isize) -> Result<Self, String> {
        let mut desc = wgpu::InstanceDescriptor::new_without_display_handle();
        desc.backends = wgpu::Backends::DX12 | wgpu::Backends::VULKAN;
        let instance = wgpu::Instance::new(desc);
        let raw_window = raw_window_handle::Win32WindowHandle::new(NonZeroIsize::new(hwnd).ok_or("HWND nulo")?);
        let surface = unsafe {
            instance.create_surface_unsafe(wgpu::SurfaceTargetUnsafe::RawHandle {
                raw_display_handle: Some(raw_window_handle::RawDisplayHandle::Windows(
                    raw_window_handle::WindowsDisplayHandle::new(),
                )),
                raw_window_handle: raw_window_handle::RawWindowHandle::Win32(raw_window),
            })
        }
        .map_err(|e| format!("surface: {e}"))?;
        let adapter = pollster::block_on(instance.request_adapter(&wgpu::RequestAdapterOptions {
            power_preference: wgpu::PowerPreference::HighPerformance,
            force_fallback_adapter: false,
            compatible_surface: Some(&surface),
            apply_limit_buckets: false,
        }))
        .map_err(|e| format!("adaptador: {e}"))?;
        let info = adapter.get_info();
        log::info!("GPU: {} ({:?})", info.name, info.backend);
        let (device, queue) = pollster::block_on(adapter.request_device(&wgpu::DeviceDescriptor {
            label: Some("seamframe"),
            required_features: wgpu::Features::empty(),
            required_limits: wgpu::Limits::default().using_resolution(adapter.limits()),
            ..Default::default()
        }))
        .map_err(|e| format!("device: {e}"))?;
        device.on_uncaptured_error(Arc::new(|e| log::error!("wgpu: {e}")));

        let caps = surface.get_capabilities(&adapter);
        let format = caps
            .formats
            .iter()
            .copied()
            .find(|f| matches!(f, wgpu::TextureFormat::Bgra8Unorm | wgpu::TextureFormat::Rgba8Unorm))
            .unwrap_or(caps.formats[0]);
        let srgb_surface = format.remove_srgb_suffix() != format;
        let (w, h) = client_size(hwnd);
        let config = wgpu::SurfaceConfiguration {
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT,
            format,
            width: w,
            height: h,
            present_mode: wgpu::PresentMode::Fifo,
            desired_maximum_frame_latency: 1,
            alpha_mode: caps.alpha_modes[0],
            view_formats: vec![],
            ..surface.get_default_config(&adapter, w, h).ok_or("superficie sem configuracao padrao")?
        };
        surface.configure(&device, &config);

        let m_conv = shader(&device, "convert", include_str!("shaders/convert.wgsl"));
        let m_pre = shader(&device, "prefilter", include_str!("shaders/prefilter.wgsl"));
        let m_pyr = shader(&device, "pyramid", include_str!("shaders/pyramid.wgsl"));
        let m_mot = shader(&device, "motion", include_str!("shaders/motion.wgsl"));
        let m_int = shader(&device, "interp", include_str!("shaders/interp.wgsl"));
        let m_up = shader(&device, "upscale", include_str!("shaders/upscale.wgsl"));
        let m_rcas = shader(&device, "rcas", include_str!("shaders/rcas.wgsl"));
        let m_pres = shader(&device, "present", include_str!("shaders/present.wgsl"));

        let present = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("present"),
            layout: None,
            vertex: wgpu::VertexState {
                module: &m_pres,
                entry_point: Some("vs"),
                compilation_options: Default::default(),
                buffers: &[],
            },
            primitive: wgpu::PrimitiveState::default(),
            depth_stencil: None,
            multisample: wgpu::MultisampleState::default(),
            fragment: Some(wgpu::FragmentState {
                module: &m_pres,
                entry_point: Some("fs"),
                compilation_options: Default::default(),
                targets: &[Some(wgpu::ColorTargetState {
                    format,
                    blend: None,
                    write_mask: wgpu::ColorWrites::ALL,
                })],
            }),
            multiview_mask: None,
            cache: None,
        });

        let pipes = Pipelines {
            conv_nv12: compute(&device, &m_conv, "cs_nv12"),
            conv_yuy2: compute(&device, &m_conv, "cs_yuy2"),
            conv_bgrx: compute(&device, &m_conv, "cs_bgrx"),
            prefilter: compute(&device, &m_pre, "cs_main"),
            luma: compute(&device, &m_pyr, "cs_luma"),
            down: compute(&device, &m_pyr, "cs_down"),
            search: compute(&device, &m_mot, "cs_search"),
            smooth: compute(&device, &m_mot, "cs_smooth"),
            interp: compute(&device, &m_int, "cs_interp"),
            up_bilinear: compute(&device, &m_up, "cs_bilinear"),
            up_bicubic: compute(&device, &m_up, "cs_bicubic"),
            up_easu: compute(&device, &m_up, "cs_easu"),
            rcas: compute(&device, &m_rcas, "cs_rcas"),
            present,
        };

        let linear = device.create_sampler(&wgpu::SamplerDescriptor {
            label: Some("linear"),
            address_mode_u: wgpu::AddressMode::ClampToEdge,
            address_mode_v: wgpu::AddressMode::ClampToEdge,
            mag_filter: wgpu::FilterMode::Linear,
            min_filter: wgpu::FilterMode::Linear,
            ..Default::default()
        });
        let dummy_field = make_tex(&device, "dummy", 1, 1, RGBA16, true);

        {
            let mut st = shared.stats.lock();
            st.gpu_name = format!("{} ({:?})", info.name, info.backend);
        }
        let settings = shared.settings();
        let mut r = Self {
            shared,
            hwnd,
            _instance: instance,
            device,
            queue,
            surface,
            config,
            caps,
            srgb_surface,
            pipes,
            linear,
            dummy_field,
            pool: UniformPool { bufs: Vec::new(), next: 0 },
            src: None,
            out: None,
            settings,
            settings_ver: 0,
            clock: FrameClock { offset: None, last_pts: 0.0, last_ts: 0.0, period: 1.0 / 30.0 },
            t0: Instant::now(),
            next_slot: 0,
            frame_index: 0,
            stat_t0: Instant::now(),
            presents: 0,
            generated: 0,
            frame_ms_acc: 0.0,
        };
        r.apply_present_mode();
        Ok(r)
    }

    fn apply_present_mode(&mut self) {
        let want = match self.settings.present_mode {
            1 => wgpu::PresentMode::Mailbox,
            2 => wgpu::PresentMode::Immediate,
            _ => wgpu::PresentMode::Fifo,
        };
        let mode = if self.caps.present_modes.contains(&want) { want } else { wgpu::PresentMode::Fifo };
        self.shared.stats.lock().present_mode = format!("{mode:?}");
        if self.config.present_mode != mode {
            self.config.present_mode = mode;
            self.surface.configure(&self.device, &self.config);
        }
    }

    // ------------------------------------------------------------------ helpers

    fn bind(&self, layout: &wgpu::BindGroupLayout, entries: &[(u32, wgpu::BindingResource)]) -> wgpu::BindGroup {
        let e: Vec<wgpu::BindGroupEntry> = entries
            .iter()
            .map(|(b, r)| wgpu::BindGroupEntry { binding: *b, resource: r.clone() })
            .collect();
        self.device.create_bind_group(&wgpu::BindGroupDescriptor { label: None, layout, entries: &e })
    }

    /// Records one compute dispatch. Binding 0 is always the uniform block.
    fn dispatch(
        &mut self,
        enc: &mut wgpu::CommandEncoder,
        pipe: &wgpu::ComputePipeline,
        params: &[u8],
        bindings: &[(u32, wgpu::BindingResource)],
        w: u32,
        h: u32,
    ) {
        let ubuf = self.pool.get(&self.device, &self.queue, params);
        let mut all = vec![(0u32, ubuf.as_entire_binding())];
        all.extend(bindings.iter().cloned());
        let bg = self.bind(&pipe.get_bind_group_layout(0), &all);
        let mut pass = enc.begin_compute_pass(&wgpu::ComputePassDescriptor { label: None, timestamp_writes: None });
        pass.set_pipeline(pipe);
        pass.set_bind_group(0, &bg, &[]);
        pass.dispatch_workgroups(w.div_ceil(8), h.div_ceil(8), 1);
    }

    // ------------------------------------------------------------------ resources

    fn ensure_source(&mut self, w: u32, h: u32, format: PixelFormat) {
        if let Some(s) = &self.src {
            if s.w == w && s.h == h && s.format == format {
                return;
            }
        }
        let d = &self.device;
        let (raw_a, raw_b) = match format {
            PixelFormat::Nv12 => (
                make_tex(d, "raw_y", w, h, wgpu::TextureFormat::R8Unorm, false),
                Some(make_tex(d, "raw_uv", w / 2, h / 2, wgpu::TextureFormat::Rg8Unorm, false)),
            ),
            PixelFormat::Yuy2 => (make_tex(d, "raw_yuy2", w / 2, h, wgpu::TextureFormat::Rgba8Unorm, false), None),
            PixelFormat::Bgrx => (make_tex(d, "raw_bgrx", w, h, wgpu::TextureFormat::Bgra8Unorm, false), None),
        };
        let lv = |i: usize| ((w >> (i + 1)).max(1), (h >> (i + 1)).max(1));
        let grid_of = |i: usize| {
            let (lw, lh) = lv(i);
            (lw.div_ceil(4), lh.div_ceil(4))
        };
        let grid = grid_of(0);
        let slots = (0..HIST)
            .map(|i| Slot {
                raw: make_tex(d, &format!("raw{i}"), w, h, RGBA16, true),
                frame: make_tex(d, &format!("frame{i}"), w, h, RGBA16, true),
                pyr: (0..LEVELS)
                    .map(|l| {
                        let (lw, lh) = lv(l);
                        make_tex(d, "pyr", lw, lh, wgpu::TextureFormat::R32Float, true)
                    })
                    .collect(),
                mv_f: make_tex(d, "mv_f", grid.0, grid.1, RGBA16, true),
                mv_b: make_tex(d, "mv_b", grid.0, grid.1, RGBA16, true),
                ts: 0.0,
                seq: 0,
                valid: false,
                has_pyr: false,
                mv_from: 0,
            })
            .collect();
        let tmp_f = (0..LEVELS)
            .map(|l| {
                let g = grid_of(l);
                make_tex(d, "tmp_f", g.0, g.1, RGBA16, true)
            })
            .collect();
        let tmp_b = (0..LEVELS)
            .map(|l| {
                let g = grid_of(l);
                make_tex(d, "tmp_b", g.0, g.1, RGBA16, true)
            })
            .collect();
        self.src = Some(SourceRes {
            w,
            h,
            format,
            raw_a,
            raw_b,
            interp: make_tex(d, "interp", w, h, RGBA16, true),
            slots,
            tmp_f,
            tmp_b,
            raw_f: make_tex(d, "raw_f", grid.0, grid.1, RGBA16, true),
            raw_b_field: make_tex(d, "raw_bf", grid.0, grid.1, RGBA16, true),
            grid,
        });
        self.next_slot = 0;
    }

    fn ensure_out(&mut self, w: u32, h: u32) {
        if let Some(o) = &self.out {
            if o.w == w && o.h == h {
                return;
            }
        }
        self.out = Some(OutRes {
            w,
            h,
            up: make_tex(&self.device, "up", w, h, RGBA16, true),
            sharp: make_tex(&self.device, "sharp", w, h, RGBA16, true),
            raw_up: make_tex(&self.device, "raw_up", w, h, RGBA16, true),
        });
    }

    // ------------------------------------------------------------------ per source frame

    fn upload(&self, f: &CapturedFrame) {
        let src = self.src.as_ref().unwrap();
        let write = |t: &Tex, data: &[u8], bpr: u32| {
            self.queue.write_texture(
                wgpu::TexelCopyTextureInfo {
                    texture: &t.tex,
                    mip_level: 0,
                    origin: wgpu::Origin3d::ZERO,
                    aspect: wgpu::TextureAspect::All,
                },
                data,
                wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(bpr), rows_per_image: Some(t.h) },
                wgpu::Extent3d { width: t.w, height: t.h, depth_or_array_layers: 1 },
            );
        };
        match f.format {
            PixelFormat::Nv12 => {
                let ylen = (f.width * f.height) as usize;
                write(&src.raw_a, &f.data[..ylen], f.width);
                if let Some(uv) = &src.raw_b {
                    let uvlen = (uv.w * 2 * uv.h) as usize;
                    // UV rows are `width` bytes wide (w/2 texels * 2 bytes).
                    if f.width == uv.w * 2 {
                        write(uv, &f.data[ylen..ylen + uvlen], f.width);
                    }
                }
            }
            PixelFormat::Yuy2 => write(&src.raw_a, &f.data, f.width * 2),
            PixelFormat::Bgrx => write(&src.raw_a, &f.data, f.width * 4),
        }
    }

    fn process_frame(&mut self, f: CapturedFrame) {
        self.ensure_source(f.width, f.height, f.format);
        self.upload(&f);
        let arrival = f.arrival.duration_since(self.t0).as_secs_f64();
        let ts = self.clock.map(f.pts, arrival);
        let s = self.settings.clone();
        let (w, h) = (f.width, f.height);
        self.shared.frames.recycle(f.data);

        let slot_i = self.next_slot;
        let prev_i = (slot_i + HIST - 1) % HIST;
        self.next_slot = (slot_i + 1) % HIST;
        self.frame_index = self.frame_index.wrapping_add(1);

        let mut enc = self.device.create_command_encoder(&Default::default());
        let src = self.src.take().unwrap();

        // 1) Convert to RGB.
        let range = match (s.color_range, src.format) {
            (1, _) => 0u32,
            (2, _) => 1,
            (_, PixelFormat::Bgrx) => 1,
            _ => 0,
        };
        let matrix = match s.color_matrix {
            1 => 0u32,
            2 => 1,
            _ => {
                if h >= 720 {
                    0
                } else {
                    1
                }
            }
        };
        let p = U4U4 { a: [w, h, 0, 0], b: [range, matrix, 0, 0] };
        let conv_out = wgpu::BindingResource::TextureView(&src.slots[slot_i].raw.view);
        match src.format {
            PixelFormat::Nv12 => {
                let pipe = self.pipes.conv_nv12.clone();
                self.dispatch(
                    &mut enc,
                    &pipe,
                    bytemuck::bytes_of(&p),
                    &[
                        (1, wgpu::BindingResource::TextureView(&src.raw_a.view)),
                        (2, wgpu::BindingResource::TextureView(&src.raw_b.as_ref().unwrap().view)),
                        (3, conv_out),
                    ],
                    w,
                    h,
                );
            }
            PixelFormat::Yuy2 | PixelFormat::Bgrx => {
                let pipe = if src.format == PixelFormat::Yuy2 { self.pipes.conv_yuy2.clone() } else { self.pipes.conv_bgrx.clone() };
                self.dispatch(
                    &mut enc,
                    &pipe,
                    bytemuck::bytes_of(&p),
                    &[(1, wgpu::BindingResource::TextureView(&src.raw_a.view)), (3, conv_out)],
                    w,
                    h,
                );
            }
        }

        // 2) Pre-filters into the history slot.
        let pp = U4F4F4 {
            u: [w, h, self.frame_index, 0],
            a: [s.denoise, s.deband, s.brightness, s.contrast],
            b: [s.saturation, s.vibrance, s.gamma, 0.0],
        };
        let pipe = self.pipes.prefilter.clone();
        self.dispatch(
            &mut enc,
            &pipe,
            bytemuck::bytes_of(&pp),
            &[
                (1, wgpu::BindingResource::TextureView(&src.slots[slot_i].raw.view)),
                (2, wgpu::BindingResource::TextureView(&src.slots[slot_i].frame.view)),
            ],
            w,
            h,
        );

        // 3) Motion estimation against the previous frame.
        let mut mv_from = 0;
        let has_pyr = s.framegen_mode == 2;
        if has_pyr {
            self.build_pyramid(&mut enc, &src, slot_i);
            let prev = &src.slots[prev_i];
            if prev.valid && prev.has_pyr && prev.seq != 0 {
                self.estimate_motion(&mut enc, &src, prev_i, slot_i, &s);
                mv_from = prev.seq;
            }
        }

        self.queue.submit([enc.finish()]);
        self.pool.reset();

        let mut src = src;
        let seq = src.slots[prev_i].seq + 1;
        let slot = &mut src.slots[slot_i];
        slot.ts = ts;
        slot.seq = seq.max(1);
        slot.valid = true;
        slot.has_pyr = has_pyr;
        slot.mv_from = mv_from;
        self.src = Some(src);
    }

    fn build_pyramid(&mut self, enc: &mut wgpu::CommandEncoder, src: &SourceRes, slot_i: usize) {
        let slot = &src.slots[slot_i];
        let p0 = &slot.pyr[0];
        let pr = U4U4 { a: [p0.w, p0.h, src.w, src.h], b: [0; 4] };
        let pipe = self.pipes.luma.clone();
        self.dispatch(
            enc,
            &pipe,
            bytemuck::bytes_of(&pr),
            &[
                (1, wgpu::BindingResource::TextureView(&slot.frame.view)),
                (2, wgpu::BindingResource::TextureView(&p0.view)),
            ],
            p0.w,
            p0.h,
        );
        for l in 1..LEVELS {
            let (a, b) = (&slot.pyr[l - 1], &slot.pyr[l]);
            let pr = U4U4 { a: [b.w, b.h, a.w, a.h], b: [0; 4] };
            let pipe = self.pipes.down.clone();
            self.dispatch(
                enc,
                &pipe,
                bytemuck::bytes_of(&pr),
                &[
                    (1, wgpu::BindingResource::TextureView(&a.view)),
                    (2, wgpu::BindingResource::TextureView(&b.view)),
                ],
                b.w,
                b.h,
            );
        }
    }

    fn estimate_motion(&mut self, enc: &mut wgpu::CommandEncoder, src: &SourceRes, a_i: usize, b_i: usize, s: &Settings) {
        let coarse_radius = match s.framegen_quality {
            0 => 4.0,
            1 => 6.0,
            _ => 9.0,
        };
        let refine_radius = if s.framegen_quality >= 2 { 2.0 } else { 1.0 };
        let (a, b) = (&src.slots[a_i], &src.slots[b_i]);
        let dummy = self.dummy_field.view.clone();
        // Two directions: forward (cur=B, ref=A) and backward (cur=A, ref=B).
        for dir in 0..2 {
            let (cur, refl, tmp, raw) = if dir == 0 {
                (b, a, &src.tmp_f, &src.raw_f)
            } else {
                (a, b, &src.tmp_b, &src.raw_b_field)
            };
            for l in (0..LEVELS).rev() {
                let lvl = &cur.pyr[l];
                let out = if l == 0 { raw } else { &tmp[l] };
                let (parent, has_parent, pgrid) = if l + 1 < LEVELS {
                    let t = &tmp[l + 1];
                    (&t.view, 1u32, (t.w, t.h))
                } else {
                    (&dummy, 0u32, (1, 1))
                };
                let scale = (1u32 << (l + 1)) as f32;
                let radius = if has_parent == 1 { refine_radius } else { coarse_radius };
                let mp = MotionParams {
                    lvl: [lvl.w, lvl.h, out.w, out.h],
                    parent: [pgrid.0, pgrid.1, has_parent, (l == 0) as u32],
                    f: [scale, radius, 0.002, 0.0],
                };
                let pipe = self.pipes.search.clone();
                self.dispatch(
                    enc,
                    &pipe,
                    bytemuck::bytes_of(&mp),
                    &[
                        (1, wgpu::BindingResource::TextureView(&lvl.view)),
                        (2, wgpu::BindingResource::TextureView(&refl.pyr[l].view)),
                        (3, wgpu::BindingResource::TextureView(parent)),
                        (4, wgpu::BindingResource::TextureView(&out.view)),
                    ],
                    out.w,
                    out.h,
                );
            }
            // Smooth into the slot's final field.
            let dst = if dir == 0 { &b.mv_f } else { &b.mv_b };
            let mp = MotionParams { lvl: [0, 0, dst.w, dst.h], parent: [0; 4], f: [0.0; 4] };
            let pipe = self.pipes.smooth.clone();
            self.dispatch(
                enc,
                &pipe,
                bytemuck::bytes_of(&mp),
                &[
                    (1, wgpu::BindingResource::TextureView(&raw.view)),
                    (4, wgpu::BindingResource::TextureView(&dst.view)),
                ],
                dst.w,
                dst.h,
            );
        }
    }

    // ------------------------------------------------------------------ output

    /// Viewport (x, y, w, h) inside the window and the source rectangle (x, y, w, h).
    fn layout(&self, win: (u32, u32), src: (u32, u32)) -> ([u32; 4], [f32; 4]) {
        let (ww, wh) = (win.0 as f32, win.1 as f32);
        let (sw, sh) = (src.0 as f32, src.1 as f32);
        let full_src = [0.0, 0.0, sw, sh];
        match self.settings.scale_mode {
            1 => ([0, 0, win.0, win.1], full_src),
            2 => {
                // Fill: crop source to window aspect.
                let s = (ww / sw).max(wh / sh);
                let cw = ww / s;
                let ch = wh / s;
                ([0, 0, win.0, win.1], [(sw - cw) * 0.5, (sh - ch) * 0.5, cw, ch])
            }
            3 => {
                let k = ((ww / sw).min(wh / sh)).floor().max(1.0);
                let (vw, vh) = ((sw * k).min(ww), (sh * k).min(wh));
                (
                    [((ww - vw) * 0.5) as u32, ((wh - vh) * 0.5) as u32, vw as u32, vh as u32],
                    full_src,
                )
            }
            _ => {
                let s = (ww / sw).min(wh / sh);
                let (vw, vh) = ((sw * s).round().max(1.0), (sh * s).round().max(1.0));
                (
                    [((ww - vw) * 0.5).round() as u32, ((wh - vh) * 0.5).round() as u32, vw as u32, vh as u32],
                    full_src,
                )
            }
        }
    }

    /// Picks frames A/B and the phase t for the current display time.
    fn pick(&self, now: f64) -> Option<(usize, Option<usize>, f32, f64)> {
        let src = self.src.as_ref()?;
        let mut idx: Vec<usize> = (0..HIST).filter(|&i| src.slots[i].valid).collect();
        if idx.is_empty() {
            return None;
        }
        idx.sort_by_key(|&i| src.slots[i].seq);
        let newest = *idx.last().unwrap();
        if self.settings.framegen_mode == 0 {
            return Some((newest, None, 0.0, 0.0));
        }
        let delay = self.clock.period + self.settings.pacing_buffer_ms as f64 / 1000.0;
        let tau = now - delay;
        for w in idx.windows(2) {
            let (a, b) = (&src.slots[w[0]], &src.slots[w[1]]);
            if b.seq == a.seq + 1 && a.ts <= tau && tau < b.ts {
                let t = ((tau - a.ts) / (b.ts - a.ts)).clamp(0.0, 1.0) as f32;
                return Some((w[0], Some(w[1]), t, delay));
            }
        }
        if tau >= src.slots[newest].ts {
            Some((newest, None, 0.0, delay))
        } else {
            Some((idx[0], None, 0.0, delay))
        }
    }

    fn render(&mut self) {
        // Acquire first (blocks on vsync with FIFO) so that the time sample is close to scan-out.
        let frame = match self.surface.get_current_texture() {
            wgpu::CurrentSurfaceTexture::Success(t) => t,
            wgpu::CurrentSurfaceTexture::Suboptimal(t) => t,
            wgpu::CurrentSurfaceTexture::Timeout | wgpu::CurrentSurfaceTexture::Occluded => {
                std::thread::sleep(Duration::from_millis(8));
                return;
            }
            _ => {
                self.surface.configure(&self.device, &self.config);
                std::thread::sleep(Duration::from_millis(8));
                return;
            }
        };
        let t_start = Instant::now();
        let now = self.t0.elapsed().as_secs_f64();
        let win = (self.config.width, self.config.height);
        let mut enc = self.device.create_command_encoder(&Default::default());
        let view = frame.texture.create_view(&Default::default());

        let pick = self.pick(now);
        let mut vp = [0u32; 4];
        let mut final_view: Option<wgpu::TextureView> = None;
        let mut raw_view: Option<wgpu::TextureView> = None;
        let mut compare = false;

        if let (Some((a_i, b_opt, t, delay)), Some(src)) = (pick, self.src.take()) {
            let s = self.settings.clone();
            let (layout_vp, rect) = self.layout(win, (src.w, src.h));
            vp = layout_vp;
            self.ensure_out(vp[2].max(1), vp[3].max(1));

            // Frame generation.
            let mut image = &src.slots[a_i].frame;
            // Latest *real* source frame reached at this instant, unprocessed.
            let mut raw_img = &src.slots[a_i].raw;
            if let Some(b_i) = b_opt {
                let (a, b) = (&src.slots[a_i], &src.slots[b_i]);
                let motion_ok = s.framegen_mode == 2 && b.mv_from == a.seq;
                let mode = if motion_ok { 2 } else if s.framegen_mode >= 1 { 1 } else { 0 };
                if mode > 0 && t > 0.001 && t < 0.999 {
                    let ip = U4F4 {
                        u: [src.w, src.h, mode, s.show_motion_vectors as u32],
                        f: [t, src.grid.0 as f32, src.grid.1 as f32, 0.0],
                    };
                    let dummy = self.dummy_field.view.clone();
                    let (mf, mb) = if motion_ok { (&b.mv_f.view, &b.mv_b.view) } else { (&dummy, &dummy) };
                    let pipe = self.pipes.interp.clone();
                    let linear = self.linear.clone();
                    self.dispatch(
                        &mut enc,
                        &pipe,
                        bytemuck::bytes_of(&ip),
                        &[
                            (1, wgpu::BindingResource::TextureView(&a.frame.view)),
                            (2, wgpu::BindingResource::TextureView(&b.frame.view)),
                            (3, wgpu::BindingResource::TextureView(mf)),
                            (4, wgpu::BindingResource::TextureView(mb)),
                            (5, wgpu::BindingResource::Sampler(&linear)),
                            (6, wgpu::BindingResource::TextureView(&src.interp.view)),
                        ],
                        src.w,
                        src.h,
                    );
                    image = &src.interp;
                    self.generated += 1;
                } else if t >= 0.999 {
                    image = &b.frame;
                    raw_img = &b.raw;
                }
            }

            // Upscale to the viewport.
            let out = self.out.take().unwrap();
            let up_p = U4F4 { u: [out.w, out.h, src.w, src.h], f: rect };
            let pipe = match s.upscale_mode {
                0 => self.pipes.up_bilinear.clone(),
                1 => self.pipes.up_bicubic.clone(),
                _ => self.pipes.up_easu.clone(),
            };
            let linear = self.linear.clone();
            let mut binds = vec![
                (1, wgpu::BindingResource::TextureView(&image.view)),
                (3, wgpu::BindingResource::TextureView(&out.up.view)),
            ];
            if s.upscale_mode == 0 {
                binds.push((2, wgpu::BindingResource::Sampler(&linear)));
            }
            self.dispatch(&mut enc, &pipe, bytemuck::bytes_of(&up_p), &binds, out.w, out.h);

            // RCAS sharpening.
            if s.sharpness > 0.001 {
                let stops = (1.0 - s.sharpness) * 2.0;
                let rp = U4F4 { u: [out.w, out.h, 0, 0], f: [(-stops).exp2(), 0.0, 0.0, 0.0] };
                let pipe = self.pipes.rcas.clone();
                self.dispatch(
                    &mut enc,
                    &pipe,
                    bytemuck::bytes_of(&rp),
                    &[
                        (1, wgpu::BindingResource::TextureView(&out.up.view)),
                        (2, wgpu::BindingResource::TextureView(&out.sharp.view)),
                    ],
                    out.w,
                    out.h,
                );
                final_view = Some(out.sharp.view.clone());
            } else {
                final_view = Some(out.up.view.clone());
            }
            // Side-by-side comparator: raw frame, plain bilinear scaling only.
            if s.compare_split {
                compare = true;
                let pipe = self.pipes.up_bilinear.clone();
                let linear = self.linear.clone();
                self.dispatch(
                    &mut enc,
                    &pipe,
                    bytemuck::bytes_of(&up_p),
                    &[
                        (1, wgpu::BindingResource::TextureView(&raw_img.view)),
                        (2, wgpu::BindingResource::Sampler(&linear)),
                        (3, wgpu::BindingResource::TextureView(&out.raw_up.view)),
                    ],
                    out.w,
                    out.h,
                );
                raw_view = Some(out.raw_up.view.clone());
            }
            self.out = Some(out);
            self.shared.stats.lock().pacing_delay_ms = (delay * 1000.0) as f32;
            self.src = Some(src);
        }

        // Present pass.
        {
            let pp = F4U4 {
                f: [vp[0] as f32, vp[1] as f32, vp[2] as f32, vp[3] as f32],
                u: [self.srgb_surface as u32, compare as u32, 0, 0],
            };
            let ubuf = self.pool.get(&self.device, &self.queue, bytemuck::bytes_of(&pp));
            let src_view = final_view.unwrap_or_else(|| self.dummy_field.view.clone());
            let raw_view = raw_view.unwrap_or_else(|| src_view.clone());
            let bg = self.bind(
                &self.pipes.present.get_bind_group_layout(0),
                &[
                    (0, ubuf.as_entire_binding()),
                    (1, wgpu::BindingResource::TextureView(&src_view)),
                    (2, wgpu::BindingResource::TextureView(&raw_view)),
                ],
            );
            let mut rp = enc.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("present"),
                color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                    view: &view,
                    depth_slice: None,
                    resolve_target: None,
                    ops: wgpu::Operations { load: wgpu::LoadOp::Clear(wgpu::Color::BLACK), store: wgpu::StoreOp::Store },
                })],
                depth_stencil_attachment: None,
                timestamp_writes: None,
                occlusion_query_set: None,
                multiview_mask: None,
            });
            rp.set_pipeline(&self.pipes.present);
            rp.set_bind_group(0, &bg, &[]);
            rp.draw(0..3, 0..1);
        }
        self.queue.submit([enc.finish()]);
        self.pool.reset();
        self.queue.present(frame);
        self.presents += 1;
        self.frame_ms_acc += t_start.elapsed().as_secs_f64() * 1000.0;
    }

    fn update_stats(&mut self) {
        let el = self.stat_t0.elapsed().as_secs_f32();
        if el < 0.5 {
            return;
        }
        let mut st = self.shared.stats.lock();
        st.output_fps = self.presents as f32 / el;
        st.generated_fps = self.generated as f32 / el;
        st.frame_time_ms = if self.presents > 0 { (self.frame_ms_acc / self.presents as f64) as f32 } else { 0.0 };
        st.output_width = self.out.as_ref().map(|o| o.w).unwrap_or(0);
        st.output_height = self.out.as_ref().map(|o| o.h).unwrap_or(0);
        drop(st);
        self.presents = 0;
        self.generated = 0;
        self.frame_ms_acc = 0.0;
        self.stat_t0 = Instant::now();
    }

    fn run(&mut self) {
        let mut next_deadline = Instant::now();
        while !self.shared.is_shutdown() {
            // Settings.
            let ver = self.shared.settings_ver.load(Ordering::SeqCst);
            if ver != self.settings_ver {
                self.settings_ver = ver;
                self.settings = self.shared.settings();
                self.apply_present_mode();
            }
            // Window size.
            let (w, h) = client_size(self.hwnd);
            if (w, h) != (self.config.width, self.config.height) && w > 0 && h > 0 {
                self.config.width = w;
                self.config.height = h;
                self.surface.configure(&self.device, &self.config);
            }
            // New source frames.
            let frames = self.shared.frames.drain();
            if frames.is_empty() && self.src.is_none() {
                // Nothing captured yet: idle until something arrives, but keep the window black.
                self.shared.frames.wait(Duration::from_millis(50));
            }
            for f in frames {
                self.process_frame(f);
            }
            // Optional FPS cap.
            if self.settings.fps_limit > 0 {
                let period = Duration::from_secs_f64(1.0 / self.settings.fps_limit as f64);
                let now = Instant::now();
                if next_deadline > now {
                    std::thread::sleep(next_deadline - now);
                }
                next_deadline = next_deadline.max(now) + period;
            }
            self.render();
            self.update_stats();
        }
        log::info!("render thread finalizado");
    }
}
