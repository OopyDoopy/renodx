#include "../shared.h"
#include "../common.hlsl"

static const float3x3 CUSTOM_PRISM_INSET = {
  0.579479914f, 0.374371692f, 0.046148397f,
  0.080419268f, 0.831769730f, 0.087811001f,
  0.036042467f, 0.131647981f, 0.832309538f
};
static const float3x3 CUSTOM_PRISM_INSET_TO_XYZ = {
  0.688188637f, 0.093439513f, 0.168827776f,
  0.264387373f, 0.741796144f, -0.006183517f,
  -0.034824251f, -0.022460100f, 1.146342119f
};
static const float3x3 CUSTOM_PRISM_OUTSET = {
  1.841297735f, -0.826391411f, -0.014906333f,
  -0.172487462f, 1.300086474f, -0.127599012f,
  -0.052453185f, -0.169850960f, 1.222304163f
};

#define APPLY_METRO_SDR_TOE_ADJUSTED(T)                                                                                                                              \
  T MetroSDRToeAdjusted(T x) {                                                                                                                                       \
    T x_pos = max(x, 0.f);                                                                                                                                           \
    T num = (((8.468000411987305f * x_pos + 1.0f) * x_pos - 0.002956999931484461f) * x_pos + 0.00010040000051958486f) * x_pos;                                       \
    T den = (((8.360400199890137f * x_pos + 1.822700023651123f) * x_pos + 0.21889999508857727f) * x_pos - 0.0021170000545680523f) * x_pos + 0.00003673000173876062f; \
    return saturate(num / den);                                                                                                                                      \
  }

APPLY_METRO_SDR_TOE_ADJUSTED(float)
APPLY_METRO_SDR_TOE_ADJUSTED(float3)

#undef APPLY_METRO_SDR_TOE_ADJUSTED

#define APPLY_METRO_SDR_TOE_ADJUSTED_LINEAR(T)                      \
  T MetroSDRToeAdjustedLinear(T x) {                                \
    return renodx::color::srgb::DecodeSafe(MetroSDRToeAdjusted(x)); \
  }

APPLY_METRO_SDR_TOE_ADJUSTED_LINEAR(float)
APPLY_METRO_SDR_TOE_ADJUSTED_LINEAR(float3)

#undef APPLY_METRO_SDR_TOE_ADJUSTED_LINEAR

#define APPLY_METRO_SDR_TOE_ADJUSTED_LINEAR_EXTENDED(T)   \
  T MetroSDRToeAdjustedLinearExtended(T x) {              \
    static const float x0 = 0.1225084847f;                \
    static const float y0 = 0.1687209879f;                \
    static const float m = 1.879975882f;                  \
    T ax = abs(x);                                        \
    T y_curve = MetroSDRToeAdjustedLinear(ax);            \
    T y_line = mad(ax - x0, m, y0);                       \
    return sign(x) * lerp(y_curve, y_line, step(x0, ax)); \
  }

APPLY_METRO_SDR_TOE_ADJUSTED_LINEAR_EXTENDED(float)
APPLY_METRO_SDR_TOE_ADJUSTED_LINEAR_EXTENDED(float3)

#undef APPLY_METRO_SDR_TOE_ADJUSTED_LINEAR_EXTENDED

