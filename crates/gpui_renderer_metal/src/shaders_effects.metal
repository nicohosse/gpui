// Generated from crates/gpui_renderer_wgpu/src/shaders_effects.wgsl. Do not edit.
// Regenerate with `GPUI_UPDATE_EFFECT_SHADERS=1 cargo test -p gpui_renderer_wgpu effect_shaders`.

// language: metal2.1
#include <metal_stdlib>
#include <simd/simd.h>

using metal::uint;

struct GlobalParams {
    metal::float2 viewport_size;
    uint path_paint_base;
    uint path_curve_base;
    float depth_scale;
    uint quad_count;
    uint premultiplied_alpha;
    uint pad;
};
struct FullScreenVarying {
    metal::float4 position;
};
struct BlurParams {
    metal::float2 texel_size;
    metal::float2 limit;
    metal::float2 direction;
    float sigma;
    float radius;
};
struct type_9 {
    metal::float4 inner[8];
};
struct GlassParams {
    metal::float4 bounds;
    metal::float4 content_mask;
    metal::float4 backdrop;
    metal::float4 backdrop_scale;
    metal::float4 backdrop_limit;
    metal::float4 tint;
    metal::float4 rim;
    metal::float4 shadow;
    metal::float4 glow_color;
    metal::float4 glow;
    metal::float4 light;
    metal::float4 optics;
    metal::float4 surface;
    metal::float4 shading;
    metal::float4 state;
    metal::float4 motion;
    type_9 shapes;
};
struct GlassVarying {
    metal::float4 position;
};
struct MeshParams {
    metal::float4 viewport;
    metal::float4 light;
    metal::float4 material;
};
struct MeshVertex {
    metal::float4 position;
    metal::float4 normal;
    metal::float4 color;
};
struct MeshVarying {
    metal::float4 position;
    metal::float3 normal;
    metal::float4 color;
};
struct CompositeParams {
    metal::float4 bounds;
    metal::float4 content_mask;
    metal::float4 corner_radii;
};
constant metal::float3 LUMA = metal::float3(0.2126, 0.7152, 0.0722);
constant int SPECTRUM = 7;
constant float BACKDROP_DETAIL_LEVEL = 3.0;
constant metal::float2 BUSY_DETAIL = metal::float2(0.04, 0.16);
constant metal::float2 BUSY_LEVELS = metal::float2(1.0, 4.0);
constant int BUSY_TAPS = 12;
constant float BUSY_REACH = 9.0;
constant float MOST_HAZE = 0.55;

metal::float3 srgb_to_linear(
    metal::float3 srgb
) {
    metal::bool3 cutoff = srgb < metal::float3(0.04045);
    metal::float3 higher = metal::pow((metal::max(srgb, metal::float3(0.0)) + metal::float3(0.055)) / metal::float3(1.055), metal::float3(2.4));
    metal::float3 lower = srgb / metal::float3(12.92);
    return metal::select(higher, lower, cutoff);
}

metal::float3 linear_to_srgb(
    metal::float3 linear
) {
    metal::bool3 cutoff_1 = linear < metal::float3(0.0031308);
    metal::float3 higher_1 = (metal::float3(1.055) * metal::pow(metal::max(linear, metal::float3(0.0)), metal::float3(0.41666666))) - metal::float3(0.055);
    metal::float3 lower_1 = linear * metal::float3(12.92);
    return metal::select(higher_1, lower_1, cutoff_1);
}

metal::float4 to_device_position(
    metal::float2 position,
    constant GlobalParams& globals
) {
    metal::float2 _e3 = globals.viewport_size;
    metal::float2 device_position = ((position / _e3) * metal::float2(2.0, -2.0)) + metal::float2(-1.0, 1.0);
    return metal::float4(device_position, 0.0, 1.0);
}

metal::float2 unit_vertex(
    uint vertex_id_3
) {
    return metal::float2(static_cast<float>(vertex_id_3 & 1u), 0.5 * static_cast<float>(vertex_id_3 & 2u));
}

metal::float2 clipped_corner(
    metal::float2 unit,
    metal::float4 bounds,
    metal::float4 mask
) {
    metal::float2 origin = metal::max(bounds.xy, mask.xy);
    metal::float2 corner = metal::min(bounds.xy + bounds.zw, mask.xy + mask.zw);
    metal::float2 size = metal::max(corner - origin, metal::float2(0.0));
    return origin + (unit * size);
}

metal::float4 finish_color(
    metal::float3 premultiplied,
    float alpha,
    constant GlobalParams& globals
) {
    uint _e4 = globals.premultiplied_alpha;
    if (_e4 != 0u) {
        return metal::float4(premultiplied, alpha);
    }
    return metal::float4(premultiplied / metal::float3(metal::max(alpha, 0.000001)), alpha);
}

metal::uint2 naga_f2u32(metal::float2 value) {
    return static_cast<metal::uint2>(metal::clamp(value, 0.0, 4294967000.0));
}

