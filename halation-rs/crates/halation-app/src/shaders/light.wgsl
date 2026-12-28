// Port of Halation/Drawing/LightShader.swift. Sizes are design units; the screen is 720 tall.

struct Look {
    size: vec2<f32>,
    head: f32,
    reach: f32,
    trail: f32,
    still: f32,
    beat: f32,
    strength: f32,
    spill: f32,
    boost: f32,
    pad: vec2<f32>,
    color: vec4<f32>,
    inset: f32,
    corner: f32,
    top_corner: f32,
    pixel: f32,
};

struct Point {
    @builtin(position) place: vec4<f32>,
    @location(0) uv: vec2<f32>,
};

@group(0) @binding(0) var<uniform> look: Look;
@group(0) @binding(1) var<uniform> table: array<vec4<f32>, 16>;
@group(0) @binding(2) var<uniform> widths: vec4<f32>;
@group(0) @binding(3) var spill_tex: texture_2d<f32>;
@group(0) @binding(4) var bleed_tex: texture_2d<f32>;
@group(0) @binding(5) var samp: sampler;

@vertex
fn cover(@builtin(vertex_index) i: u32) -> Point {
    let uv = vec2<f32>(f32((i << 1u) & 2u), f32(i & 2u));
    var out: Point;
    out.place = vec4<f32>(uv * vec2<f32>(2.0, -2.0) + vec2<f32>(-1.0, 1.0), 0.0, 1.0);
    out.uv = uv;
    return out;
}

fn table_at(i: i32) -> f32 {
    let slot = table[i / 4];
    let lane = i % 4;
    if lane == 0 { return slot.x; }
    if lane == 1 { return slot.y; }
    if lane == 2 { return slot.z; }
    return slot.w;
}

fn measure(p: vec2<f32>) -> vec2<f32> {
    let b = look.size / 2.0 - vec2<f32>(look.inset);
    let q = p - look.size / 2.0;
    let t = look.top_corner;
    let l = look.corner;
    let quarter = 1.57079637;
    let top = b.x - t;
    let right = 2.0 * b.y - t - l;
    let bottom = 2.0 * (b.x - l);
    let lap = 2.0 * top + 2.0 * right + bottom + 2.0 * quarter * (t + l);
    let left = q.x < 0.0;
    let x = abs(q.x);
    let r = select(l, t, q.y < 0.0);
    let c = vec2<f32>(b.x - r, b.y - r);
    let d = vec2<f32>(x, abs(q.y)) - c;
    var away: f32;
    var along: f32;
    if d.x > 0.0 && d.y > 0.0 && r > 0.0 {
        let turn = atan2(d.x, d.y);
        away = abs(length(d) - r);
        along = select(top + quarter * t + right + (quarter - turn) * l, top + turn * t, q.y < 0.0);
    } else if b.x - x < b.y - abs(q.y) {
        away = abs(b.x - x);
        along = top + quarter * t + clamp(q.y + b.y - t, 0.0, right);
    } else {
        away = abs(b.y - abs(q.y));
        along = select(lap / 2.0 - min(x, b.x - l), min(x, top), q.y < 0.0);
    }
    let walked = select(along, lap - along, left);
    return vec2<f32>(away, walked / lap);
}

fn tail(behind: f32) -> f32 {
    let i = clamp(behind / 0.33, 0.0, 1.0) * 63.0;
    let a = i32(i);
    return mix(table_at(a), table_at(min(a + 1, 63)), i - f32(a));
}

fn lit(along: f32, soft: f32) -> vec2<f32> {
    var behind = fract(look.head - along);
    if behind > (look.reach + 1.0) / 2.0 {
        behind -= 1.0;
    }
    let ends = clamp(behind / soft + 0.5, 0.0, 1.0) * select(clamp((look.reach - behind) / soft + 0.5, 0.0, 1.0), 1.0, look.reach >= 1.0 && look.trail < 0.5);
    return vec2<f32>(ends, max(behind, 0.0));
}