float3 ImprovedBloom(float3 color, float2 scene_uv, float2 screen_uv, inout float ui_blend1) {
  const bool use_energy_conserving_bloom = (CUSTOM_BLOOM_TYPE == CUSTOM_BLOOM_TYPE_ENERGY_CONSERVING);
  const float bloom_strength = CUSTOM_BLOOM_STRENGTH;
  const float lens_dirt_strength = CUSTOM_LENS_DIRT_STRENGTH;
  float _17 = scene_uv.x;
  float _18 = scene_uv.y;

  float _693 = color.x;
  float _694 = color.y;
  float _695 = color.z;

  float _698_luma = min(dot(float3(float(_693), float(_694), float(_695)), float3(0.29907227f, 0.58691406f, 0.11401367f)), 0.9999f);
  float _698 = 1.0f / (1.0f - _698_luma);
  float4 _715 = DIRT_TEX.Sample(s5, float2(_17, (((cb_misc_016.x / cb_misc_016.y) * (_18 + -0.5f)) + 0.5f)));
  float _720 = _17 - cb_misc_000.x;
  float _721 = _18 - cb_misc_000.y;
  min16float4 _722 = BLOOM_TEX.Sample(s6, float2(_720, _721));
  float _726 = cb_misc_000.y + _18;
  min16float4 _727 = BLOOM_TEX.Sample(s6, float2(_720, _726));
  float _734 = cb_misc_000.x + _17;
  min16float4 _735 = BLOOM_TEX.Sample(s6, float2(_734, _726));
  min16float4 _742 = BLOOM_TEX.Sample(s6, float2(_734, _721));
  float3 scene_linear = min(_698 * float3(_693, _694, _695), 16384.0f);
  float3 bloom_sum = float3(
      (_727.x + _722.x) + (_735.x + _742.x),
      (_727.y + _722.y) + (_735.y + _742.y),
      (_727.z + _722.z) + (_735.z + _742.z));
  float _756 = exp2(cb_misc_336.y);
  float dirt_mult = ((_715.w * 20.0f * lens_dirt_strength) * cb_instance_016.x) + 1.0f;
  float bloom_weight = (4.0f * 0.0416666679084301f) * dirt_mult * bloom_strength;
  float3 bloom_radiance = (0.25f * _756) * bloom_sum;
  float3 bloom_contrib;
  float3 combined;
  if (use_energy_conserving_bloom) {
    float blend = saturate(bloom_weight);
    bloom_contrib = bloom_radiance * blend;
    combined = lerp(scene_linear, bloom_radiance, blend);
  } else {
    bloom_contrib = bloom_radiance * bloom_weight;
    combined = scene_linear + bloom_contrib;
  }
  float _775 = cb_misc_320.x - screen_uv.x;
  float _777 = (cb_misc_000.w / cb_misc_000.z) * (cb_misc_320.y - screen_uv.y);
  float _787 = saturate((sqrt((_777 * _777) + (_775 * _775)) - (cb_misc_320.z * 0.949999988079071f)) / (cb_misc_320.z * 0.09999996423721313f));
  float _793 = ((_787 * _787) * (3.0f - (_787 * 2.0f))) * cb_misc_320.w;
  float3 scope_bloom = (0.0416666679084301f * dirt_mult) * bloom_sum;
  float3 out_color = lerp(combined, scope_bloom, _793);

  ui_blend1 = _793;
  return out_color;
}

float3 VanillaHDRTonemap(float3 untonemapped) {
  // Extra exposure
  float3 untonemapped_scaled = untonemapped * 1.4142135381698608f;

  // Custom curve, no peak target, different from SDR which is also custom
  float3 tonemapped_bt709 = (((((((((untonemapped * 3830.7001953125f) + 6801.15234375f) * untonemapped_scaled) + 1079.54736328125f) * untonemapped_scaled) + 1.1614649295806885f) * untonemapped_scaled) + -4.139374868827872e-05f) / ((((((((untonemapped * 1390.7225341796875f) + 4132.06640625f) * untonemapped_scaled) + 2881.652099609375f) * untonemapped_scaled) + 128.35911560058594f) * untonemapped_scaled) + 1.0f));
  return tonemapped_bt709;
}

float ComputeCInfinityReinhardSmoothClampScale(float3 untonemapped, float rolloff_start = 0.375f, float output_max = 1.f, float white_clip = 100.f) {
  float peak = renodx::math::Max(untonemapped);
  float mapped_peak = renodx::tonemap::prism::ApplyReinhardCInfinityShoulder(peak, output_max, rolloff_start, white_clip);
  float scale = renodx::math::DivideSafe(mapped_peak, peak, 1.f);

  return scale;
}

float3 VanillaLUTSample(float3 color) {
#if HAS_LUT
  float4 lut_sampled = LUT_TEX.Sample(s6, color.zyx);
  return max(0.f, (color - 1.f) + lut_sampled.zyx * 2.f);
#else
  return color;
#endif
}