float dither(
    metal::float2 position_1
) {
    metal::uint2 cell = naga_f2u32(position_1) & metal::uint2(3u);
    uint z = cell.x ^ cell.y;
    uint threshold = ((((z & 1u) << 3u) | ((cell.y & 1u) << 2u)) | (z & 2u)) | ((cell.y & 2u) >> 1u);
    return ((static_cast<float>(threshold) + 0.5) * 0.125) - 1.0;
}

metal::float4 sample_source(
    metal::float2 uv,
    metal::texture2d<float, metal::access::sample> t_primary,
    metal::sampler s_linear,
    constant BlurParams& blur
) {
    metal::float2 _e5 = blur.limit;
    metal::float4 _e8 = t_primary.sample(s_linear, metal::min(uv, _e5), metal::level(0.0));
    return _e8;
}

float shape_distance(
    metal::float2 position_2,
    uint index_1,
    constant GlassParams& glass
) {
    float radius_1 = {};
    float corner_distance = 0.0;
    metal::float4 rect = glass.shapes.inner[index_1 * 2u];
    metal::float4 radii = glass.shapes.inner[(index_1 * 2u) + 1u];
    metal::float2 half_size = rect.zw * 0.5;
    metal::float2 from_center = position_2 - (rect.xy + half_size);
    radius_1 = (from_center.y < 0.0) ? radii.x : radii.w;
    if (from_center.x >= 0.0) {
        radius_1 = (from_center.y < 0.0) ? radii.y : radii.z;
    }
    float room = metal::max(metal::min(half_size.x, half_size.y), 0.01);
    float _e43 = radius_1;
    radius_1 = metal::clamp(_e43, 0.01, room);
    float _e50 = glass.surface.w;
    float asked_gap = 1.0 - metal::pow(2.0, -1.0 / _e50);
    float _e57 = radius_1;
    float reach = metal::min((_e57 * 0.29289323) / asked_gap, room);
    metal::float2 corner_1 = (metal::abs(from_center) - half_size) + metal::float2(reach);
    metal::float2 outside = metal::max(corner_1, metal::float2(0.0));
    float largest = metal::max(outside.x, outside.y);
    if (largest > 0.0) {
        float _e75 = radius_1;
        float exponent = -1.0 / metal::log2(1.0 - ((0.29289323 * _e75) / reach));
        metal::float2 ratio = outside / metal::float2(largest);
        corner_distance = largest * metal::pow(metal::pow(ratio.x, exponent) + metal::pow(ratio.y, exponent), 1.0 / exponent);
    }
    float _e94 = corner_distance;
    return (_e94 + metal::min(metal::max(corner_1.x, corner_1.y), 0.0)) - reach;
}

uint naga_f2u32(float value) {
    return static_cast<uint>(metal::clamp(value, 0.0, 4294967000.0));
}

float glass_distance(
    metal::float2 position_3,
    constant GlassParams& glass
) {
    float distance = {};
    uint index_2 = 1u;
    float _e4 = glass.state.z;
    uint count = naga_f2u32(_e4);
    float merge = glass.surface.y;
    float _e11 = shape_distance(position_3, 0u, glass);
    distance = _e11;
    uint2 loop_bound = uint2(4294967295u);
    bool loop_init = true;
    while(true) {
        if (metal::all(loop_bound == uint2(0u))) { break; }
        loop_bound -= uint2(loop_bound.y == 0u, 1u);
        if (!loop_init) {
            uint _e37 = index_2;
            index_2 = _e37 + 1u;
        }
        loop_init = false;
        uint _e15 = index_2;
        if (_e15 < count) {
        } else {
            break;
        }
        {
            uint _e17 = index_2;
            float _e18 = shape_distance(position_3, _e17, glass);
            if (merge > 0.0) {
                float _e21 = distance;
                float blend = metal::max(merge - metal::abs(_e21 - _e18), 0.0) / merge;
                float _e28 = distance;
                distance = metal::min(_e28, _e18) - (((blend * blend) * merge) * 0.25);
            } else {
                float _e35 = distance;
                distance = metal::min(_e35, _e18);
            }
        }
    }
    float _e40 = distance;
    return _e40;
}

metal::float2 glass_gradient(
    metal::float2 position_4,
    constant GlassParams& glass
) {
    float _e5 = glass_distance(position_4 + metal::float2(1.0, 0.0), glass);
    float _e10 = glass_distance(position_4 - metal::float2(1.0, 0.0), glass);
    float dx = _e5 - _e10;
    float _e16 = glass_distance(position_4 + metal::float2(0.0, 1.0), glass);
    float _e21 = glass_distance(position_4 - metal::float2(0.0, 1.0), glass);
    float dy = _e16 - _e21;
    return metal::float2(dx, dy) * 0.5;
}

metal::float3 blurred_backdrop(
    metal::float2 position_5,
    metal::texture2d<float, metal::access::sample> t_primary,
    metal::sampler s_linear,
    constant GlassParams& glass
) {
    metal::float4 _e3 = glass.backdrop;
    metal::float4 _e11 = glass.backdrop_scale;
    metal::float4 _e16 = glass.backdrop_limit;
    metal::float2 uv_1 = metal::min(metal::max(position_5 - _e3.xy, metal::float2(0.0)) * _e11.xy, _e16.xy);
    metal::float4 _e22 = t_primary.sample(s_linear, uv_1, metal::level(0.0));
    return _e22.xyz;
}

