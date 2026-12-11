// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

// Raw capture formats -> RGBA16F (gamma-encoded, 0..1).

struct Params {
    size: vec4<u32>,   // w, h
    opts: vec4<u32>,   // x: range (0 limited, 1 full), y: matrix (0 BT.709, 1 BT.601)
};

@group(0) @binding(0) var<uniform> P: Params;
@group(0) @binding(1) var tex_a: texture_2d<f32>;
@group(0) @binding(2) var tex_b: texture_2d<f32>;
@group(0) @binding(3) var dst: texture_storage_2d<rgba16float, write>;

fn yuv_to_rgb(y_in: f32, u_in: f32, v_in: f32) -> vec3<f32> {
    var y = y_in;
    var u = u_in - 0.5019608;
    var v = v_in - 0.5019608;
    if (P.opts.x == 0u) {
        y = (y - 0.0627451) * 1.1643836;
        u = u * 1.1383929;
        v = v * 1.1383929;
    }
    var rgb: vec3<f32>;
    if (P.opts.y == 1u) {
        rgb = vec3<f32>(y + 1.402 * v, y - 0.344136 * u - 0.714136 * v, y + 1.772 * u);
    } else {
        rgb = vec3<f32>(y + 1.5748 * v, y - 0.187324 * u - 0.468124 * v, y + 1.8556 * u);
    }
    return clamp(rgb, vec3<f32>(0.0), vec3<f32>(1.0));
}

fn load_b(p: vec2<i32>) -> vec4<f32> {
    let s = vec2<i32>(textureDimensions(tex_b)) - vec2<i32>(1);
    return textureLoad(tex_b, clamp(p, vec2<i32>(0), s), 0);
}

fn load_a(p: vec2<i32>) -> vec4<f32> {
    let s = vec2<i32>(textureDimensions(tex_a)) - vec2<i32>(1);
    return textureLoad(tex_a, clamp(p, vec2<i32>(0), s), 0);
}

@compute @workgroup_size(8, 8)
fn cs_nv12(@builtin(global_invocation_id) id: vec3<u32>) {
    if (id.x >= P.size.x || id.y >= P.size.y) { return; }
    let p = vec2<i32>(id.xy);
    let y = textureLoad(tex_a, p, 0).r;
    // 4:2:0 chroma, MPEG-2 siting (co-sited horizontally, centred vertically): bilinear upsample.
    let cpos = vec2<f32>(f32(p.x) * 0.5, (f32(p.y) + 0.5) * 0.5 - 0.5);
    let c0 = floor(cpos);
    let fr = cpos - c0;
    let i = vec2<i32>(c0);
    let a = load_b(i).rg;
    let b = load_b(i + vec2<i32>(1, 0)).rg;
    let c = load_b(i + vec2<i32>(0, 1)).rg;
    let d = load_b(i + vec2<i32>(1, 1)).rg;
    let uv = mix(mix(a, b, fr.x), mix(c, d, fr.x), fr.y);
    textureStore(dst, p, vec4<f32>(yuv_to_rgb(y, uv.x, uv.y), 1.0));
}

@compute @workgroup_size(8, 8)
fn cs_yuy2(@builtin(global_invocation_id) id: vec3<u32>) {
    if (id.x >= P.size.x || id.y >= P.size.y) { return; }
    let p = vec2<i32>(id.xy);
    // Each RGBA8 texel holds Y0 U Y1 V for two horizontal pixels.
    let t = load_a(vec2<i32>(p.x / 2, p.y));
    var y = t.b;
    var uv = t.ga;
    if ((p.x & 1) == 0) {
        y = t.r;
    } else {
        // Odd pixel: interpolate chroma with the next pair.
        let n = load_a(vec2<i32>(p.x / 2 + 1, p.y));
        uv = (t.ga + n.ga) * 0.5;
    }
    textureStore(dst, p, vec4<f32>(yuv_to_rgb(y, uv.x, uv.y), 1.0));
}

@compute @workgroup_size(8, 8)
fn cs_bgrx(@builtin(global_invocation_id) id: vec3<u32>) {
    if (id.x >= P.size.x || id.y >= P.size.y) { return; }
    let p = vec2<i32>(id.xy);
    var c = textureLoad(tex_a, p, 0).rgb;
    if (P.opts.x == 0u) {
        c = clamp((c - vec3<f32>(0.0627451)) * 1.1643836, vec3<f32>(0.0), vec3<f32>(1.0));
    }
    textureStore(dst, p, vec4<f32>(c, 1.0));
}