float3 ImprovedLUTSample(float3 color, float3 mid_gray_lut_linear, float mid_gray, float lut_white_y, bool is_hdr) {
  const float black_floor = 0.0001f;
  float3 lut_srgb = VanillaLUTSample(color);
  float3 lut_linear = renodx::color::srgb::DecodeSafe(lut_srgb);
  bool use_gamma = is_hdr && (RENODX_TONE_MAP_TYPE != RENODX_TONE_MAP_TYPE_VANILLA) && (RENODX_GAMMA_CORRECTION == 1.f);
  const float gamma = 2.2f;

  if (CUSTOM_LUT_SCALING != 0.f && mid_gray > black_floor) {
    if (lut_white_y >= mid_gray) {
      float3 lut_work = use_gamma ? renodx::color::gamma::DecodeSafe(lut_srgb, gamma) : lut_linear;
      float3 lut_black_srgb = saturate(VanillaLUTSample(0.f));
      float3 lut_black_work = use_gamma ? renodx::color::gamma::DecodeSafe(lut_black_srgb, gamma)
                                        : renodx::color::srgb::DecodeSafe(lut_black_srgb);
      float3 lut_mid_work = max(mid_gray_lut_linear, 0.f);
      if (use_gamma) {
        lut_mid_work = renodx::color::correct::GammaSafe(lut_mid_work, false, gamma);
      }
      float3 safe_black = min(lut_black_work, lut_mid_work);
      float3 range = lut_mid_work - safe_black;
      float3 u = select(range > 1e-5f, saturate((lut_work - safe_black) / max(range, 1e-5f)), 1.f);
      float3 falloff = (1.f - u) * (1.f - u);
      float3 unclamped_work = max(0.f, lut_work - safe_black * falloff);
      float3 scaled_work = lerp(lut_work, unclamped_work, saturate(CUSTOM_LUT_SCALING));
      lut_linear = use_gamma ? renodx::color::correct::GammaSafe(scaled_work, true, gamma) : scaled_work;
    }
  }

  return lut_linear;
}

// Overlay textures per variant come from the OVERLAY_* defines
float3 ApplyGoggle(float3 tonemapped_srgb, float4 goggle, float tint_weight) {
  float2 xy = goggle.xy - 0.5f;
  float3 normal = float3(xy, 1.0f) * rsqrt(dot(float3(xy, 1.0f), float3(xy, 1.0f)));
  float specular = (dot(-cb_misc_272.xyz, normal) * 0.5f) + 1.0f;
  float3 tint = saturate(cb_misc_288.xyz);
  float spec_intensity = ((1.0f - goggle.w) * goggle.w) * max(specular * specular, 0.25f);
  float3 lit = (goggle.w * goggle.w) * (spec_intensity + goggle.xyz) * min(tint, dot(tint, tint_weight.xxx));
  return lit + ((1.0f - goggle.w) * tonemapped_srgb);
}

float3 ApplyGasMask(float3 tonemapped_srgb, float4 mask, float4 mask_normal) {
  float _922 = saturate(cb_instance_016.x * 40.0f);
  float _923 = _922 * mask.w;
  float _927 = saturate((cb_instance_016.y * mask_normal.w) * _922);
  float _934 = (mask_normal.x * 0.14000000059604645f) + -0.5699999928474426f;
  float _935 = (mask_normal.y * 0.14000000059604645f) + -0.5699999928474426f;
  float _937 = rsqrt(dot(float3(_934, _935, 1.0f), float3(_934, _935, 1.0f)));
  float _949 = (dot(-cb_misc_272.xyz, float3((_937 * _934), (_937 * _935), _937)) * 0.5f) + 1.0f;
  float _957 = saturate(cb_misc_288.x);
  float _976 = (saturate((_923 * 2.0f) + (_927 * (mask_normal.w - _923))) * _923) * (min(_957, (dot(float3(_957, saturate(cb_misc_288.y), saturate(cb_misc_288.z)), float3(0.5f, 0.5f, 0.5f)) * 0.30000001192092896f)) + 0.10000000149011612f);
  float _981 = ((mask.w * mask.w) * _923) * _976;
  float _983 = 1.0f - (_923 * _923);
  float _990 = _976 * ((saturate(max((_949 * _949), 0.25f)) * 0.4999999701976776f) + 0.4000000059604645f);
  float _994 = (_990 * ((((((mask_normal.z * 0.14000000059604645f) + -0.07000000029802322f) * mask_normal.w) * _927) + (_923 * mask.x)) + _981)) + (_983 * tonemapped_srgb.x);
  float _995 = (_990 * ((((((mask_normal.w * 0.14000000059604645f) + -0.07000000029802322f) * mask_normal.w) * _927) + (_923 * mask.y)) + _981)) + (_983 * tonemapped_srgb.y);
  float _996 = (_990 * ((((mask_normal.z * mask_normal.w) * _927) + (_923 * mask.z)) + _981)) + (_983 * tonemapped_srgb.z);
  return float3(_994, _995, _996);
}