metal::float3 backdrop_level(
    metal::float2 position_6,
    float level,
    metal::texture2d<float, metal::access::sample> t_secondary,
    metal::sampler s_linear,
    constant GlassParams& glass
) {
    metal::float4 _e4 = glass.backdrop;
    metal::float4 _e12 = glass.backdrop_scale;
    metal::float4 _e17 = glass.backdrop_limit;
    metal::float2 uv_2 = metal::min(metal::max(position_6 - _e4.xy, metal::float2(0.0)) * _e12.zw, _e17.zw);
    metal::float4 _e22 = t_secondary.sample(s_linear, uv_2, metal::level(level));
    return _e22.xyz;
}

metal::float3 soft_backdrop(
    metal::float2 position_7,
    float radius_2,
    metal::texture2d<float, metal::access::sample> t_secondary,
    metal::sampler s_linear,
    constant GlassParams& glass
) {
    float level_1 = metal::clamp(metal::log2(metal::max(radius_2, 1.0)), 0.0, 2.0);
    float near = radius_2 * 0.35;
    float far = radius_2 * 0.85;
    metal::float3 _e14 = backdrop_level(position_7 + metal::float2(near, far), level_1, t_secondary, s_linear, glass);
    metal::float3 _e18 = backdrop_level(position_7 + metal::float2(far, -(near)), level_1, t_secondary, s_linear, glass);
    metal::float3 _e24 = backdrop_level(position_7 + metal::float2(-(near), -(far)), level_1, t_secondary, s_linear, glass);
    metal::float3 _e29 = backdrop_level(position_7 + metal::float2(-(far), near), level_1, t_secondary, s_linear, glass);
    return 0.25 * (((_e14 + _e18) + _e24) + _e29);
}

metal::float3 seen_backdrop(
    metal::float2 position_8,
    float radius_3,
    float haze,
    metal::texture2d<float, metal::access::sample> t_primary,
    metal::texture2d<float, metal::access::sample> t_secondary,
    metal::sampler s_linear,
    constant GlassParams& glass
) {
    metal::float3 _e3 = soft_backdrop(position_8, radius_3, t_secondary, s_linear, glass);
    metal::float3 _e4 = blurred_backdrop(position_8, t_primary, s_linear, glass);
    return metal::mix(_e3, _e4, haze);
}

float erf_approx(
    float x
) {
    float s = metal::sign(x);
    float a = metal::abs(x);
    float t = 1.0 + ((0.278393 + ((0.230389 + ((0.000972 + (0.078108 * a)) * a)) * a)) * a);
    float t2_ = t * t;
    return s - (s / (t2_ * t2_));
}

float busyness(
    metal::float2 position_9,
    metal::texture2d<float, metal::access::sample> t_secondary,
    metal::sampler s_linear,
    constant GlassParams& glass
) {
    float detail = 0.0;
    float total_1 = 0.0;
    int tap_1 = 0;
    float _e4 = glass.optics.x;
    float reach_1 = metal::max(_e4 * 2.0, BUSY_REACH);
    float _e12 = glass.optics.x;
    float fine_level = metal::clamp(metal::log2(metal::max(_e12, 1.0) * 0.25), 1.0, 2.0);
    uint2 loop_bound_1 = uint2(4294967295u);
    bool loop_init_1 = true;
    while(true) {
        if (metal::all(loop_bound_1 == uint2(0u))) { break; }
        loop_bound_1 -= uint2(loop_bound_1.y == 0u, 1u);
        if (!loop_init_1) {
            int _e63 = tap_1;
            tap_1 = as_type<int>(as_type<uint>(_e63) + as_type<uint>(1));
        }
        loop_init_1 = false;
        int _e27 = tap_1;
        if (_e27 < BUSY_TAPS) {
        } else {
            break;
        }
        {
            int _e30 = tap_1;
            float angle = static_cast<float>(_e30) * 2.3999631;
            int _e34 = tap_1;
            float share = (static_cast<float>(_e34) + 0.5) / 12.0;
            float weight = 1.0 - share;
            metal::float2 at = position_9 + ((reach_1 * metal::sqrt(share)) * metal::float2(metal::cos(angle), metal::sin(angle)));
            metal::float3 _e49 = backdrop_level(at, fine_level, t_secondary, s_linear, glass);
            metal::float3 _e51 = linear_to_srgb(metal::saturate(_e49));
            metal::float3 _e53 = backdrop_level(at, 4.0, t_secondary, s_linear, glass);
            metal::float3 _e55 = linear_to_srgb(metal::saturate(_e53));
            float _e56 = detail;
            detail = _e56 + (weight * metal::length(_e51 - _e55));
            float _e61 = total_1;
            total_1 = _e61 + weight;
        }
    }
    float _e68 = detail;
    float _e69 = total_1;
    return metal::smoothstep(0.04, 0.16, _e68 / _e69);
}

