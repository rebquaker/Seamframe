// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors
// The FSR 1.0 EASU part is a port of AMD code: MIT, Copyright (c) 2021 Advanced Micro Devices, Inc.
// See THIRD-PARTY-NOTICES.md for the full license text.

// Spatial upscalers: bilinear, bicubic (Catmull-Rom) and AMD FidelityFX Super Resolution 1.0 EASU.
// EASU is a port of the reference FsrEasuF (MIT licensed, (c) Advanced Micro Devices, Inc.).

struct Params {
    size: vec4<u32>,   // out w, out h, in w, in h
    rect: vec4<f32>,   // source rectangle in input pixels: x0, y0, w, h
};

@group(0) @binding(0) var<uniform> P: Params;
@group(0) @binding(1) var src: texture_2d<f32>;
@group(0) @binding(2) var samp: sampler;
@group(0) @binding(3) var dst: texture_storage_2d<rgba16float, write>;

// Continuous input coordinate (pixel units, 0 = left edge) of the centre of output pixel ip.
fn src_pos(ip: vec2<u32>) -> vec2<f32> {
    return P.rect.xy + (vec2<f32>(ip) + vec2<f32>(0.5)) * P.rect.zw / vec2<f32>(P.size.xy);
}

fn ld(p: vec2<i32>) -> vec3<f32> {
    let s = vec2<i32>(P.size.zw) - vec2<i32>(1);
    return clamp(textureLoad(src, clamp(p, vec2<i32>(0), s), 0).rgb, vec3<f32>(0.0), vec3<f32>(1.0));
}

@compute @workgroup_size(8, 8)
fn cs_bilinear(@builtin(global_invocation_id) id: vec3<u32>) {
    if (id.x >= P.size.x || id.y >= P.size.y) { return; }
    let uv = src_pos(id.xy) / vec2<f32>(P.size.zw);
    let c = textureSampleLevel(src, samp, uv, 0.0);
    textureStore(dst, vec2<i32>(id.xy), vec4<f32>(c.rgb, 1.0));
}

fn cr_weights(t: f32) -> vec4<f32> {
    let w0 = t * (-0.5 + t * (1.0 - 0.5 * t));
    let w1 = 1.0 + t * t * (-2.5 + 1.5 * t);
    let w2 = t * (0.5 + t * (2.0 - 1.5 * t));
    let w3 = t * t * (-0.5 + 0.5 * t);
    return vec4<f32>(w0, w1, w2, w3);
}

@compute @workgroup_size(8, 8)
fn cs_bicubic(@builtin(global_invocation_id) id: vec3<u32>) {
    if (id.x >= P.size.x || id.y >= P.size.y) { return; }
    let pp = src_pos(id.xy) - vec2<f32>(0.5);
    let f = floor(pp);
    let t = pp - f;
    let i = vec2<i32>(f);
    let wx = cr_weights(t.x);
    let wy = cr_weights(t.y);
    var acc = vec3<f32>(0.0);
    for (var y = 0; y < 4; y++) {
        var row = vec3<f32>(0.0);
        for (var x = 0; x < 4; x++) {
            row += ld(i + vec2<i32>(x - 1, y - 1)) * wx[x];
        }
        acc += row * wy[y];
    }
    // Anti-ringing: clamp to the 2x2 neighbourhood.
    let a = ld(i);
    let b = ld(i + vec2<i32>(1, 0));
    let c = ld(i + vec2<i32>(0, 1));
    let d = ld(i + vec2<i32>(1, 1));
    let mn = min(min(a, b), min(c, d));
    let mx = max(max(a, b), max(c, d));
    acc = clamp(acc, mn, mx);
    textureStore(dst, vec2<i32>(id.xy), vec4<f32>(acc, 1.0));
}

// ------------------------------- FSR 1.0 EASU -------------------------------

fn easu_luma(c: vec3<f32>) -> f32 {
    return c.b * 0.5 + (c.r * 0.5 + c.g);
}

fn easu_set(dir: ptr<function, vec2<f32>>, len: ptr<function, f32>, w: f32,
            lA: f32, lB: f32, lC: f32, lD: f32, lE: f32) {
    // Direction is the '+' diff.
    //    a
    //  b c d
    //    e
    let dc = lD - lC;
    let cb = lC - lB;
    var lenX = max(abs(dc), abs(cb));
    lenX = 1.0 / max(lenX, 1.0 / 65536.0);
    let dirX = lD - lB;
    (*dir).x += dirX * w;
    lenX = clamp(abs(dirX) * lenX, 0.0, 1.0);
    lenX *= lenX;
    *len += lenX * w;

    let ec = lE - lC;
    let ca = lC - lA;
    var lenY = max(abs(ec), abs(ca));
    lenY = 1.0 / max(lenY, 1.0 / 65536.0);
    let dirY = lE - lA;
    (*dir).y += dirY * w;
    lenY = clamp(abs(dirY) * lenY, 0.0, 1.0);
    lenY *= lenY;
    *len += lenY * w;
}

fn easu_tap(aC: ptr<function, vec3<f32>>, aW: ptr<function, f32>, off: vec2<f32>, dir: vec2<f32>,
            len2: vec2<f32>, lob: f32, clp: f32, c: vec3<f32>) {
    // Rotate offset by direction.
    var v = vec2<f32>(off.x * dir.x + off.y * dir.y, off.x * (-dir.y) + off.y * dir.x);
    // Anisotropy.
    v *= len2;
    // Distance^2, limited to the window.
    let d2 = min(dot(v, v), clp);
    // Approximation of lanczos2 without sin() or rcp(), or sqrt() to get x.
    //  (25/16 * (2/5 * x^2 - 1)^2 - (25/16 - 1)) * (1/4 * x^2 - 1)^2
    var wB = 0.4 * d2 - 1.0;
    var wA = lob * d2 - 1.0;
    wB *= wB;
    wA *= wA;
    wB = 1.5625 * wB - 0.5625;
    let w = wB * wA;
    *aC += c * w;
    *aW += w;
}

