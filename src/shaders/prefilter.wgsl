// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

// Pre-filters applied at source resolution: denoise (edge-preserving bilateral, good for MJPEG
// blocking/mosquito noise), deband, and colour adjustments.

struct Params {
    size: vec4<u32>,   // w, h, frame index
    a: vec4<f32>,      // denoise, deband, brightness, contrast
    b: vec4<f32>,      // saturation, vibrance, gamma
};

@group(0) @binding(0) var<uniform> P: Params;
@group(0) @binding(1) var src: texture_2d<f32>;
@group(0) @binding(2) var dst: texture_storage_2d<rgba16float, write>;

fn ld(p: vec2<i32>) -> vec3<f32> {
    let s = vec2<i32>(P.size.xy) - vec2<i32>(1);
    return textureLoad(src, clamp(p, vec2<i32>(0), s), 0).rgb;
}

fn luma(c: vec3<f32>) -> f32 {
    return dot(c, vec3<f32>(0.2126, 0.7152, 0.0722));
}

fn hash(p: vec2<u32>, seed: u32) -> f32 {
    var h = p.x * 1664525u + p.y * 1013904223u + seed * 2654435761u;
    h = (h ^ (h >> 16u)) * 2246822519u;
    h = (h ^ (h >> 13u)) * 3266489917u;
    h = h ^ (h >> 16u);
    return f32(h) / 4294967295.0;
}

@compute @workgroup_size(8, 8)
fn cs_main(@builtin(global_invocation_id) id: vec3<u32>) {
    if (id.x >= P.size.x || id.y >= P.size.y) { return; }
    let p = vec2<i32>(id.xy);
    let src_c = ld(p);
    var c = src_c;

    // ---- Denoise: 5x5 bilateral ----
    let dn = P.a.x;
    if (dn > 0.001) {
        let sr = mix(0.015, 0.10, dn);
        let inv_r = 1.0 / (2.0 * sr * sr);
        let inv_s = 1.0 / (2.0 * 1.6 * 1.6);
        var acc = vec3<f32>(0.0);
        var wsum = 0.0;
        for (var j = -2; j <= 2; j++) {
            for (var i = -2; i <= 2; i++) {
                let s = ld(p + vec2<i32>(i, j));
                let d = s - src_c;
                let w = exp(-f32(i * i + j * j) * inv_s - dot(d, d) * inv_r);
                acc += s * w;
                wsum += w;
            }
        }
        c = mix(src_c, acc / wsum, min(1.0, dn * 1.5));
    }

    // ---- Deband: compare against 4 random far samples ----
    let db = P.a.y;
    if (db > 0.001) {
        let ang = hash(id.xy, P.size.z) * 6.2831853;
        let rad = 4.0 + 12.0 * db * hash(id.xy.yx, P.size.z + 7u);
        let o = vec2<i32>(round(vec2<f32>(cos(ang), sin(ang)) * rad));
        let o2 = vec2<i32>(-o.y, o.x);
        let s0 = ld(p + o);
        let s1 = ld(p - o);
        let s2 = ld(p + o2);
        let s3 = ld(p - o2);
        let avg = (s0 + s1 + s2 + s3) * 0.25;
        let th = 0.003 + 0.012 * db;
        let dmax = max(max(abs(s0 - c), abs(s1 - c)), max(abs(s2 - c), abs(s3 - c)));
        if (all(dmax < vec3<f32>(th))) {
            c = avg;
        }
        c += vec3<f32>((hash(id.xy, P.size.z + 13u) - 0.5) / 255.0);
    }

    // ---- Colour ----
    c = c + vec3<f32>(P.a.z);
    c = (c - vec3<f32>(0.5)) * P.a.w + vec3<f32>(0.5);
    let l = luma(c);
    c = mix(vec3<f32>(l), c, P.b.x);
    let mx = max(c.r, max(c.g, c.b));
    let mn = min(c.r, min(c.g, c.b));
    let sat = mx - mn;
    c = mix(vec3<f32>(l), c, 1.0 + P.b.y * (1.0 - sat));
    c = pow(max(c, vec3<f32>(0.0)), vec3<f32>(1.0 / P.b.z));
    textureStore(dst, p, vec4<f32>(clamp(c, vec3<f32>(0.0), vec3<f32>(1.0)), 1.0));
}