float adaptive_shadow(
    metal::float2 position_10,
    metal::texture2d<float, metal::access::sample> t_secondary,
    metal::sampler s_linear,
    constant GlassParams& glass
) {
    metal::float3 _e2 = backdrop_level(position_10, 4.0, t_secondary, s_linear, glass);
    float brightness = metal::dot(_e2, LUMA);
    float adapted = 0.65 + (0.8 * (1.0 - brightness));
    float _e14 = glass.shading.w;
    return metal::mix(1.0, adapted, _e14);
}

float legible_alpha(
    metal::float3 backdrop,
    metal::float3 tint,
    float alpha_1,
    float bound
) {
    bool local_2 = {};
    bool local_3 = {};
    bool local_4 = {};
    bool local_5 = {};
    if (bound == 0.0) {
        return alpha_1;
    }
    float under = metal::dot(backdrop, LUMA);
    float over = metal::dot(tint, LUMA);
    float limit = metal::abs(bound);
    float seen = metal::mix(under, over, alpha_1);
    if (bound > 0.0) {
        local_2 = seen > limit;
    } else {
        local_2 = false;
    }
    bool _e18 = local_2;
    if (_e18) {
        local_3 = under > over;
    } else {
        local_3 = false;
    }
    bool _e23 = local_3;
    if (_e23) {
        return metal::clamp((under - limit) / (under - over), alpha_1, 1.0);
    }
    if (bound < 0.0) {
        local_4 = seen < limit;
    } else {
        local_4 = false;
    }
    bool _e35 = local_4;
    if (_e35) {
        local_5 = over > under;
    } else {
        local_5 = false;
    }
    bool _e40 = local_5;
    if (_e40) {
        return metal::clamp((limit - under) / (over - under), alpha_1, 1.0);
    }
    return alpha_1;
}

struct vs_full_screenInput {
};
struct vs_full_screenOutput {
    metal::float4 position [[position]];
};
vertex vs_full_screenOutput vs_full_screen(
  uint vertex_id [[vertex_id]]
) {
    FullScreenVarying out = {};
    metal::float2 corner_2 = metal::float2(static_cast<float>((vertex_id << 1u) & 2u), static_cast<float>(vertex_id & 2u));
    out.position = metal::float4((corner_2 * metal::float2(2.0, -2.0)) + metal::float2(-1.0, 1.0), 0.0, 1.0);
    FullScreenVarying _e23 = out;
    const auto _tmp = _e23;
    return vs_full_screenOutput { _tmp.position };
}

metal::int2 naga_f2i32(metal::float2 value) {
    return static_cast<metal::int2>(metal::clamp(value, -2147483600.0, 2147483500.0));
}


struct fs_blitInput {
};
struct fs_blitOutput {
    metal::float4 member_1 [[color(0)]];
};
fragment fs_blitOutput fs_blit(
  metal::float4 position_11 [[position]]
, metal::texture2d<float, metal::access::sample> t_primary [[texture(0)]]
) {
    const FullScreenVarying input = { position_11 };
    metal::float4 _e6 = t_primary.read(metal::uint2(naga_f2i32(input.position.xy)), 0);
    return fs_blitOutput { _e6 };
}


struct fs_captureInput {
};
struct fs_captureOutput {
    metal::float4 member_2 [[color(0)]];
};
fragment fs_captureOutput fs_capture(
  metal::float4 position_12 [[position]]
, metal::texture2d<float, metal::access::sample> t_primary [[texture(0)]]
) {
    const FullScreenVarying input_1 = { position_12 };
    metal::float4 color = t_primary.read(metal::uint2(naga_f2i32(input_1.position.xy)), 0);
    metal::float3 _e8 = srgb_to_linear(color.xyz);
    return fs_captureOutput { metal::float4(_e8, color.w) };
}


struct fs_downsampleInput {
};
struct fs_downsampleOutput {
    metal::float4 member_3 [[color(0)]];
};
fragment fs_downsampleOutput fs_downsample(
  metal::float4 position_13 [[position]]
, metal::texture2d<float, metal::access::sample> t_primary [[texture(0)]]
, metal::sampler s_linear [[sampler(0)]]
, constant BlurParams& blur [[buffer(11)]]
) {
    const FullScreenVarying input_2 = { position_13 };
    metal::float2 _e7 = blur.texel_size;
    metal::float2 center = (input_2.position.xy * 2.0) * _e7;
    metal::float2 _e11 = blur.texel_size;
    metal::float2 offset = 0.75 * _e11;
    metal::float4 _e20 = sample_source(center + metal::float2(-(offset.x), -(offset.y)), t_primary, s_linear, blur);
    metal::float4 _e26 = sample_source(center + metal::float2(offset.x, -(offset.y)), t_primary, s_linear, blur);
    metal::float4 _e33 = sample_source(center + metal::float2(-(offset.x), offset.y), t_primary, s_linear, blur);
    metal::float4 _e39 = sample_source(center + metal::float2(offset.x, offset.y), t_primary, s_linear, blur);
    return fs_downsampleOutput { 0.25 * (((_e20 + _e26) + _e33) + _e39) };
}

