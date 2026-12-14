// Needle HDR composite. See generate-tonemap.mjs for the two feature layouts.
#include "./curves.hlsli"
#include "./scaling.hlsli"

// Prism CIE 1931 xy formation, BT.709 reference, D65 (0.3127, 0.3290).
static const float3x3 PRISM_INSET = {
  0.867543565f, 0.121725161f, 0.010731281f,
  0.036333326f, 0.900352695f, 0.063313977f,
  0.017961372f, 0.064719802f, 0.917318811f
};

static const float3x3 PRISM_INSET_TO_XYZ = {
  0.458324583f, 0.323041452f, 0.169089893f,
  0.212626350f, 0.763885721f, 0.023487929f,
  -0.001533722f, 0.058397184f, 1.032194306f
};

static const float3x3 PRISM_OUTSET = {
  1.159292753f, -0.156534887f, -0.002757875f,
  -0.045411797f, 1.122345615f, -0.076933818f,
  -0.019495344f, -0.076120105f, 1.095615466f
};

#ifndef TM_VARIANT
#define TM_VARIANT 0
#endif

#define BLOOM (TM_VARIANT & 1)
#if TM_VARIANT < 192
#define CHROMATIC (TM_VARIANT & 2)
#define VIGNETTE (TM_VARIANT & 4)
#define HLS_GRADE (TM_VARIANT & 8)
#define BLUR (TM_VARIANT & 16)
#define GODRAY 0
#if TM_VARIANT < 96
#define LUT_COUNT (TM_VARIANT / 32)
#else
#define LUT_COUNT ((TM_VARIANT - 96) / 32)
#endif
#define CONTRAST_GRADE (TM_VARIANT >= 96)
#else
#define CHROMATIC 0
#define VIGNETTE 0
#define HLS_GRADE (TM_VARIANT & 2)
#define BLUR 0
#define GODRAY (TM_VARIANT & 4)
#if TM_VARIANT < 216
#define LUT_COUNT ((TM_VARIANT - 192) / 8)
#elif TM_VARIANT < 240
#define LUT_COUNT ((TM_VARIANT - 216) / 8)
#elif TM_VARIANT < 264
#define LUT_COUNT ((TM_VARIANT - 240) / 8)
#else
#define LUT_COUNT ((TM_VARIANT - 264) / 8)
#endif
#define CONTRAST_GRADE ((TM_VARIANT >= 216 && TM_VARIANT < 240) || TM_VARIANT >= 264)
#endif

cbuffer cbWorld : register(b0) {
  float4 u_contrast_factor[3] : packoffset(c386);
  float4 u_hls_offset : packoffset(c389);
  float4 u_hls_rgb : packoffset(c390);
  float4 u_hls_colorize : packoffset(c391);
  float4 u_color_grading_factor : packoffset(c392);
};
cbuffer Filter : register(b1) {
  float4 u_vf_param[9] : packoffset(c0);
};
cbuffer cbDynamicFactor : register(b10) {
  float4 u_tonemap_param[3] : packoffset(c0);
  float4 u_chromatic_param[3] : packoffset(c3);
};

// SRVs pack the scene effects first, whereas samplers pack the LUTs first.
Texture2D<float4> scene : register(t0);
SamplerState scene_sampler : register(s0);
#if BLUR || GODRAY
Texture2D<float4> effect : register(t1);
#if LUT_COUNT == 2
SamplerState effect_sampler : register(s3);
#elif LUT_COUNT == 1
SamplerState effect_sampler : register(s2);
#else
SamplerState effect_sampler : register(s1);
#endif
#define EFFECT_COUNT 1
#else
#define EFFECT_COUNT 0
#endif
#if BLOOM
#if EFFECT_COUNT
Texture2D<float4> bloom : register(t2);
#else
Texture2D<float4> bloom : register(t1);
#endif
#if LUT_COUNT + EFFECT_COUNT == 3
SamplerState bloom_sampler : register(s4);
#elif LUT_COUNT + EFFECT_COUNT == 2
SamplerState bloom_sampler : register(s3);
#elif LUT_COUNT + EFFECT_COUNT == 1
SamplerState bloom_sampler : register(s2);
#else
SamplerState bloom_sampler : register(s1);
#endif
#endif
#if LUT_COUNT
#if EFFECT_COUNT + BLOOM == 2
Texture2D<float4> grading[LUT_COUNT] : register(t3);
#elif EFFECT_COUNT + BLOOM == 1
Texture2D<float4> grading[LUT_COUNT] : register(t2);
#else
Texture2D<float4> grading[LUT_COUNT] : register(t1);
#endif
SamplerState grading_sampler[LUT_COUNT] : register(s1);
#endif

