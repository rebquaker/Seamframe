// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

// Luma pyramid for motion estimation.

struct Params {
    size: vec4<u32>,   // dst w, dst h, src w, src h
};

@group(0) @binding(0) var<uniform> P: Params;
@group(0) @binding(1) var src: texture_2d<f32>;
@group(0) @binding(2) var dst: texture_storage_2d<r32float, write>;

fn ldc(p: vec2<i32>) -> vec4<f32> {
    let s = vec2<i32>(P.size.zw) - vec2<i32>(1);
    return textureLoad(src, clamp(p, vec2<i32>(0), s), 0);
}

// RGB (full res) -> luma at half res.
@compute @workgroup_size(8, 8)
fn cs_luma(@builtin(global_invocation_id) id: vec3<u32>) {
    if (id.x >= P.size.x || id.y >= P.size.y) { return; }
    let p = vec2<i32>(id.xy) * 2;
    let w = vec3<f32>(0.2126, 0.7152, 0.0722);
    let l = dot(ldc(p).rgb, w) + dot(ldc(p + vec2<i32>(1, 0)).rgb, w)
          + dot(ldc(p + vec2<i32>(0, 1)).rgb, w) + dot(ldc(p + vec2<i32>(1, 1)).rgb, w);
    textureStore(dst, vec2<i32>(id.xy), vec4<f32>(l * 0.25, 0.0, 0.0, 0.0));
}

// Luma -> half resolution luma.
@compute @workgroup_size(8, 8)
fn cs_down(@builtin(global_invocation_id) id: vec3<u32>) {
    if (id.x >= P.size.x || id.y >= P.size.y) { return; }
    let p = vec2<i32>(id.xy) * 2;
    let l = ldc(p).r + ldc(p + vec2<i32>(1, 0)).r + ldc(p + vec2<i32>(0, 1)).r + ldc(p + vec2<i32>(1, 1)).r;
    textureStore(dst, vec2<i32>(id.xy), vec4<f32>(l * 0.25, 0.0, 0.0, 0.0));
}