int naga_f2i32(float value) {
    return static_cast<int>(metal::clamp(value, -2147483600.0, 2147483500.0));
}


struct fs_blurInput {
};
struct fs_blurOutput {
    metal::float4 member_4 [[color(0)]];
};
fragment fs_blurOutput fs_blur(
  metal::float4 position_14 [[position]]
, metal::texture2d<float, metal::access::sample> t_primary [[texture(0)]]
, metal::sampler s_linear [[sampler(0)]]
, constant BlurParams& blur [[buffer(11)]]
) {
    const FullScreenVarying input_3 = { position_14 };
    bool local = {};
    metal::float4 sum = {};
    float weights = 1.0;
    int tap = 1;
    metal::float2 _e5 = blur.texel_size;
    metal::float2 center_1 = input_3.position.xy * _e5;
    metal::float2 _e9 = blur.direction;
    metal::float2 _e12 = blur.texel_size;
    metal::float2 step = _e9 * _e12;
    float _e16 = blur.radius;
    int radius_4 = naga_f2i32(_e16);
    if (!((radius_4 <= 0))) {
        float _e25 = blur.sigma;
        local = _e25 <= 0.0;
    } else {
        local = true;
    }
    bool _e29 = local;
    if (_e29) {
        metal::float4 _e30 = sample_source(center_1, t_primary, s_linear, blur);
        return fs_blurOutput { _e30 };
    }
    float _e33 = blur.sigma;
    float _e36 = blur.sigma;
    float falloff = -0.5 / (_e33 * _e36);
    metal::float4 _e40 = sample_source(center_1, t_primary, s_linear, blur);
    sum = _e40;
    uint2 loop_bound_2 = uint2(4294967295u);
    bool loop_init_2 = true;
    while(true) {
        if (metal::all(loop_bound_2 == uint2(0u))) { break; }
        loop_bound_2 -= uint2(loop_bound_2.y == 0u, 1u);
        if (!loop_init_2) {
            int _e67 = tap;
            tap = as_type<int>(as_type<uint>(_e67) + as_type<uint>(1));
        }
        loop_init_2 = false;
        int _e46 = tap;
        if (_e46 <= radius_4) {
        } else {
            break;
        }
        {
            int _e48 = tap;
            float distance_1 = static_cast<float>(_e48);
            float weight_1 = metal::exp((distance_1 * distance_1) * falloff);
            metal::float4 _e53 = sum;
            metal::float4 _e56 = sample_source(center_1 + (step * distance_1), t_primary, s_linear, blur);
            metal::float4 _e59 = sample_source(center_1 - (step * distance_1), t_primary, s_linear, blur);
            sum = _e53 + (weight_1 * (_e56 + _e59));
            float _e63 = weights;
            weights = _e63 + (2.0 * weight_1);
        }
    }
    metal::float4 _e70 = sum;
    float _e71 = weights;
    return fs_blurOutput { _e70 / metal::float4(_e71) };
}


struct vs_glassInput {
};
struct vs_glassOutput {
    metal::float4 position [[position]];
};
vertex vs_glassOutput vs_glass(
  uint vertex_id_1 [[vertex_id]]
, constant GlobalParams& globals [[buffer(10)]]
, constant GlassParams& glass [[buffer(11)]]
) {
    GlassVarying out_1 = {};
    metal::float2 _e3 = unit_vertex(vertex_id_1);
    metal::float4 _e6 = glass.bounds;
    metal::float4 _e9 = glass.content_mask;
    metal::float2 _e10 = clipped_corner(_e3, _e6, _e9);
    metal::float4 _e11 = to_device_position(_e10, globals);
    out_1.position = _e11;
    GlassVarying _e12 = out_1;
    const auto _tmp_1 = _e12;
    return vs_glassOutput { _tmp_1.position };
}