float3 HlsToRGB(float hue, float lightness, float saturation) {
  float radius = min(lightness, 1.f - lightness) * saturation;
  float3 wheel = abs(frac(hue / 360.f + float3(0.f, 2.f / 3.f, 1.f / 3.f)) * 6.f - 3.f);
  return lightness - radius + 2.f * radius * saturate(wheel - 1.f);
}

float4 main(float4 position : SV_Position, float3 uv_exposure : TEXCOORD0) : SV_Target0 {
  float2 uv = uv_exposure.xy;
#if CHROMATIC
  float2 center_uv = uv * u_chromatic_param[2].zw;
  float2 radial = 2.f * (center_uv - u_chromatic_param[1].zw);
  radial *= pow(dot(radial, radial), u_chromatic_param[0].w);
  float4 hdr = 1.f;
  [unroll] for (int channel = 0; channel < 3; ++channel) {
    float2 offset = u_chromatic_param[1].xy * (u_chromatic_param[0][channel] * radial) * CUSTOM_CHROMATIC_ABERRATION;
    hdr[channel] = scene.Sample(scene_sampler, (center_uv + offset) * u_chromatic_param[2].xy)[channel];
  }
#else
  float4 hdr = scene.Sample(scene_sampler, uv);
#endif
#if BLUR
  float4 blurred = effect.Sample(effect_sampler, uv);
  hdr.rgb = lerp(hdr.rgb, blurred.rgb, blurred.a * CUSTOM_SCENE_BLUR_STRENGTH);
#elif GODRAY
  hdr.rgb += effect.Sample(effect_sampler, uv).rgb * CUSTOM_SUN_SHAFTS;
#endif
#if BLOOM
  float3 glow = bloom.Sample(bloom_sampler, uv).rgb;
#if TM_VARIANT < 192
  glow = max(0.f, glow);
#endif
  hdr.rgb += glow * CUSTOM_BLOOM;
#endif

  float3 exposed = max(0.f, hdr.rgb) * uv_exposure.z;
  const bool upgraded = RENODX_TONE_MAP_TYPE != 0.f;
  const bool vanilla_plus = upgraded && CUSTOM_TONE_MAP_MODE == 1.f;
  const bool output_hdr = RENODX_SWAP_CHAIN_OUTPUT_PRESET != 0.f;
  renodx::tonemap::prism::Config config = renodx::tonemap::prism::config::CreateResolved(
      output_hdr ? RENODX_PEAK_WHITE_NITS / RENODX_DIFFUSE_WHITE_NITS : 1.f,
      0.18f, 0.18f, PRISM_INSET, PRISM_OUTSET, PRISM_INSET_TO_XYZ);
  config.gamut_compression_mode = output_hdr ? renodx::tonemap::prism::GAMUT_CLIP_P3
                                            : renodx::tonemap::prism::GAMUT_CLIP_BT709;
  if (vanilla_plus) {
    config.inset_matrix = renodx::color::IDENTITY_MAT;
    config.outset_matrix = renodx::color::IDENTITY_MAT;
    config.y_weights = renodx::color::BT709_TO_XYZ_MAT[1];
    config.shoulder_mode = renodx::tonemap::prism::SHOUDER_CINFINITY_ROLLOFF;
    config.cinfinite_rolloff_compression_strength = 1.1f;
  }
  if (upgraded) {
    config.contrast_function = CUSTOM_TONE_MAP_MODE == 2.f
                                   ? renodx::tonemap::prism::CONTRAST_FUNCTION_POW
                                   : renodx::tonemap::prism::CONTRAST_FUNCTION_ANCHORED;
    config.highlight_intensity = RENODX_TONE_MAP_HIGHLIGHTS;
    config.shadow_brightness = RENODX_TONE_MAP_SHADOWS;
    config.contrast = RENODX_TONE_MAP_CONTRAST;
    config.deep_shadow = RENODX_TONE_MAP_FLARE;
    exposed *= RENODX_TONE_MAP_EXPOSURE;
    if (CUSTOM_TONE_MAP_MODE == 0.f) {
      // Retuned baseline: Exposure 1.30, Contrast 70, Deep Shadow 15.
      exposed *= 1.3f;
      config.contrast *= 1.4f;
      config.deep_shadow += 0.015f;
    }
    config.saturation = RENODX_TONE_MAP_SATURATION;
    config.highlight_saturation = RENODX_TONE_MAP_HIGHLIGHT_SATURATION;
    config.blowout = RENODX_TONE_MAP_BLOWOUT;
    config.highlight_definition = RENODX_TONE_MAP_HIGHLIGHT_CONTRAST;
    config.shadow_softness = RENODX_TONE_MAP_SHADOW_CONTRAST;
  }
  float4 p = u_tonemap_param[1];
  float shape = u_tonemap_param[2].x;
#if TM_VARIANT < 192
  uint mode = (uint)u_tonemap_param[2].y;
#elif TM_VARIANT < 240
  const uint mode = 3;
#else
  const uint mode = 1;
#endif
  // Retuned and Custom keep the exposed scene and Prism's 0.18 anchor.
  const bool use_game_curve = !upgraded || vanilla_plus;
  float4 x = float4(vanilla_plus ? mul(config.inset_matrix, exposed) : exposed, 0.18f);
  float4 mapped = x;
  if (use_game_curve && mode == 1) {
    float white = renodx::tonemap::ApplyCurve(p.x, shape, p.w, p.z, p.y, 0.01f, 0.3f);
    mapped.rgb = renodx::tonemap::ApplyCurve(x.rgb, shape, p.w, p.z, p.y, 0.01f, 0.3f) / white;
    if (vanilla_plus) {
      mapped.w = renodx::tonemap::ApplyCurve(x.w, shape, p.w, p.z, p.y, 0.01f, 0.3f) / white;
      Uncharted2::ExtendedConfig curve = Uncharted2::CreateUncharted2ExtendedConfig(
          shape, p.w, p.z, p.y, 0.01f, 0.3f, rcp(white));
      mapped = renodx::math::Select(x >= curve.pivot, curve.value + curve.slope * (x - curve.pivot), mapped);
    }
  } else if (use_game_curve && mode == 3) {
    // Uchimura: p = peak, slope, toe pivot, linear section fraction.
    float4 toe_weight = 1.f - smoothstep(0.f, p.z, x);
    float4 toe = exp2(log2(min(x / p.z, 1.f)) * shape) * p.z;
    float4 mid = p.z + p.y * (x - p.z);
    mapped = toe_weight * toe + (1.f - toe_weight) * mid;
    // Vanilla+ continues the midtone line until the post-grading shoulder.
    if (!upgraded) {
      float span = (p.x - p.z) * p.w / p.y;
      float shoulder_start = p.z + span;
      float remaining = p.x - (p.z + p.y * span);
      float3 shoulder = p.x - remaining * exp((-p.y / remaining) * (x.rgb - shoulder_start));
      mapped.rgb = renodx::math::Select(x.rgb >= shoulder_start, shoulder, mapped.rgb);
    }
  }
  float3 color = mapped.rgb;
  if (vanilla_plus && (mode == 1 || mode == 3)) {
    color = mul(config.outset_matrix, mapped.rgb);
    config.anchor_in = config.anchor_out = max(mapped.w, 1e-5f).xxx;
  } else if (upgraded) {
    color = exposed;
  }
  const bool srgb_curve = mode == 1 || mode == 3;
#if CONTRAST_GRADE || LUT_COUNT || HLS_GRADE || VIGNETTE
  const bool use_game_transfer = true;
  // Compress chroma towards the brightest channel. That channel is invariant
  // under the lerp, so the inverse can use the *graded* maximum, even for
  // negative BT.709 components after the Prism outset.
  float gamut_scale = 1.f;
  float peak_scale = 1.f;
  if (upgraded) {
    float maximum = renodx::math::Max(color);
    gamut_scale = renodx::color::correct::ComputeGamutCompressionScale(color, maximum);
    color = lerp(maximum.xxx, color, gamut_scale);
    float bounded = renodx::tonemap::prism::ApplyReinhardCInfinityShoulder(
        maximum, 1.f, config.anchor_in.x, config.tone_map_white_clip);
    peak_scale = renodx::math::DivideSafe(bounded, maximum, 1.f);
    color *= peak_scale;
  }
#else
  // Without a bounded post effect, keep the extended signal linear.
  const bool use_game_transfer = !upgraded;
#endif
  if (use_game_transfer && srgb_curve) {
    float3 nonlinear = 1.055f * pow(saturate(color), 1.f / 2.4f) - 0.055f;
    [unroll] for (int i = 0; i < 3; ++i) {
      color[i] = color[i] < 0.0031308f ? 12.92f * color[i] : nonlinear[i];
    }
  }
#if CONTRAST_GRADE
  float3 before_contrast = color;
  float4 bounds = u_contrast_factor[1];
  float3 low = max(0.f, bounds.x - color);
  float3 high = max(bounds.z, color);
  color = (u_contrast_factor[2].x * high + u_contrast_factor[2].y) / (bounds.w + high)
          + u_contrast_factor[0].z * clamp(color, bounds.x, bounds.z)
          + (u_contrast_factor[0].x * low / (bounds.y + low) + u_contrast_factor[0].y);
  if (upgraded && CUSTOM_SCENE_CONTRAST_STRENGTH != 1.f) {
    color = lerp(before_contrast, color, CUSTOM_SCENE_CONTRAST_STRENGTH);
  }
#endif
  if (use_game_transfer && mode == 0) color = pow(abs(color), 1.f / 2.2f);

#if LUT_COUNT
  // The last blue cell uses slices 14 and 15 even at exactly 1.0.
  float3 coord = saturate(color);
  float slice = floor(14.9999f * coord.b);
  float blend = saturate(15.f * coord.b - slice);
  float2 lut_uv = (coord.rg * 15.f + float2(slice * 16.f, 0.f) + 0.5f) / float2(256.f, 16.f);
  float3 grades[LUT_COUNT];
  [unroll] for (int i = 0; i < LUT_COUNT; ++i) {
    grades[i] = lerp(grading[i].SampleLevel(grading_sampler[i], lut_uv, 0).rgb,
                     grading[i].SampleLevel(grading_sampler[i], lut_uv + float2(1.f / 16.f, 0.f), 0).rgb, blend);
  }
#if LUT_COUNT == 2
  grades[0] = lerp(grades[0], grades[1], u_color_grading_factor.x);
#endif
  float strength = saturate(u_color_grading_factor.y) * (upgraded ? CUSTOM_LUT_STRENGTH : 1.f);
  color = lerp(color, grades[0], strength);
#endif
#if HLS_GRADE
  float3 before_hls = color;
  float hi = max(color.r, max(color.g, color.b));
  float lo = min(color.r, min(color.g, color.b));
  float range = hi - lo;
  float hue = lo == color.r ? 180.f + 60.f * (color.b - color.g) / range
              : lo == color.g ? 300.f + 60.f * (color.r - color.b) / range
                              : 60.f + 60.f * (color.g - color.r) / range;
  float lightness = saturate(0.5f * (hi + lo));
  float saturation = saturate(range / (lightness <= 0.5f ? hi + lo : 2.f - (hi + lo)));
  hue = min(360.f, max(0.f, hue)) + u_hls_offset.x;
  lightness = saturate(lightness + u_hls_offset.y);
  color = saturate(HlsToRGB(hue, lightness, saturate(saturation + u_hls_offset.z)) + u_hls_rgb.rgb);
  float luma = dot(color, float3(0.2126f, 0.7152f, 0.0722f));
  float3 tint = HlsToRGB(u_hls_colorize.x, lightness, saturate(0.5f + u_hls_offset.z));
  float3 overlay = luma >= 0.5f ? 1.f - 2.f * (1.f - luma) * (1.f - tint) : 2.f * luma * tint;
  color = lerp(color, overlay, u_hls_colorize.w);
  if (upgraded && CUSTOM_SCENE_HLS_STRENGTH != 1.f) {
    color = lerp(before_hls, color, CUSTOM_SCENE_HLS_STRENGTH);
  }
#endif
#if VIGNETTE
  float2 point_uv = uv * u_vf_param[8].zw;
  float distance_factor = 0.f;
  switch ((int)round(u_vf_param[5].w)) {
    case 0: {
      float2 d = point_uv - u_vf_param[1].xy;
      d.x *= u_vf_param[3].w;
      float2 rotated = float2(dot(d, u_vf_param[3].zy), dot(d, float2(-u_vf_param[3].y, u_vf_param[3].z)));
      rotated *= 2.f * u_vf_param[1].zw;
      distance_factor = dot(rotated, rotated);
      break;
    }
    case 1: {
      float2 axis = u_vf_param[6].xy;
      float2 direction = float2(dot(axis, u_vf_param[7].yx), dot(axis, float2(-u_vf_param[7].x, u_vf_param[7].y)));
      distance_factor = 1.f - dot(point_uv - u_vf_param[6].zw, normalize(direction));
      break;
    }
  }
  float edge = 1.f + u_vf_param[2].x;
  float weight = smoothstep(min(1.f, edge), max(1.f, edge), u_vf_param[2].y * distance_factor);
  color = lerp(color, u_vf_param[0].rgb, weight * u_vf_param[0].a * CUSTOM_VIGNETTE_STRENGTH);
#endif
#if CONTRAST_GRADE || LUT_COUNT || HLS_GRADE || VIGNETTE
  if (upgraded) {
    if (srgb_curve) {
      color = renodx::color::srgb::DecodeSafe(color);
    } else if (mode == 0) {
      color = renodx::color::gamma::DecodeSafe(color, 2.2f);
    }
    color /= peak_scale;
    float graded_maximum = renodx::math::Max(color);
    color = lerp(graded_maximum.xxx, color, renodx::math::DivideSafe(1.f, gamut_scale, 1.f));
  }
#endif
  if (upgraded) {
    if (vanilla_plus && mode == 3) {
      // Vanilla+ uses identity formation matrices and clip-only gamut handling.
      // Grade around mapped midgray, but start the shoulder at Uchimura's output knee.
      float highlight_rolloff = renodx::tonemap::prism::ComputePrismYHighlightRolloff(color, config);
      color = renodx::tonemap::prism::ApplyGradingOnly(color, config);
      float knee = p.z + (p.x - p.z) * p.w;
      color = renodx::tonemap::prism::ApplyAnchoredCInfinityShoulder(
          color, config.tone_map_peak, knee.xxx, config.cinfinite_rolloff_compression_strength, config.tone_map_white_clip);
      color = renodx::tonemap::prism::ApplyChromaGrading(color, highlight_rolloff, config);
      color = renodx::tonemap::prism::BT709ToCompressionTarget(color, config.gamut_compression_mode);
      color = renodx::tonemap::prism::CompressionTargetToBT709(
          clamp(color, 0.f, max(config.tone_map_peak, 1e-6f)), config.gamut_compression_mode);
      color = renodx::math::ZeroNaN(color);
    } else {
      color = renodx::tonemap::prism::BT709(color, config);
    }
    color = IntermediateScaling(color);
  }
  [branch]
  if (CUSTOM_SHOW_TONE_MAP_MODE != 0.f && all(position.xy >= 16.f) && all(position.xy < float2(448.f, 56.f))) {
    renodx::canvas::Context canvas = renodx::canvas::CreateContext(
        position.xy, float2(24.f, 24.f), float2(16.f, 24.f), saturate(color) * 0.2f, 1.f);
    renodx::canvas::DrawText(canvas, 'T', 'M', ' ');
    renodx::canvas::DrawInteger(canvas, int(mode));
    if (mode == 1) {
      renodx::canvas::DrawText(canvas, ' ', 'H', 'a', 'b', 'l', 'e');
    } else if (mode == 3) {
      renodx::canvas::DrawText(canvas, ' ', 'U', 'c', 'h', 'i', 'm', 'u', 'r', 'a');
    } else if (mode == 0) {
      renodx::canvas::DrawText(canvas, ' ', 'G', 'a', 'm', 'm', 'a', ' ', '2', '.', '2');
    } else {
      renodx::canvas::DrawText(canvas, ' ', 'B', 'y', 'p', 'a', 's', 's');
    }
#if TM_VARIANT < 192
    renodx::canvas::DrawText(canvas, ' ', '(', 'r', 'u', 'n', 't', 'i', 'm', 'e', ')');
#else
    renodx::canvas::DrawText(canvas, ' ', '(', 'f', 'i', 'x', 'e', 'd', ')');
#endif
    color = renodx::canvas::GetOutput(canvas).rgb;
  }
  return float4(color, hdr.a);
}