#include <metal_stdlib>
using namespace metal;

struct Sprite {
    float4 rect;
    float4 top;
    float4 bottom;
    float4 shape;
};
struct Vertex {
    float4 position [[position]];
    float2 uv;
    float2 at;
    float2 size [[flat]];
    float4 top [[flat]];
    float4 bottom [[flat]];
    float4 shape [[flat]];
    float4 frame [[flat]];
};

vertex Vertex waterfallVertex(uint v [[vertex_id]], uint i [[instance_id]],
                              const device Sprite *sprites [[buffer(0)]],
                              constant float4 &frame [[buffer(1)]]) {
    const float2 quad[6] = { {0,0},{1,0},{0,1},{0,1},{1,0},{1,1} };
    Sprite s = sprites[i];
    Vertex out;
    out.uv = quad[v];
    out.size = s.rect.zw;
    out.at = s.rect.xy + out.uv * out.size;
    out.position = float4(out.at / frame.xy * float2(2,-2) + float2(-1,1), 0, 1);
    out.top = s.top;
    out.bottom = s.bottom;
    out.shape = s.shape;
    out.frame = frame;
    return out;
}

float roundedDistance(float2 local, float2 size, float radius) {
    float2 center = size * .5;
    float2 q = abs(local - center) - center + radius;
    return length(max(q,0.0)) + min(max(q.x,q.y),0.0) - radius;
}

fragment float4 waterfallPixel(Vertex in [[stage_in]], texture2d<float> atlas [[texture(0)]]) {
    const int kind = int(in.shape.x + .5);
    float2 uv = in.uv, p = uv * in.size;
    float4 color = mix(in.top, in.bottom, uv.y);
    float aa = .65 / max(1.0, in.frame.w);
    if (kind == 0) return color;

    if (kind == 1) {
        float shade = 0.048 * (2.0 * uv.x-1) * (2.0 * uv.x-1);
        return float4(color.rgb * (1.0-shade),1);
    }
    if (kind == 5 || kind == 6) {
        if (kind == 5 && in.at.y > in.frame.z) discard_fragment();
        float2 q = (uv - .5) * 2.0;
        float falloff = saturate(1.0 - dot(q,q));
        return float4(in.top.rgb, in.top.a * falloff * falloff * falloff);
    }
    if (kind == 7) {
        constexpr sampler textSampler(coord::normalized, address::clamp_to_edge, filter::linear);
        float index = in.shape.z;
        float2 cell = float2(fmod(index,8.0), floor(index/8.0));
        float a = atlas.sample(textSampler, (uv + cell) / float2(8,4)).r;
        return float4(in.top.rgb, in.top.a * a);
    }
    if (kind == 8) {
        float fade = 1.0 - smoothstep(.5, 1.0, abs(uv.x*2.0 - 1.0));
        return float4(color.rgb, color.a * (.25 + fade * .75));
    }

    float radius = min(in.shape.y, min(in.size.x,in.size.y)*.5);
    float sd = roundedDistance(p, in.size, radius);
    color.a *= 1.0 - smoothstep(-aa,aa,sd);
    if (kind == 2) {
        // White keys: a shallow recess at the fallboard and a rounded front lip.
        float stain = exp(-uv.y*13.0) * .17;
        float side = exp(-min(p.x,in.size.x-p.x)*1.0) * .13;
        float lip = smoothstep(in.size.y-4.0,in.size.y-2.0,p.y);
        float line = max(0.0, 1.0-abs(in.size.y-p.y-4.7));
        color.rgb = color.rgb * (1.0 - stain - side - lip*.18) + .08*line;
        if (in.shape.z > .1) color.rgb += float3(.18,.18,.18)*exp(-uv.y*7.0);
    } else if (kind == 3) {
        // Raised black keys, with separate top surface and bevel.
        float side = min(p.x, in.size.x - p.x);
        float top = smoothstep(0.2, 1.65, side) * (1.0 - smoothstep(in.size.y-6.0,in.size.y-4.0,p.y));
        color.rgb *= .46 + .54 * top;
        color.rgb += float3(.12,.13,.15) * saturate(1.0 - abs(in.size.y-p.y-6.3)*.95) * top;
        color.rgb += .045 * saturate(1.0 - abs(side-1.6)) * top;
        if (in.shape.z > .1) color.rgb += .17 * top * exp(-uv.y*7.0);
    } else if (kind == 4) {
        if (in.at.y >= in.frame.z) discard_fragment();
        // A narrow dark outline separates adjacent notes at every zoom level.
        float edge = smoothstep(-1.25,-.25,sd);
        float inner = saturate(1.0-abs(sd+1.58)*1.25);
        float face = 1.0 - abs(uv.x*2.0 - 1.0);
        color.rgb += float3(.018) * face;
        color.rgb = mix(color.rgb,float3(1),inner*.14);
        color.rgb *= 1.0 - edge*.44;
        float press = exp(-max(0.0, in.frame.z-in.at.y)/17.0);
        color.rgb = mix(color.rgb,float3(1),press*in.shape.z*.58);
    }
    return color;
}