struct fs_glassInput {
};
struct fs_glassOutput {
    metal::float4 member_6 [[color(0)]];
};
fragment fs_glassOutput fs_glass(
  metal::float4 position_15 [[position]]
, constant GlobalParams& globals [[buffer(10)]]
, metal::texture2d<float, metal::access::sample> t_primary [[texture(0)]]
, metal::texture2d<float, metal::access::sample> t_secondary [[texture(1)]]
, metal::sampler s_linear [[sampler(0)]]
, constant GlassParams& glass [[buffer(11)]]
) {
    const GlassVarying input_4 = { position_15 };
    float shadow_alpha = 0.0;
    bool local_1 = {};
    metal::float3 body = metal::float3(0.0);
    metal::float3 total = metal::float3(0.0);
    int index = 0;
    metal::float2 position_16 = input_4.position.xy;
    float materialize = glass.state.x;
    metal::float2 _e7 = glass_gradient(position_16, glass);
    float steepness = metal::length(_e7);
    float _e9 = glass_distance(position_16, glass);
    float distance_2 = _e9 / metal::max(steepness, 0.5);
    metal::float2 normal_1 = (steepness > 0.0001) ? (_e7 / metal::float2(metal::max(steepness, 0.0001))) : metal::float2(0.0);
    float coverage = metal::saturate(0.5 - distance_2);
    float _e30 = glass.shadow.w;
    if (_e30 > 0.0) {
        local_1 = coverage < 1.0;
    } else {
        local_1 = false;
    }
    bool _e38 = local_1;
    if (_e38) {
        metal::float4 _e41 = glass.shading;
        float _e44 = glass_distance(position_16 - _e41.yz, glass);
        float _e48 = glass.shading.x;
        float _e52 = erf_approx(_e44 / (_e48 * 1.4142135));
        float falloff_1 = 0.5 - (0.5 * _e52);
        float _e60 = glass.shadow.w;
        float _e62 = adaptive_shadow(position_16, t_secondary, s_linear, glass);
        shadow_alpha = ((_e60 * falloff_1) * _e62) * materialize;
    }
    metal::float4 _e67 = glass.shadow;
    float _e69 = shadow_alpha;
    metal::float3 shadow = _e67.xyz * _e69;
    if (coverage <= 0.0) {
        float _e73 = shadow_alpha;
        metal::float4 _e74 = finish_color(shadow, _e73, globals);
        return fs_glassOutput { _e74 };
    }
    float _e79 = glass.optics.z;
    float depth = metal::saturate(-(distance_2) / _e79);
    float rim_side = 1.0 - depth;
    float upright = metal::sqrt(metal::max(1.0 - (rim_side * rim_side), 0.0));
    float bend = 1.0 - upright;
    metal::float4 _e94 = glass.glow;
    metal::float2 from_touch = position_16 - _e94.xy;
    float _e100 = glass.glow.z;
    float moved_reach = metal::max(_e100, 1.0) * 1.5;
    float moved = metal::exp(-(metal::dot(from_touch, from_touch)) / (moved_reach * moved_reach));
    metal::float4 _e112 = glass.motion;
    float _e118 = glass.optics.w;
    metal::float2 displacement = (((_e112.xy * moved) - (normal_1 * _e118)) * bend) * materialize;
    float _e123 = busyness(position_16, t_secondary, s_linear, glass);
    float _e129 = glass.glow.w;
    float haze_1 = metal::mix(1.0, MOST_HAZE * _e123, _e129) * (1.0 - ((0.8 * rim_side) * rim_side));
    float _e141 = glass.optics.x;
    float softness = metal::min(_e141 * 0.25, 3.0) * metal::mix(1.0, 0.3, rim_side);
    float dispersion = glass.surface.x;
    if ((metal::length(displacement) * metal::abs(dispersion)) < 0.25) {
        metal::float3 _e163 = seen_backdrop(position_16 + displacement, softness, haze_1, t_primary, t_secondary, s_linear, glass);
        body = _e163;
    } else {
        uint2 loop_bound_3 = uint2(4294967295u);
        bool loop_init_3 = true;
        while(true) {
            if (metal::all(loop_bound_3 == uint2(0u))) { break; }
            loop_bound_3 -= uint2(loop_bound_3.y == 0u, 1u);
            if (!loop_init_3) {
                int _e207 = index;
                index = as_type<int>(as_type<uint>(_e207) + as_type<uint>(1));
            }
            loop_init_3 = false;
            int _e169 = index;
            if (_e169 < SPECTRUM) {
            } else {
                break;
            }
            {
                int _e172 = index;
                float wave = ((static_cast<float>(_e172) / 6.0) * 2.0) - 1.0;
                metal::float3 weight_2 = metal::max(metal::float3(1.0) - (metal::abs(metal::float3(wave) - metal::float3(-0.7, 0.0, 0.7)) / metal::float3(0.7)), metal::float3(0.0));
                metal::float3 _e196 = body;
                metal::float3 _e202 = seen_backdrop(position_16 + (displacement * (1.0 + (dispersion * wave))), softness, haze_1, t_primary, t_secondary, s_linear, glass);
                body = _e196 + (weight_2 * _e202);
                metal::float3 _e205 = total;
                total = _e205 + weight_2;
            }
        }
        metal::float3 _e210 = body;
        metal::float3 _e211 = total;
        body = _e210 / _e211;
    }
    float flat = 1.0 - _e123;
    if (materialize < 1.0) {
        metal::float3 _e218 = backdrop_level(position_16, 0.0, t_secondary, s_linear, glass);
        metal::float3 _e219 = body;
        body = metal::mix(_e218, _e219, materialize);
    }
    metal::float3 _e221 = body;
    float backdrop_luma = metal::dot(_e221, LUMA);
    metal::float3 _e225 = body;
    float _e229 = glass.optics.y;
    body = metal::max(metal::mix(metal::float3(backdrop_luma), _e225, metal::mix(1.0, _e229, materialize)), metal::float3(0.0));
    metal::float4 _e238 = glass.tint;
    metal::float3 _e240 = srgb_to_linear(_e238.xyz);
    float tint_luma = metal::max(metal::dot(_e240, LUMA), 0.0001);
    float _e248 = glass.state.y;
    float _e252 = glass.shading.w;
    float tone = metal::mix(tint_luma, backdrop_luma, _e248 * _e252);
    metal::float3 toned_tint = metal::min(_e240 * (tone / tint_luma), metal::float3(1.0));
    metal::float3 _e261 = backdrop_level(position_16, BACKDROP_DETAIL_LEVEL, t_secondary, s_linear, glass);
    float _e265 = glass.tint.w;
    float _e269 = glass.motion.z;
    float _e275 = glass.state.w;
    float _e276 = legible_alpha(_e261, toned_tint, metal::max(_e265, _e269 * flat), _e275);
    metal::float3 _e277 = body;
    body = metal::mix(_e277, toned_tint, _e276 * materialize);
    metal::float4 _e282 = glass.light;
    float facing = metal::dot(normal_1, _e282.xy);
    float toward = metal::saturate(facing);
    float away = metal::saturate(-(facing));
    float _e291 = glass.rim.w;
    float _e295 = glass.motion.w;
    float rim_strength = (_e291 * (1.0 + (_e295 * flat))) * materialize;
    float _e304 = glass.light.w;
    float shade = (_e304 * materialize) * ((0.6 * bend) + (((0.4 * rim_side) * rim_side) * away));
    metal::float3 _e314 = body;
    body = _e314 * (1.0 - shade);
    float across = (toward * toward) + ((0.8 * away) * away);
    float fresnel = metal::pow(bend, 3.0);
    float thickness = glass.surface.z;
    float line = metal::saturate(1.0 - ((-(distance_2) - 0.5) / metal::max(thickness, 0.5))) * metal::saturate(thickness);
    float _e348 = glass.light.z;
    float highlight = (line * (0.22 + (0.78 * across))) + (((_e348 * fresnel) * across) * 0.35);
    float _e357 = glass.optics.z;
    metal::float3 _e362 = blurred_backdrop(position_16 + ((normal_1 * _e357) * 0.5), t_primary, s_linear, glass);
    metal::float3 _e363 = body;
    body = _e363 + (((_e362 * line) * (0.25 + (0.5 * across))) * materialize);
    metal::float3 _e372 = body;
    metal::float4 _e375 = glass.rim;
    metal::float3 _e377 = srgb_to_linear(_e375.xyz);
    body = _e372 + ((_e377 * highlight) * rim_strength);
    float _e384 = glass.glow_color.w;
    if (_e384 > 0.0) {
        metal::float4 _e389 = glass.glow;
        metal::float2 offset_1 = position_16 - _e389.xy;
        float _e395 = glass.glow.z;
        float spread = metal::max(_e395, 1.0);
        float falloff_2 = metal::exp((-2.5 * metal::dot(offset_1, offset_1)) / (spread * spread));
        float away_from_touch = metal::saturate(metal::dot(normal_1, offset_1 / metal::float2(metal::max(metal::length(offset_1), 0.001))));
        float edge = (rim_side * rim_side) * (0.35 + (0.65 * away_from_touch));
        float _e420 = glass.glow_color.w;
        float glow = ((_e420 * materialize) * falloff_2) * (0.25 + (1.5 * edge));
        metal::float3 _e428 = body;
        metal::float4 _e431 = glass.glow_color;
        metal::float3 _e433 = srgb_to_linear(_e431.xyz);
        body = _e428 + (_e433 * glow);
    }
    metal::float3 _e436 = body;
    metal::float3 _e438 = linear_to_srgb(metal::saturate(_e436));
    float _e439 = dither(position_16);
    metal::float3 color_1 = metal::saturate(_e438 + metal::float3(_e439 / 510.0));
    float _e445 = shadow_alpha;
    float alpha_2 = coverage + (_e445 * (1.0 - coverage));
    metal::float4 _e455 = finish_color((color_1 * coverage) + (shadow * (1.0 - coverage)), alpha_2, globals);
    return fs_glassOutput { _e455 };
}