@fragment
fn layer(in: Point) -> @location(0) vec4<f32> {
    let m = measure(in.uv * look.size);
    let unit = widths.w;
    let lap = 2.0 * (look.size.x + look.size.y);
    let wide = clamp((widths.x / 2.0 - m.x) / unit + 0.5, 0.0, 1.0);
    let thin = clamp((widths.y / 2.0 - m.x) / unit + 0.5, 0.0, 1.0);
    var value = 0.8 * wide;
    if look.still <= 0.5 {
        let on = lit(m.y, unit / lap);
        let head = tail(on.y) * wide * on.x;
        let trail = widths.z * look.trail * thin * on.x;
        value = 1.0 - (1.0 - head) * (1.0 - trail);
    }
    return vec4<f32>(value, value, value, 1.0);
}

@fragment
fn blur(in: Point) -> @location(0) vec4<f32> {
    let sigma = max(widths.z, 0.5);
    var sum = textureSample(spill_tex, samp, in.uv).r;
    var total = 1.0;
    var i = 1.0;
    loop {
        if i >= 3.0 * sigma { break; }
        let a = exp(-i * i / (2.0 * sigma * sigma));
        let b = exp(-(i + 1.0) * (i + 1.0) / (2.0 * sigma * sigma));
        let w = a + b;
        let o = widths.xy * (i + b / w);
        sum += w * (textureSample(spill_tex, samp, in.uv + o).r + textureSample(spill_tex, samp, in.uv - o).r);
        total += 2.0 * w;
        i += 2.0;
    }
    let value = sum / total;
    return vec4<f32>(value, value, value, 1.0);
}

fn line(away: f32, width: f32) -> f32 {
    let s = 0.6 * 1.7;
    return clamp(0.5 * (tanh((away + width / 2.0) / s * 1.2) - tanh((away - width / 2.0) / s * 1.2)), 0.0, 1.0);
}

fn noise(p: vec2<f32>) -> f32 {
    return fract(52.9829189 * fract(dot(p, vec2<f32>(0.06711056, 0.00583715))));
}

@fragment
fn light(in: Point) -> @location(0) vec4<f32> {
    let color = look.color.rgb;
    let outer = textureSample(spill_tex, samp, in.uv).r * min(1.0, (0.45 + 0.45 * look.beat) * look.strength * look.spill);
    let middle = textureSample(bleed_tex, samp, in.uv).r * min(1.0, (0.55 + 0.40 * look.beat) * look.strength * look.spill);
    let soft = 1.0 - (1.0 - outer) * (1.0 - middle);
    var result = vec4<f32>(color * soft, soft);

    let m = measure(in.uv * look.size);
    if m.x < 8.0 {
        var bright: f32;
        var trail = 0.0;
        if look.still > 0.5 {
            bright = 0.8 * line(m.x, 4.0 + 1.6 * look.beat);
        } else {
            let on = lit(m.y, max(look.pixel, 1.2) / (2.0 * (look.size.x + look.size.y)));
            bright = tail(on.y) * on.x * line(m.x, 4.0 + 1.6 * look.beat);
            trail = 0.55 * look.trail * on.x * line(m.x, 3.0);
        }
        var core = vec4<f32>(color * trail, trail) * (1.0 - bright) + vec4<f32>(mix(color, vec3<f32>(1.0), 0.3) * look.boost, 1.0) * bright;
        core *= look.strength;
        result = core + result * (1.0 - core.a);
    }
    let grain = noise(in.place.xy) + noise(in.place.xy + 47.0) - 1.0;
    result = vec4<f32>(max(result.rgb + grain / 255.0 * smoothstep(0.0, 0.004, result.a), vec3<f32>(0.0)), result.a);
    result.a = max(result.a, min(1.0, max(result.r, max(result.g, result.b)) / max(look.boost, 1.0)));
    return result;
}
