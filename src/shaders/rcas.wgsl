// SPDX-License-Identifier: MIT
// Copyright (c) 2021 Advanced Micro Devices, Inc. All rights reserved.
// Copyright (C) 2026 The Seamframe contributors (WGSL port)
// See THIRD-PARTY-NOTICES.md for the full license text.

// AMD FidelityFX FSR 1.0 RCAS (Robust Contrast Adaptive Sharpening), with noise removal.
// Port of the reference FsrRcasF (MIT licensed, (c) Advanced Micro Devices, Inc.).

struct Params {
    size: vec4<u32>,   // w, h
    f: vec4<f32>,      // x: sharpness scale = exp2(-stops)
};

@group(0) @binding(0) var<uniform> P: Params;
@group(0) @binding(1) var src: texture_2d<f32>;
@group(0) @binding(2) var dst: texture_storage_2d<rgba16float, write>;

const RCAS_LIMIT: f32 = 0.1875; // 0.25 - 1/16

fn ld(p: vec2<i32>) -> vec3<f32> {
    let s = vec2<i32>(P.size.xy) - vec2<i32>(1);
    return clamp(textureLoad(src, clamp(p, vec2<i32>(0), s), 0).rgb, vec3<f32>(0.0), vec3<f32>(1.0));
}

fn lum2(c: vec3<f32>) -> f32 {
    return c.b * 0.5 + (c.r * 0.5 + c.g);
}

@compute @workgroup_size(8, 8)
fn cs_rcas(@builtin(global_invocation_id) id: vec3<u32>) {
    if (id.x >= P.size.x || id.y >= P.size.y) { return; }
    let sp = vec2<i32>(id.xy);
    //    b
    //  d e f
    //    h
    let b = ld(sp + vec2<i32>(0, -1));
    let d = ld(sp + vec2<i32>(-1, 0));
    let e = ld(sp);
    let f = ld(sp + vec2<i32>(1, 0));
    let h = ld(sp + vec2<i32>(0, 1));

    let bL = lum2(b);
    let dL = lum2(d);
    let eL = lum2(e);
    let fL = lum2(f);
    let hL = lum2(h);

    // Noise detection.
    var nz = 0.25 * bL + 0.25 * dL + 0.25 * fL + 0.25 * hL - eL;
    let rng = max(max(max(bL, dL), max(eL, fL)), hL) - min(min(min(bL, dL), min(eL, fL)), hL);
    nz = clamp(abs(nz) / max(rng, 1.0 / 65536.0), 0.0, 1.0);
    nz = -0.5 * nz + 1.0;

    // Min and max of ring.
    let mn4 = min(min(b, d), min(f, h));
    let mx4 = max(max(b, d), max(f, h));
    // Limiters.
    let hitMin = min(mn4, e) / max(4.0 * mx4, vec3<f32>(1.0 / 65536.0));
    let hitMax = (vec3<f32>(1.0) - max(mx4, e)) / min(4.0 * mn4 - vec3<f32>(4.0), vec3<f32>(-1.0 / 65536.0));
    let lobeRGB = max(-hitMin, hitMax);
    var lobe = max(-RCAS_LIMIT, min(max(lobeRGB.r, max(lobeRGB.g, lobeRGB.b)), 0.0)) * P.f.x;
    lobe *= nz;
    let rcpL = 1.0 / (4.0 * lobe + 1.0);
    let pix = (lobe * (b + d + h + f) + e) * rcpL;
    textureStore(dst, sp, vec4<f32>(clamp(pix, vec3<f32>(0.0), vec3<f32>(1.0)), 1.0));
}