// Scene UV carries refraction and distortion. Screen UV keeps the UI and overlays fixed.
float4 ProcessFinalPixel(half3 scene_color, float2 scene_uv, float2 screen_uv, float dof_amount) {
  const bool use_bt709_prism = (CUSTOM_PRISM_PRIMARIES == CUSTOM_PRISM_PRIMARIES_VANILLA);
  float3x3 prism_inset = CUSTOM_PRISM_INSET;
  float3x3 prism_outset = CUSTOM_PRISM_OUTSET;
  float3x3 prism_inset_to_xyz = CUSTOM_PRISM_INSET_TO_XYZ;
  if (use_bt709_prism) {
    prism_inset = renodx::color::IDENTITY_MAT;
    prism_outset = renodx::color::IDENTITY_MAT;
    prism_inset_to_xyz = renodx::color::BT709_TO_XYZ_MAT;
  }
  const bool is_hdr = RENODX_OUTPUT_MODE == OUTPUT_MODE_HDR;
  const bool is_vanilla = RENODX_TONE_MAP_TYPE == RENODX_TONE_MAP_TYPE_VANILLA;
  float ui_blend1 = 0.f;
  float3 untonemapped_linear = ImprovedBloom(scene_color, scene_uv, screen_uv, ui_blend1);

  static const float mid_gray = 0.1225084847f;
  static const float mid_gray_adjusted = MetroSDRToeAdjustedLinearExtended(mid_gray);
  static const float3 mid_gray_adjusted_lms = renodx::color::lms::from::BT709(mid_gray_adjusted);

  float3 calculated_peak = is_hdr
                               ? ProcessGammaCorrection(RENODX_PEAK_WHITE_NITS / RENODX_DIFFUSE_WHITE_NITS, true, 2.2f, prism_inset, prism_outset)
                               : 1.f;

  float3 tonemapped_linear = is_vanilla
                                 ? (is_hdr ? renodx::color::srgb::DecodeSafe(max(0.f, VanillaHDRTonemap(untonemapped_linear)))
                                           : MetroSDRToeAdjustedLinear(untonemapped_linear))
                                 : untonemapped_linear;
  if (!is_vanilla && use_bt709_prism) {
    tonemapped_linear = MetroSDRToeAdjustedLinearExtended(untonemapped_linear);
  } else if (!is_vanilla) {
    float3 untonemapped_linear_prism = mul(prism_inset, untonemapped_linear);
    float3 tonemapped_linear_prism = MetroSDRToeAdjustedLinearExtended(untonemapped_linear_prism);
    tonemapped_linear = mul(prism_outset, tonemapped_linear_prism);
  }

#if defined(OVERLAY_GOGGLE) || defined(OVERLAY_GOGGLE_OUTER) || defined(OVERLAY_MASK)
  // Inner goggle, outer goggle, gas mask on top.
  float3 overlay_srgb = renodx::color::srgb::EncodeSafe(tonemapped_linear);
#ifdef OVERLAY_GOGGLE
  overlay_srgb = ApplyGoggle(overlay_srgb, OVERLAY_GOGGLE.Sample(s5, screen_uv), 0.125f);
#endif
#ifdef OVERLAY_GOGGLE_OUTER
  overlay_srgb = ApplyGoggle(overlay_srgb, OVERLAY_GOGGLE_OUTER.Sample(s5, screen_uv), 0.0375f);
#endif
#ifdef OVERLAY_MASK
  overlay_srgb = ApplyGasMask(overlay_srgb, OVERLAY_MASK.Sample(s5, screen_uv), OVERLAY_MASK_NORMAL.Sample(s5, screen_uv));
#endif
  tonemapped_linear = renodx::color::srgb::DecodeSafe(overlay_srgb);
#endif

  // Keep the LUT contribution during fades, even at low user strengths.
  float lut_white_y = renodx::color::y::from::BT709(
      renodx::color::srgb::DecodeSafe(saturate(VanillaLUTSample(1.f))));
  float effective_lut_strength = max(saturate(CUSTOM_LUT_STRENGTH), 1.f - smoothstep(0.f, 0.5f, lut_white_y));
  float3 mid_gray_lut_rgb = renodx::color::srgb::DecodeSafe(
      VanillaLUTSample(renodx::color::srgb::Encode(mid_gray_adjusted)));
  float mid_gray_lut_adjusted = max(
      lerp(mid_gray_adjusted, dot(mid_gray_lut_rgb, (1.f / 3.f).xxx), effective_lut_strength),
      0.0001f);
  float3 display_mapped_bt709;
  if (!is_vanilla) {
    float3 peak_mapped = renodx::tonemap::prism::ApplyReinhardCInfinityShoulder(tonemapped_linear, calculated_peak.x, mid_gray_adjusted.xxx, 100.f);
    float3 pre_scale = renodx::math::DivideSafe(peak_mapped, tonemapped_linear, 1.f.xxx);

    float3 sanitized_tonemapped_linear =
        SanitizeGamutInputBT709(peak_mapped);
    float gamut_compression_scale =
        renodx::color::gamut::ComputeGamutCompressionScaleBT709AdaptiveD65(
            sanitized_tonemapped_linear,
            mid_gray_adjusted_lms,
            1.f);
    float3 tonemapped_linear_gamut_compressed =
        renodx::color::gamut::GamutCompressBT709AdaptiveD65(
            sanitized_tonemapped_linear,
            mid_gray_adjusted_lms,
            gamut_compression_scale);

    float scale = (calculated_peak.x > 1.f)
                      ? ComputeCInfinityReinhardSmoothClampScale(tonemapped_linear_gamut_compressed, mid_gray_adjusted, 1.f, calculated_peak.x)
                      : 1.f;
    float3 tonemapped_linear_scaled = tonemapped_linear_gamut_compressed * scale;

    float3 lut_input = renodx::color::srgb::EncodeSafe(tonemapped_linear_scaled);
    float3 lut_output = ImprovedLUTSample(lut_input, mid_gray_lut_rgb, mid_gray_adjusted, lut_white_y, is_hdr);
    lut_output = renodx::math::SafeDivision(lut_output, scale, renodx::math::FLT_MAX);
    lut_output = renodx::color::gamut::GamutDecompressBT709AdaptiveD65(
        lut_output, mid_gray_adjusted_lms, gamut_compression_scale);
    lut_output = renodx::math::DivideSafe(lut_output, pre_scale, renodx::math::FLT_MAX.xxx);
    lut_output = lerp(tonemapped_linear, lut_output, effective_lut_strength);
    const renodx::tonemap::prism::Config prism_config =
        renodx::tonemap::prism::config::CreateResolved(
            calculated_peak.x,
            mid_gray_lut_adjusted,
            mid_gray_lut_adjusted,
            prism_inset,
            prism_outset,
            prism_inset_to_xyz,
            1.5f,
            renodx::tonemap::prism::CONTRAST_FUNCTION_POW,
            RENODX_TONE_MAP_HIGHLIGHTS,
            RENODX_TONE_MAP_SHADOWS,
            RENODX_TONE_MAP_CONTRAST,
            RENODX_TONE_MAP_SATURATION,
            RENODX_TONE_MAP_HIGHLIGHT_SATURATION,
            RENODX_TONE_MAP_BLOWOUT,
            RENODX_TONE_MAP_FLARE,
            RENODX_TONE_MAP_HIGHLIGHT_CONTRAST,
            RENODX_TONE_MAP_SHADOW_CONTRAST,
            100.f,
            renodx::tonemap::prism::SHOULDER_CINFINITY_REINHARD,
            (is_hdr && !use_bt709_prism) ? renodx::tonemap::prism::GAMUT_CLIP_P3
                                         : renodx::tonemap::prism::GAMUT_CLIP_BT709);
    display_mapped_bt709 = renodx::tonemap::prism::BT709(
        lut_output * RENODX_TONE_MAP_EXPOSURE,
        prism_config);
  } else if (is_hdr) {
    float3 tonemapped_srgb = renodx::color::srgb::EncodeSafe(max(0.f, tonemapped_linear));
    float peak_srgb = max(renodx::math::Max(tonemapped_srgb), 1e-6f);
    float vanilla_scale = select(
                              abs(1.f - peak_srgb) < 0.5249999761581421f,
                              (((5.809524059295654f - (peak_srgb * 1.9047620296478271f)) * peak_srgb) - 0.42976200580596924f) * 0.25f,
                              saturate(peak_srgb))
                          / peak_srgb;
    float3 lut_output_linear = ImprovedLUTSample(tonemapped_srgb * vanilla_scale, mid_gray_lut_rgb, mid_gray_adjusted, lut_white_y, is_hdr);
    float3 lut_output = renodx::color::srgb::DecodeSafe(renodx::color::srgb::EncodeSafe(lut_output_linear) / vanilla_scale);
    display_mapped_bt709 = lerp(tonemapped_linear, lut_output, effective_lut_strength);
  } else {
    float3 lut_input = renodx::color::srgb::EncodeSafe(tonemapped_linear);
    float3 lut_output = ImprovedLUTSample(lut_input, mid_gray_lut_rgb, mid_gray_adjusted, lut_white_y, is_hdr);
    display_mapped_bt709 = lerp(tonemapped_linear, lut_output, effective_lut_strength);
  }

  if (!is_vanilla) {
    display_mapped_bt709 = ColorTempAdjustment(display_mapped_bt709);
  }
  display_mapped_bt709 = CustomPostProcessing(display_mapped_bt709, screen_uv);

  float4 ui_color_gamma = UI_TEX.SampleLevel(s6, screen_uv, 0.f);
  if (is_hdr) {
    if (!is_vanilla) {
      display_mapped_bt709 = ProcessGammaCorrection(display_mapped_bt709, false, 2.2f, prism_inset, prism_outset);
      display_mapped_bt709 *= RENODX_DIFFUSE_WHITE_NITS / RENODX_GRAPHICS_WHITE_NITS;
    }
    display_mapped_bt709 = renodx::color::bt2020::from::BT709(display_mapped_bt709);

    float3 ui_color_linear = renodx::color::srgb::DecodeSafe(ui_color_gamma.xyz);
    if (!is_vanilla && RENODX_GAMMA_CORRECTION_UI == 1.f) {
      ui_color_linear = renodx::color::correct::GammaSafe(ui_color_linear);
    }
    ui_color_gamma.xyz = renodx::color::srgb::EncodeSafe(renodx::color::bt2020::from::BT709(ui_color_linear));
  }

  float3 scene_color_gamma = renodx::color::srgb::EncodeSafe(max(0.f, display_mapped_bt709));

  // UI sampling and blending
  float _937;
#ifdef USE_LOW
  _937 = ((((ui_blend1 + 0.5f) + cb_misc_704.x) * 0.008331298828125f) + 0.008331298828125f) * (frac(sin(dot(float2((cb_misc_576.w + screen_uv.x), (cb_misc_576.w + screen_uv.y)), float2(12.989800453186035f, 78.23300170898438f))) * 43758.546875f) + -0.5f);
#else
  _937 = (((((((ui_blend1 * 2.0f) + dof_amount) * 0.5f) + 0.5f) + cb_misc_704.x) * 0.008331298828125f) + 0.008331298828125f) * (frac(sin(dot(float2((cb_misc_576.w + screen_uv.x), (cb_misc_576.w + screen_uv.y)), float2(12.989800453186035f, 78.23300170898438f))) * 43758.546875f) + -0.5f);
#endif
#if HAS_FADE
  const float fade_white = is_hdr
                               ? (is_vanilla ? 2.7f : renodx::color::srgb::EncodeSafe(RENODX_DIFFUSE_WHITE_NITS / RENODX_GRAPHICS_WHITE_NITS))
                               : 1.f;
  scene_color_gamma = lerp(scene_color_gamma, fade_white, cb_misc_272.w);
#endif
  float3 composited_color_gamma = max(6.103519990574569e-05f,
                                      max(scene_color_gamma, 0.f) * ui_color_gamma.a + ui_color_gamma.xyz);
  float3 composited_color_linear = renodx::color::srgb::DecodeSafe(composited_color_gamma);

  if (!is_hdr) {
    float3 color = saturate(composited_color_linear);
    if (RENODX_OUTPUT_MODE == OUTPUT_MODE_SDR_IN_HDR) {
      if (RENODX_SDR_OUTPUT_ENCODING != 0.f) {
        color = renodx::color::correct::GammaSafe(color, false, RENODX_SDR_OUTPUT_ENCODING == 1.f ? 2.2f : 2.4f);
      }
      color = renodx::color::bt2020::from::BT709(color);
      color *= RENODX_SDR_WHITE_NITS;
      return float4(renodx::color::pq::EncodeSafe(color, 1.f) + _937 * (1.f / 1023.f / 0.0125f), 1.f);
    }
    if (RENODX_OUTPUT_MODE == OUTPUT_MODE_SDR_LINEAR) {
      if (RENODX_SDR_OUTPUT_ENCODING != 0.f) {
        color = renodx::color::correct::GammaSafe(color, true, RENODX_SDR_OUTPUT_ENCODING == 1.f ? 2.2f : 2.4f);
      }
      color = renodx::color::srgb::DecodeSafe(saturate(renodx::color::srgb::EncodeSafe(color) + _937));
    } else if (RENODX_SDR_OUTPUT_ENCODING == 0.f) {
      color = renodx::color::srgb::EncodeSafe(color);
    } else {
      color = renodx::color::gamma::EncodeSafe(color, RENODX_SDR_OUTPUT_ENCODING == 1.f ? 2.2f : 2.4f);
    }
    if (RENODX_OUTPUT_MODE == OUTPUT_MODE_SDR_DIRECT) {
      color = saturate(color + _937);
    }
    return float4(color, 1.f);
  }

  composited_color_linear *= is_vanilla ? cb_misc_704.y : RENODX_GRAPHICS_WHITE_NITS;
  composited_color_linear = SanitizeGamutInputBT2020(composited_color_linear);
  composited_color_linear = renodx::color::gamut::GamutCompressBT2020(composited_color_linear);

  if (!is_vanilla) {
    if (CUSTOM_CLAMP_TYPE == 0) {
      composited_color_linear = min(composited_color_linear, RENODX_PEAK_WHITE_NITS);
    } else {
      float max_channel = max(max(max(composited_color_linear.r, composited_color_linear.g), composited_color_linear.b), RENODX_PEAK_WHITE_NITS);
      composited_color_linear *= renodx::math::DivideSafe(RENODX_PEAK_WHITE_NITS, max_channel, 1.f);  // Clamp UI or Videos
    }
  }

  // Game's 8-bit dither scaled to 10-bit PQ steps
  float3 pq_color = renodx::color::pq::EncodeSafe(composited_color_linear, 1.f) + _937 * (1.f / 1023.f / 0.0125f);
  // float3 pq_color = renodx::color::pq::EncodeSafe(renodx::color::bt2020::from::BT709(lut_output), 100.f);
  float4 output_color = float4(pq_color, 1.f);
  return output_color;
}
