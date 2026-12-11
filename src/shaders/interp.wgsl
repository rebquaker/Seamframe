// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

// Frame interpolation between A (older) and B (newer) at phase t.
//
// mv_fwd lives on B's grid:  B(x) ~= A(x + F(x))   -> displacement A->B of the object at x in B is -F
// mv_bwd lives on A's grid:  A(x) ~= B(x + G(x))   -> displacement A->B of the object at x in A is  G
// For every output pixel several displacement candidates are tested by bidirectional
// consistency (warped A vs warped B); the best one is used, with a one-sided fallback for
// occlusions / unreliable areas.

struct Params {
    size: vec4<u32>,   // w, h, mode (1 blend, 2 motion), debug vectors
    f: vec4<f32>,      // t, grid w, grid h, 0
};

@group(0) @binding(0) var<uniform> P: Params;
@group(0) @binding(1) var frame_a: texture_2d<f32>;
@group(0) @binding(2) var frame_b: texture_2d<f32>;
@group(0) @binding(3) var mv_fwd: texture_2d<f32>;
@group(0) @binding(4) var mv_bwd: texture_2d<f32>;
@group(0) @binding(5) var samp: sampler;
@group(0) @binding(6) var dst: texture_storage_2d<rgba16float, write>;

fn inv_size() -> vec2<f32> {
    return vec2<f32>(1.0) / vec2<f32>(P.size.xy);
}

fn sa(p: vec2<f32>) -> vec3<f32> {
    return textureSampleLevel(frame_a, samp, p * inv_size(), 0.0).rgb;
}
fn sb(p: vec2<f32>) -> vec3<f32> {
    return textureSampleLevel(frame_b, samp, p * inv_size(), 0.0).rgb;
}
// Field texel centres sit at block centres (8 px blocks in full resolution).
fn field_uv(p: vec2<f32>) -> vec2<f32> {
    return p / (P.f.yz * 8.0);
}
fn mvf(p: vec2<f32>) -> vec4<f32> {
    return textureSampleLevel(mv_fwd, samp, field_uv(p), 0.0);
}
fn mvb(p: vec2<f32>) -> vec4<f32> {
    return textureSampleLevel(mv_bwd, samp, field_uv(p), 0.0);
}

fn luma(c: vec3<f32>) -> f32 {
    return dot(c, vec3<f32>(0.2126, 0.7152, 0.0722));
}

// Bidirectional matching error of displacement d around p (5-tap support).
fn err_of(p: vec2<f32>, d: vec2<f32>, t: f32) -> f32 {
    let pa = p - t * d;
    let pb = p + (1.0 - t) * d;
    var e = 0.0;
    e += abs(luma(sa(pa)) - luma(sb(pb))) * 2.0;
    e += abs(luma(sa(pa + vec2<f32>(1.5, 1.5))) - luma(sb(pb + vec2<f32>(1.5, 1.5))));
    e += abs(luma(sa(pa + vec2<f32>(-1.5, 1.5))) - luma(sb(pb + vec2<f32>(-1.5, 1.5))));
    e += abs(luma(sa(pa + vec2<f32>(1.5, -1.5))) - luma(sb(pb + vec2<f32>(1.5, -1.5))));
    e += abs(luma(sa(pa + vec2<f32>(-1.5, -1.5))) - luma(sb(pb + vec2<f32>(-1.5, -1.5))));
    return e / 6.0;
}

fn hsv2rgb(h: f32, s: f32, v: f32) -> vec3<f32> {
    let k = vec3<f32>(1.0, 2.0 / 3.0, 1.0 / 3.0);
    let p = abs(fract(vec3<f32>(h) + k) * 6.0 - vec3<f32>(3.0));
    return v * mix(vec3<f32>(1.0), clamp(p - vec3<f32>(1.0), vec3<f32>(0.0), vec3<f32>(1.0)), s);
}

@compute @workgroup_size(8, 8)
fn cs_interp(@builtin(global_invocation_id) id: vec3<u32>) {
    if (id.x >= P.size.x || id.y >= P.size.y) { return; }
    let p = vec2<f32>(id.xy) + vec2<f32>(0.5);
    let t = P.f.x;

    if (P.size.z == 1u) {
        textureStore(dst, vec2<i32>(id.xy), vec4<f32>(mix(sa(p), sb(p), t), 1.0));
        return;
    }

    // Candidate displacements (A -> B), each refined with one fixed-point lookup.
    var dF = -mvf(p).xy;
    dF = -mvf(p + (1.0 - t) * dF).xy;
    var dG = mvb(p).xy;
    dG = mvb(p - t * dG).xy;
    let dM = (dF + dG) * 0.5;

    var best_d = vec2<f32>(0.0);
    // Zero motion is slightly favoured: keeps static HUD / overlays rock solid.
    var best_e = err_of(p, best_d, t) * 0.85;
    let eF = err_of(p, dF, t);
    if (eF < best_e) { best_e = eF; best_d = dF; }
    let eG = err_of(p, dG, t);
    if (eG < best_e) { best_e = eG; best_d = dG; }
    let eM = err_of(p, dM, t);
    if (eM < best_e) { best_e = eM; best_d = dM; }

    let ca = sa(p - t * best_d);
    let cb = sb(p + (1.0 - t) * best_d);
    let blended = mix(ca, cb, t);
    // Unreliable match (occlusion, scene cut, very fast motion): use one-sided warp from
    // the temporally closest frame instead of ghosting.
    let conf = 1.0 - smoothstep(0.03, 0.10, best_e);
    var fallback = cb;
    if (t < 0.5) { fallback = ca; }
    var col = mix(fallback, blended, conf);

    if (P.size.w == 1u) {
        let m = length(best_d);
        let h = atan2(best_d.y, best_d.x) / 6.2831853 + 0.5;
        let vis = hsv2rgb(h, clamp(m / 24.0, 0.0, 1.0), 1.0);
        col = mix(col, vis * mix(0.3, 1.0, conf), 0.55);
    }
    textureStore(dst, vec2<i32>(id.xy), vec4<f32>(col, 1.0));
}
