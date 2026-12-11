// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

// Final blit of the processed image into the swapchain (letterboxed viewport).

struct Params {
    vp: vec4<f32>,     // viewport x, y, w, h (pixels)
    opts: vec4<u32>,   // x: 1 = swapchain is sRGB (needs linearisation), y: 1 = side-by-side compare
};

@group(0) @binding(0) var<uniform> P: Params;
@group(0) @binding(1) var src: texture_2d<f32>;
@group(0) @binding(2) var raw: texture_2d<f32>;

@vertex
fn vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4<f32> {
    let x = f32((i << 1u) & 2u);
    let y = f32(i & 2u);
    return vec4<f32>(x * 2.0 - 1.0, 1.0 - y * 2.0, 0.0, 1.0);
}

fn srgb_to_linear(c: vec3<f32>) -> vec3<f32> {
    let lo = c / 12.92;
    let hi = pow((c + vec3<f32>(0.055)) / 1.055, vec3<f32>(2.4));
    return select(hi, lo, c <= vec3<f32>(0.04045));
}

@fragment
fn fs(@builtin(position) pos: vec4<f32>) -> @location(0) vec4<f32> {
    let q = pos.xy - P.vp.xy;
    if (q.x < 0.0 || q.y < 0.0 || q.x >= P.vp.z || q.y >= P.vp.w) {
        return vec4<f32>(0.0, 0.0, 0.0, 1.0);
    }
    let dims = vec2<i32>(textureDimensions(src)) - vec2<i32>(1);
    let ip = clamp(vec2<i32>(q), vec2<i32>(0), dims);
    var c = textureLoad(src, ip, 0).rgb;
    if (P.opts.y == 1u) {
        // Left half: raw capture. Right half: processed. 2 px divider in the middle.
        let mid = P.vp.z * 0.5;
        if (abs(q.x - mid) < 1.0) {
            c = vec3<f32>(0.9);
        } else if (q.x < mid) {
            c = textureLoad(raw, ip, 0).rgb;
        }
    }
    c = clamp(c, vec3<f32>(0.0), vec3<f32>(1.0));
    if (P.opts.x == 1u) {
        c = srgb_to_linear(c);
    }
    return vec4<f32>(c, 1.0);
}
