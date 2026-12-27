/// Puts the room's layers together. Compiled when Halation opens, like the light.
enum RoomShader {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Room {
        float2 size;                // the screen in design units
        float2 place, drift;        // the cut-out's corner, and its slow movement
        float2 rubBack, rubFront, grain;
        float cut, full, pan;       // units for each cover pixel: the cut-out, then the full-screen picture
        float scene;                // 0 cover, 1 words, 2 collage
        float shown, art, rest, cutAlpha, hasCut, label;
    };
    struct Base { float2 size; float2 corner; float side, weight; };
    struct Point { float4 place [[position]]; float2 uv; };

    vertex Point fill(uint i [[vertex_id]]) {
        float2 uv = float2((i << 1) & 2, i & 2);
        return { float4(uv * float2(2, -2) + float2(-1, 1), 0, 1), uv };
    }

    // The blurred covers, added together by weight.
    fragment float4 base(Point in [[stage_in]], texture2d<float> soft [[texture(0)]], constant Base &b [[buffer(0)]]) {
        constexpr sampler s(filter::linear, address::clamp_to_edge);
        return float4(soft.sample(s, (in.uv * b.size - b.corner) / b.side).rgb * b.weight, 1);
    }

    // The finished room, stretched to the display.
    fragment float4 show(Point in [[stage_in]], texture2d<float> room [[texture(0)]]) {
        constexpr sampler s(filter::linear, address::clamp_to_edge);
        return float4(room.sample(s, in.uv).rgb, 1);
    }

    static float4 over(float4 top, float4 under) { return top + under * (1 - top.a); }
    static float3 overlay(float3 under, float3 top, float amount) {
        return mix(under, select(1 - 2 * (1 - under) * (1 - top), 2 * under * top, under <= 0.5), amount);
    }

    fragment float4 room(Point in [[stage_in]], constant Room &r [[buffer(0)]],
                         texture2d<float> base [[texture(0)]], texture2d<float> picture [[texture(1)]], texture2d<float> back [[texture(2)]],
                         texture2d<float> cut [[texture(3)]], texture2d<float> front [[texture(4)]], texture2d<float> label [[texture(5)]],
                         texture2d<float> fibre [[texture(6)]], texture2d<float> grain [[texture(7)]], texture2d<float> rubbed [[texture(8)]]) {
        constexpr sampler s(filter::linear, address::clamp_to_edge), tile(filter::linear, address::repeat);
        constexpr sampler sharp(filter::linear, mip_filter::linear, address::clamp_to_zero), full(filter::linear, mip_filter::linear, address::clamp_to_edge);
        float2 at = in.uv * r.size;
        // The blurred cover is always there, darkest on the left, so nothing ever cuts to black.
        float dark = in.uv.x < 0.5 ? mix(0.86, 0.70, in.uv.x * 2) : mix(0.70, 0.40, in.uv.x * 2 - 1);
        float3 color = base.sample(s, in.uv).rgb * (1 - dark);

        if (r.shown > 0.002) {
            float4 scene = 0;
            if (r.scene < 0.5) scene = picture.sample(s, in.uv);
            else if (r.scene > 1.5) scene = float4(picture.sample(full, (at + float2(0, r.pan)) / (1280 * r.full), bias(-0.4)).rgb, 1);
            scene = over(back.sample(s, in.uv) * (1 - 0.75 * rubbed.sample(tile, (at - r.rubBack) / 384).a), scene);
            if (r.hasCut > 0.5) {
                float2 q = (at - r.place - r.drift) / r.cut;
                scene = over(cut.sample(sharp, q / 1280, bias(-0.4)) * r.cutAlpha, scene);
                scene = over(front.sample(sharp, (q + 60) / 1400) * (1 - 0.75 * rubbed.sample(tile, (at - r.drift - r.rubFront) / 384).a) * r.cutAlpha, scene);
            }
            scene *= r.art;
            if (r.label > 0.002) scene = over(label.sample(s, in.uv) * r.label, scene);
            scene *= r.shown;
            color = scene.rgb + color * (1 - scene.a);
        }
        // One paper texture and film grain over everything ties it together.
        color = overlay(color, fibre.sample(tile, at / 512).rgb, 0.40);
        color = overlay(color, grain.sample(tile, (at + r.grain) / 320).rgb, 0.12);
        return float4(color * (1 - 0.55 * r.rest), 1);
    }
    """
}
