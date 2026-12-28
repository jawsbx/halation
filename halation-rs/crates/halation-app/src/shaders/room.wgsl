// Port of Halation/Drawing/RoomShader.swift. Phase 1 draws the torn print and album colour.
// Cut-out, face pan, and lettering stay on the no-subject fallback: has_cut stays 0.

struct Room {
    size: vec2<f32>,
    place: vec2<f32>,
    drift: vec2<f32>,
    rub_back: vec2<f32>,
    rub_front: vec2<f32>,
    grain: vec2<f32>,
    cut: f32,
    full: f32,
    pan: f32,
    scene: f32,
    shown: f32,
    art: f32,
    rest: f32,
    cut_alpha: f32,
    has_cut: f32,
    label: f32,
    pad: vec2<f32>,
};

struct Base {
    size: vec2<f32>,
    corner: vec2<f32>,
    side: f32,
    weight: f32,
    _pad: vec2<f32>,
};

struct Point {
    @builtin(position) place: vec4<f32>,
    @location(0) uv: vec2<f32>,
};

@group(0) @binding(0) var<uniform> room: Room;
@group(0) @binding(1) var<uniform> base: Base;
@group(0) @binding(2) var samp: sampler;
@group(0) @binding(3) var base_tex: texture_2d<f32>;
@group(0) @binding(4) var picture_tex: texture_2d<f32>;
@group(0) @binding(5) var fibre_tex: texture_2d<f32>;
@group(0) @binding(6) var grain_tex: texture_2d<f32>;
@group(0) @binding(7) var overlay_tex: texture_2d<f32>;
@group(0) @binding(8) var tile: sampler;

@vertex
fn fill(@builtin(vertex_index) i: u32) -> Point {
    let uv = vec2<f32>(f32((i << 1u) & 2u), f32(i & 2u));
    var out: Point;
    out.place = vec4<f32>(uv * vec2<f32>(2.0, -2.0) + vec2<f32>(-1.0, 1.0), 0.0, 1.0);
    out.uv = uv;
    return out;
}

@fragment
fn base_pass(in: Point) -> @location(0) vec4<f32> {
    let uv = (in.uv * base.size - base.corner) / base.side;
    return vec4<f32>(textureSample(base_tex, samp, uv).rgb * base.weight, 1.0);
}

@fragment
fn show(in: Point) -> @location(0) vec4<f32> {
    return vec4<f32>(textureSample(base_tex, samp, in.uv).rgb, 1.0);
}

fn over(top: vec4<f32>, under: vec4<f32>) -> vec4<f32> {
    return top + under * (1.0 - top.a);
}

fn overlay_blend(under: vec3<f32>, top: vec3<f32>, amount: f32) -> vec3<f32> {
    let mixed = select(1.0 - 2.0 * (1.0 - under) * (1.0 - top), 2.0 * under * top, under <= vec3<f32>(0.5));
    return mix(under, mixed, amount);
}

@fragment
fn room_pass(in: Point) -> @location(0) vec4<f32> {
    let at = in.uv * room.size;
    let dark = select(mix(0.70, 0.40, in.uv.x * 2.0 - 1.0), mix(0.86, 0.70, in.uv.x * 2.0), in.uv.x < 0.5);
    var color = textureSample(base_tex, samp, in.uv).rgb * (1.0 - dark);

    if room.shown > 0.002 {
        var scene = vec4<f32>(0.0);
        if room.scene < 0.5 {
            scene = textureSample(picture_tex, samp, in.uv);
        } else if room.scene > 1.5 {
            let uv = (at + vec2<f32>(0.0, room.pan)) / (1280.0 * room.full);
            scene = vec4<f32>(textureSample(picture_tex, samp, uv).rgb, 1.0);
        }
        // No cut-out in phase 1. The torn print is the picture.
        scene *= room.art;
        scene *= room.shown;
        color = scene.rgb + color * (1.0 - scene.a);
    }
    color = overlay_blend(color, textureSample(fibre_tex, tile, at / 512.0).rgb, 0.40);
    color = overlay_blend(color, textureSample(grain_tex, tile, (at + room.grain) / 320.0).rgb, 0.12);
    color *= 1.0 - 0.55 * room.rest;
    let words = textureSample(overlay_tex, samp, in.uv);
    color = words.rgb + color * (1.0 - words.a);
    return vec4<f32>(color, 1.0);
}