@compute @workgroup_size(8, 8)
fn cs_easu(@builtin(global_invocation_id) id: vec3<u32>) {
    if (id.x >= P.size.x || id.y >= P.size.y) { return; }
    let pp0 = src_pos(id.xy) - vec2<f32>(0.5);
    let fp = floor(pp0);
    let pp = pp0 - fp;
    let ip = vec2<i32>(fp);

    // 12-tap kernel.
    //    b c
    //  e f g h
    //  i j k l
    //    n o
    let b = ld(ip + vec2<i32>(0, -1));
    let c = ld(ip + vec2<i32>(1, -1));
    let e = ld(ip + vec2<i32>(-1, 0));
    let f = ld(ip + vec2<i32>(0, 0));
    let g = ld(ip + vec2<i32>(1, 0));
    let h = ld(ip + vec2<i32>(2, 0));
    let i = ld(ip + vec2<i32>(-1, 1));
    let j = ld(ip + vec2<i32>(0, 1));
    let k = ld(ip + vec2<i32>(1, 1));
    let l = ld(ip + vec2<i32>(2, 1));
    let n = ld(ip + vec2<i32>(0, 2));
    let o = ld(ip + vec2<i32>(1, 2));

    let bL = easu_luma(b);
    let cL = easu_luma(c);
    let eL = easu_luma(e);
    let fL = easu_luma(f);
    let gL = easu_luma(g);
    let hL = easu_luma(h);
    let iL = easu_luma(i);
    let jL = easu_luma(j);
    let kL = easu_luma(k);
    let lL = easu_luma(l);
    let nL = easu_luma(n);
    let oL = easu_luma(o);

    var dir = vec2<f32>(0.0);
    var len = 0.0;
    easu_set(&dir, &len, (1.0 - pp.x) * (1.0 - pp.y), bL, eL, fL, gL, jL);
    easu_set(&dir, &len, pp.x * (1.0 - pp.y), cL, fL, gL, hL, kL);
    easu_set(&dir, &len, (1.0 - pp.x) * pp.y, fL, iL, jL, kL, nL);
    easu_set(&dir, &len, pp.x * pp.y, gL, jL, kL, lL, oL);

    // Normalize with approximation, and cleanup close to zero.
    let dir2 = dir * dir;
    var dirR = dir2.x + dir2.y;
    let zro = dirR < (1.0 / 32768.0);
    dirR = inverseSqrt(max(dirR, 1.0 / 32768.0));
    if (zro) {
        dirR = 1.0;
        dir.x = 1.0;
    }
    dir *= dirR;
    // Transform from {0 to 2} to {0 to 1} range, and shape with square.
    len = len * 0.5;
    len *= len;
    // Stretch kernel {1.0 vert|horz, to sqrt(2.0) on diagonal}.
    let stretch = dot(dir, dir) / max(max(abs(dir.x), abs(dir.y)), 1.0 / 65536.0);
    // Anisotropic length after rotation.
    let len2 = vec2<f32>(1.0 + (stretch - 1.0) * len, 1.0 - 0.5 * len);
    // Based on the amount of 'edge', the window shifts from +/-{sqrt(2.0) to slightly beyond 2.0}.
    let lob = 0.5 + ((1.0 / 4.0 - 0.04) - 0.5) * len;
    // Set distance^2 clipping point to the end of the adjustable window.
    let clp = 1.0 / lob;

    // Accumulation mixed with min/max of 4 nearest.
    let min4 = min(min(f, g), min(j, k));
    let max4 = max(max(f, g), max(j, k));
    var aC = vec3<f32>(0.0);
    var aW = 0.0;
    easu_tap(&aC, &aW, vec2<f32>(0.0, -1.0) - pp, dir, len2, lob, clp, b);
    easu_tap(&aC, &aW, vec2<f32>(1.0, -1.0) - pp, dir, len2, lob, clp, c);
    easu_tap(&aC, &aW, vec2<f32>(-1.0, 1.0) - pp, dir, len2, lob, clp, i);
    easu_tap(&aC, &aW, vec2<f32>(0.0, 1.0) - pp, dir, len2, lob, clp, j);
    easu_tap(&aC, &aW, vec2<f32>(0.0, 0.0) - pp, dir, len2, lob, clp, f);
    easu_tap(&aC, &aW, vec2<f32>(-1.0, 0.0) - pp, dir, len2, lob, clp, e);
    easu_tap(&aC, &aW, vec2<f32>(1.0, 1.0) - pp, dir, len2, lob, clp, k);
    easu_tap(&aC, &aW, vec2<f32>(2.0, 1.0) - pp, dir, len2, lob, clp, l);
    easu_tap(&aC, &aW, vec2<f32>(2.0, 0.0) - pp, dir, len2, lob, clp, h);
    easu_tap(&aC, &aW, vec2<f32>(1.0, 0.0) - pp, dir, len2, lob, clp, g);
    easu_tap(&aC, &aW, vec2<f32>(1.0, 2.0) - pp, dir, len2, lob, clp, o);
    easu_tap(&aC, &aW, vec2<f32>(0.0, 2.0) - pp, dir, len2, lob, clp, n);
    let pix = min(max4, max(min4, aC / aW));
    textureStore(dst, vec2<i32>(id.xy), vec4<f32>(pix, 1.0));
}
