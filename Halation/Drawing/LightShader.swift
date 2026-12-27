/// The light's drawing code. macOS compiles it when Halation opens, so building the app needs no extra Xcode download.
/// Sizes are in design units: the screen is always 720 tall.
enum LightShader {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Look {
        float2 size;            // the screen in design units
        float head, reach, trail, still;
        float beat, strength, spill, boost;
        float4 color;
        float inset, corner, topCorner, pixel;
    };
    struct Point { float4 place [[position]]; float2 uv; };

    vertex Point cover(uint i [[vertex_id]]) {
        float2 uv = float2((i << 1) & 2, i & 2);
        return { float4(uv * float2(2, -2) + float2(-1, 1), 0, 1), uv };
    }

    // How far a point is from the path, and where along the lap that is (0 to 1, clockwise from top centre).
    static float2 measure(float2 p, constant Look &k) {
        float2 b = k.size / 2 - k.inset, q = p - k.size / 2;
        float t = k.topCorner, l = k.corner, quarter = M_PI_F / 2;
        float top = b.x - t, right = 2 * b.y - t - l, bottom = 2 * (b.x - l);
        float lap = 2 * top + 2 * right + bottom + 2 * quarter * (t + l);
        bool left = q.x < 0; float x = abs(q.x);
        float r = q.y < 0 ? t : l;
        float2 c = float2(b.x - r, b.y - r), d = float2(x, abs(q.y)) - c;
        float away, along;      // along the right-hand half
        if (d.x > 0 && d.y > 0 && r > 0) {
            float turn = atan2(d.x, d.y);     // 0 on the flat side, a quarter turn at the upright side
            away = abs(length(d) - r);
            along = q.y < 0 ? top + turn * t : top + quarter * t + right + (quarter - turn) * l;
        } else if (b.x - x < b.y - abs(q.y)) {
            away = abs(b.x - x);
            along = top + quarter * t + clamp(q.y + b.y - t, 0.0, right);
        } else {
            away = abs(b.y - abs(q.y));
            along = q.y < 0 ? min(x, top) : lap / 2 - min(x, b.x - l);
        }
        return float2(away, (left ? lap - along : along) / lap);
    }

    // The tail behind the head, from a table of 64 steps that covers 33% of a lap.
    static float tail(float behind, constant float *table) {
        float i = clamp(behind / 0.33, 0.0, 1.0) * 63;
        int a = int(i);
        return mix(table[a], table[min(a + 1, 63)], i - a);
    }

    // x: how much of the lit part covers this point. y: how far behind the head it is.
    static float2 lit(float along, float soft, constant Look &k) {
        float behind = fract(k.head - along);
        if (behind > (k.reach + 1) / 2) behind -= 1;
        // A full lap has no ends.
        float ends = k.reach >= 1 && k.trail < 0.5 ? clamp(behind / soft + 0.5, 0.0, 1.0)
            : clamp(behind / soft + 0.5, 0.0, 1.0) * clamp((k.reach - behind) / soft + 0.5, 0.0, 1.0);
        return float2(ends, max(behind, 0.0));
    }

    // One soft layer before it's blurred, drawn very small.
    fragment float layer(Point in [[stage_in]], constant Look &k [[buffer(0)]], constant float *table [[buffer(1)]], constant float4 &w [[buffer(2)]]) {
        float2 m = measure(in.uv * k.size, k);
        float unit = w.w, lap = 2 * (k.size.x + k.size.y);
        float wide = clamp((w.x / 2 - m.x) / unit + 0.5, 0.0, 1.0), thin = clamp((w.y / 2 - m.x) / unit + 0.5, 0.0, 1.0);
        if (k.still > 0.5) return 0.8 * wide;
        float2 on = lit(m.y, unit / lap, k);
        float head = tail(on.y, table) * wide * on.x, trail = w.z * k.trail * thin * on.x;
        return 1 - (1 - head) * (1 - trail);
    }

    fragment float blur(Point in [[stage_in]], texture2d<float> from [[texture(0)]], constant float3 &way [[buffer(0)]]) {
        constexpr sampler s(filter::linear, address::clamp_to_zero);
        float sigma = way.z, sum = from.sample(s, in.uv).r, total = 1;
        for (float i = 1; i < 3 * sigma; i += 2) {
            float a = exp(-i * i / (2 * sigma * sigma)), b = exp(-(i + 1) * (i + 1) / (2 * sigma * sigma)), w = a + b;
            float2 o = way.xy * (i + b / w);
            sum += w * (from.sample(s, in.uv + o).r + from.sample(s, in.uv - o).r);
            total += 2 * w;
        }
        return sum / total;
    }

    static float line(float away, float width) {
        // A hairline blur of 0.6, worked out directly.
        float s = 0.6 * 1.7;
        return clamp(0.5 * (tanh((away + width / 2) / s * 1.2) - tanh((away - width / 2) / s * 1.2)), 0.0, 1.0);
    }

    static float noise(float2 p) { return fract(52.9829189 * fract(dot(p, float2(0.06711056, 0.00583715)))); }

    fragment float4 light(Point in [[stage_in]], texture2d<float> spill [[texture(0)]], texture2d<float> bleed [[texture(1)]],
                          constant Look &k [[buffer(0)]], constant float *table [[buffer(1)]]) {
        constexpr sampler s(filter::linear, address::clamp_to_edge);
        float3 color = k.color.rgb;
        float outer = spill.sample(s, in.uv).r * min(1.0, (0.45 + 0.45 * k.beat) * k.strength * k.spill);
        float middle = bleed.sample(s, in.uv).r * min(1.0, (0.55 + 0.40 * k.beat) * k.strength * k.spill);
        float soft = 1 - (1 - outer) * (1 - middle);
        float4 result = float4(color * soft, soft);

        float2 m = measure(in.uv * k.size, k);
        if (m.x < 8) {
            float bright, trail = 0;
            if (k.still > 0.5) bright = 0.8 * line(m.x, 4 + 1.6 * k.beat);
            else {
                float2 on = lit(m.y, max(k.pixel, 1.2) / (2 * (k.size.x + k.size.y)), k);
                bright = tail(on.y, table) * on.x * line(m.x, 4 + 1.6 * k.beat);
                trail = 0.55 * k.trail * on.x * line(m.x, 3);
            }
            float4 core = float4(color * trail, trail) * (1 - bright) + float4(mix(color, float3(1), 0.3) * k.boost, 1) * bright;
            core *= k.strength;
            result = core + result * (1 - core.a);
        }
        // A trace of noise, so dark fades never show bands.
        float grain = noise(in.place.xy) + noise(in.place.xy + 47.0) - 1;
        result.rgb = max(result.rgb + grain / 255 * smoothstep(0.0, 0.004, result.a), 0.0);
        result.a = max(result.a, min(1.0, max(result.r, max(result.g, result.b)) / max(k.boost, 1.0)));
        return result;
    }
    """
}