struct vs_meshInput {
    metal::float4 position_11 [[attribute(0)]];
    metal::float4 normal_1 [[attribute(1)]];
    metal::float4 color [[attribute(2)]];
};
struct vs_meshOutput {
    metal::float4 position [[position]];
    metal::float3 normal [[user(loc0), center_perspective]];
    metal::float4 color [[user(loc1), center_perspective]];
};
vertex vs_meshOutput vs_mesh(
  vs_meshInput varyings_7 [[stage_in]]
, constant MeshParams& mesh [[buffer(11)]]
) {
    const MeshVertex vertex_ = { varyings_7.position_11, varyings_7.normal_1, varyings_7.color };
    MeshVarying out_2 = {};
    float _e6 = mesh.viewport.z;
    metal::float2 device_ = vertex_.position.xy * _e6;
    metal::float4 _e12 = mesh.viewport;
    out_2.position = metal::float4(((device_ / _e12.xy) * metal::float2(2.0, -2.0)) + metal::float2(-1.0, 1.0), vertex_.position.z, 1.0);
    out_2.normal = vertex_.normal.xyz;
    out_2.color = vertex_.color;
    MeshVarying _e32 = out_2;
    const auto _tmp_2 = _e32;
    return vs_meshOutput { _tmp_2.position, _tmp_2.normal, _tmp_2.color };
}


