// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

// Hierarchical block-matching motion estimation (coarse-to-fine) on a luma pyramid.
//
// Field convention: for a cell at position x in the CURRENT frame, the stored vector v
// (in full-resolution pixels) satisfies  cur(x) ~= ref(x + v).

struct Params {
    lvl: vec4<u32>,     // level w, level h, grid w, grid h
    parent: vec4<u32>,  // parent grid w, parent grid h, has_parent, subpixel
    f: vec4<f32>,       // scale (level px -> full px), search radius, lambda, 0
};

@group(0) @binding(0) var<uniform> P: Params;
@group(0) @binding(1) var cur: texture_2d<f32>;
@group(0) @binding(2) var refl: texture_2d<f32>;
@group(0) @binding(3) var parent_mv: texture_2d<f32>;
@group(0) @binding(4) var out_mv: texture_storage_2d<rgba16float, write>;

const BLK: i32 = 4;  // block size at the level
const WIN: i32 = 6;  // matching window (block + 1px border)

var<private> cw: array<f32, 36>;

fn ld(t: texture_2d<f32>, p: vec2<i32>) -> f32 {
    let s = vec2<i32>(P.lvl.xy) - vec2<i32>(1);
    return textureLoad(t, clamp(p, vec2<i32>(0), s), 0).r;
}

fn ref_bilinear(p: vec2<f32>) -> f32 {
    let f = floor(p);
    let fr = p - f;
    let i = vec2<i32>(f);
    let a = ld(refl, i);
    let b = ld(refl, i + vec2<i32>(1, 0));
    let c = ld(refl, i + vec2<i32>(0, 1));
    let d = ld(refl, i + vec2<i32>(1, 1));
    return mix(mix(a, b, fr.x), mix(c, d, fr.x), fr.y);
}

fn cost_int(o: vec2<i32>, v: vec2<i32>) -> f32 {
    var s = 0.0;
    for (var j = 0; j < WIN; j++) {
        for (var i = 0; i < WIN; i++) {
            s += abs(cw[j * WIN + i] - ld(refl, o + vec2<i32>(i, j) + v));
        }
    }
    return s * (1.0 / 36.0);
}

fn cost_f(o: vec2<i32>, v: vec2<f32>) -> f32 {
    var s = 0.0;
    for (var j = 0; j < WIN; j++) {
        for (var i = 0; i < WIN; i++) {
            s += abs(cw[j * WIN + i] - ref_bilinear(vec2<f32>(o + vec2<i32>(i, j)) + v));
        }
    }
    return s * (1.0 / 36.0);
}

@compute @workgroup_size(8, 8)
fn cs_search(@builtin(global_invocation_id) id: vec3<u32>) {
    if (id.x >= P.lvl.z || id.y >= P.lvl.w) { return; }
    let g = vec2<i32>(id.xy);
    let o = g * BLK - vec2<i32>(1);
    for (var j = 0; j < WIN; j++) {
        for (var i = 0; i < WIN; i++) {
            cw[j * WIN + i] = ld(cur, o + vec2<i32>(i, j));
        }
    }
    let scale = P.f.x;
    let radius = i32(P.f.y);
    let lambda = P.f.z;

    // Flatness: in flat areas any vector matches, so bias strongly towards the prediction.
    var mean = 0.0;
    for (var k = 0; k < 36; k++) { mean += cw[k]; }
    mean *= (1.0 / 36.0);
    var dev = 0.0;
    for (var k = 0; k < 36; k++) { dev += abs(cw[k] - mean); }
    dev *= (1.0 / 36.0);
    let lam = lambda * (1.0 + 4.0 * clamp(1.0 - dev * 25.0, 0.0, 1.0));

    var pred = vec2<f32>(0.0);
    var best_v = vec2<i32>(0);
    var best_c = cost_int(o, best_v);

    if (P.parent.z == 1u) {
        let pg = g / 2;
        let pmax = vec2<i32>(P.parent.xy) - vec2<i32>(1);
        pred = textureLoad(parent_mv, clamp(pg, vec2<i32>(0), pmax), 0).xy / scale;
        best_c = best_c + lam * (abs(pred.x) + abs(pred.y));
        for (var dy = -1; dy <= 1; dy++) {
            for (var dx = -1; dx <= 1; dx++) {
                let q = clamp(pg + vec2<i32>(dx, dy), vec2<i32>(0), pmax);
                let pv = textureLoad(parent_mv, q, 0).xy / scale;
                let vi = vec2<i32>(round(pv));
                let d = vec2<f32>(vi) - pred;
                let c = cost_int(o, vi) + lam * (abs(d.x) + abs(d.y));
                if (c < best_c) {
                    best_c = c;
                    best_v = vi;
                }
            }
        }
    }

    // Local exhaustive search around the best candidate.
    let center = best_v;
    for (var dy = -radius; dy <= radius; dy++) {
        for (var dx = -radius; dx <= radius; dx++) {
            if (dx == 0 && dy == 0) { continue; }
            let v = center + vec2<i32>(dx, dy);
            let d = vec2<f32>(v) - pred;
            let c = cost_int(o, v) + lam * (abs(d.x) + abs(d.y));
            if (c < best_c) {
                best_c = c;
                best_v = v;
            }
        }
    }

    var best_f = vec2<f32>(best_v);
    // Half-pixel refinement on the finest level.
    if (P.parent.w == 1u) {
        let base = best_f;
        for (var dy = -1; dy <= 1; dy++) {
            for (var dx = -1; dx <= 1; dx++) {
                if (dx == 0 && dy == 0) { continue; }
                let v = base + vec2<f32>(f32(dx), f32(dy)) * 0.5;
                let d = v - pred;
                let c = cost_f(o, v) + lam * (abs(d.x) + abs(d.y));
                if (c < best_c) {
                    best_c = c;
                    best_f = v;
                }
            }
        }
    }
    // Store raw matching cost (without regulariser) for confidence.
    let raw = cost_f(o, best_f);
    textureStore(out_mv, g, vec4<f32>(best_f * scale, raw, 0.0));
}

// Edge-aware smoothing of the final field: removes isolated outliers.
@compute @workgroup_size(8, 8)
fn cs_smooth(@builtin(global_invocation_id) id: vec3<u32>) {
    if (id.x >= P.lvl.z || id.y >= P.lvl.w) { return; }
    let g = vec2<i32>(id.xy);
    let gmax = vec2<i32>(P.lvl.zw) - vec2<i32>(1);
    let c = textureLoad(cur, g, 0);
    // Vector median-ish: weight neighbours by match quality and similarity.
    var acc = vec2<f32>(0.0);
    var wsum = 0.0;
    let sigma = 2.0 + 0.25 * length(c.xy);
    let inv = 1.0 / (2.0 * sigma * sigma);
    for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
            let m = textureLoad(cur, clamp(g + vec2<i32>(dx, dy), vec2<i32>(0), gmax), 0);
            let d = m.xy - c.xy;
            var w = exp(-dot(d, d) * inv) / (m.z + 0.01);
            if (dx == 0 && dy == 0) { w *= 2.0; }
            acc += m.xy * w;
            wsum += w;
        }
    }
    textureStore(out_mv, g, vec4<f32>(acc / max(wsum, 1e-6), c.z, 0.0));
}