struct fs_meshInput {
    metal::float3 normal_1 [[user(loc0), center_perspective]];
    metal::float4 color [[user(loc1), center_perspective]];
};
struct fs_meshOutput {
    metal::float4 member_8 [[color(0)]];
};
fragment fs_meshOutput fs_mesh(
  fs_meshInput varyings_8 [[stage_in]]
, metal::float4 position_17 [[position]]
, constant MeshParams& mesh [[buffer(11)]]
) {
    const MeshVarying input_5 = { position_17, varyings_8.normal_1, varyings_8.color };
    metal::float3 normal = {};
    normal = metal::normalize(input_5.normal);
    float _e5 = normal.z;
    if (_e5 < 0.0) {
        metal::float3 _e8 = normal;
        normal = -(_e8);
    }
    metal::float4 _e12 = mesh.light;
    metal::float3 light = _e12.xyz;
    metal::float3 view = metal::float3(0.0, 0.0, 1.0);
    metal::float3 _e20 = srgb_to_linear(input_5.color.xyz);
    metal::float3 _e21 = normal;
    float _e28 = mesh.material.x;
    float diffuse = metal::max(metal::dot(_e21, light), 0.0) * _e28;
    metal::float3 half_vector = metal::normalize(light + view);
    metal::float3 _e32 = normal;
    float _e39 = mesh.material.z;
    float _e44 = mesh.material.y;
    float specular = metal::pow(metal::max(metal::dot(_e32, half_vector), 0.0), _e39) * _e44;
    metal::float3 _e46 = normal;
    float _e57 = mesh.material.w;
    float rim = metal::pow(1.0 - metal::max(metal::dot(_e46, view), 0.0), 3.0) * _e57;
    float _e62 = mesh.light.w;
    metal::float3 color_2 = (_e20 * (_e62 + diffuse)) + metal::float3(specular + rim);
    metal::float3 _e69 = linear_to_srgb(metal::saturate(color_2));
    return fs_meshOutput { metal::float4(_e69, input_5.color.w) };
}


struct vs_mesh_compositeInput {
};
struct vs_mesh_compositeOutput {
    metal::float4 position [[position]];
};
vertex vs_mesh_compositeOutput vs_mesh_composite(
  uint vertex_id_2 [[vertex_id]]
, constant GlobalParams& globals [[buffer(10)]]
, constant CompositeParams& composite [[buffer(11)]]
) {
    FullScreenVarying out_3 = {};
    metal::float2 _e3 = unit_vertex(vertex_id_2);
    metal::float4 _e6 = composite.bounds;
    metal::float4 _e9 = composite.content_mask;
    metal::float2 _e10 = clipped_corner(_e3, _e6, _e9);
    metal::float4 _e11 = to_device_position(_e10, globals);
    out_3.position = _e11;
    FullScreenVarying _e12 = out_3;
    const auto _tmp_3 = _e12;
    return vs_mesh_compositeOutput { _tmp_3.position };
}


struct fs_mesh_compositeInput {
};
struct fs_mesh_compositeOutput {
    metal::float4 member_10 [[color(0)]];
};
fragment fs_mesh_compositeOutput fs_mesh_composite(
  metal::float4 position_18 [[position]]
, constant GlobalParams& globals [[buffer(10)]]
, metal::texture2d<float, metal::access::sample> t_primary [[texture(0)]]
, metal::sampler s_linear [[sampler(0)]]
, constant CompositeParams& composite [[buffer(11)]]
) {
    const FullScreenVarying input_6 = { position_18 };
    float radius = {};
    metal::float2 position_19 = input_6.position.xy;
    metal::float4 _e5 = composite.bounds;
    metal::float2 local_6 = position_19 - _e5.xy;
    metal::float2 uv_3 = local_6 / static_cast<metal::float2>(metal::uint2(t_primary.get_width(0), t_primary.get_height(0)));
    metal::float4 color_3 = t_primary.sample(s_linear, uv_3, metal::level(0.0));
    metal::float4 _e19 = composite.bounds;
    metal::float2 half_size_1 = _e19.zw * 0.5;
    metal::float2 from_center_1 = local_6 - half_size_1;
    metal::float4 radii_1 = composite.corner_radii;
    radius = (from_center_1.y < 0.0) ? radii_1.x : radii_1.w;
    if (from_center_1.x >= 0.0) {
        radius = (from_center_1.y < 0.0) ? radii_1.y : radii_1.z;
    }
    float _e45 = radius;
    metal::float2 corner_3 = (metal::abs(from_center_1) - half_size_1) + metal::float2(_e45);
    float _e58 = radius;
    float distance_3 = (metal::length(metal::max(corner_3, metal::float2(0.0))) + metal::min(metal::max(corner_3.x, corner_3.y), 0.0)) - _e58;
    float clip = metal::saturate(0.5 - distance_3);
    metal::float4 _e67 = finish_color(color_3.xyz * clip, color_3.w * clip, globals);
    return fs_mesh_compositeOutput { _e67 };
}
