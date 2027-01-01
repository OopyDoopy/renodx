#include "../../shared.h"
#include "../../prism.hlsl"

float3 CustomPostProcessing(float3 color, float2 uv) {
  return renodx::effects::ApplyFilmGrain(
      color,
      uv,
      CUSTOM_RANDOM,
      CUSTOM_FILM_GRAIN_STRENGTH * 0.03f);
}

float3 EncodePrismSDR(float3 color) {
  if (RENODX_SDR_ENCODING == 0.f) {
    return renodx::color::srgb::EncodeSafe(color);
  }
  if (RENODX_SDR_ENCODING == 1.f) {
    return renodx::color::gamma::EncodeSafe(color, 2.2f);
  }
  return renodx::color::gamma::EncodeSafe(color, 2.4f);
}

float3 DecodePrismSDR(float3 color) {
  if (RENODX_SDR_ENCODING == 0.f) {
    return renodx::color::srgb::DecodeSafe(color);
  }
  if (RENODX_SDR_ENCODING == 1.f) {
    return renodx::color::gamma::DecodeSafe(color, 2.2f);
  }
  return renodx::color::gamma::DecodeSafe(color, 2.4f);
}

float3 SanitizeGamutInput(float3 color, float3x3 gamut_xyz) {
  const float3 luminance_weights = gamut_xyz[1];
  const float luminance = dot(color, luminance_weights);

  [branch]
  if (luminance >= 0.f) {
    return color;
  }

  const float3 positive = max(color, 0.f);
  const float positive_luminance = dot(positive, luminance_weights);
  const float scale = positive_luminance / (positive_luminance - luminance);
  return mad(color - positive, scale, positive);
}

float3 SanitizeGamutInputBT709(float3 color) {
  return SanitizeGamutInput(color, renodx::color::BT709_TO_XYZ_MAT);
}

float3 SanitizeGamutInputBT2020(float3 color) {
  return SanitizeGamutInput(color, renodx::color::BT2020_TO_XYZ_MAT);
}

// Applies the LUT floor correction in the shader's native AP1-linear space.
// lut_mid must be sampled from the LUT chain using the saturated lut_black.
float3 ApplySceneGradeLUT(
    float3 input_color,
    float3 graded_color,
    float3 lut_black,
    float3 lut_mid) {
  lut_black = saturate(lut_black);
  lut_mid = saturate(lut_mid);

  if (SCENE_GRADE_LUT_SCALING > 0.f) {
    const float lut_black_floor = renodx::math::Select(
        SCENE_GRADE_LUT_SCALING_TARGET != 0.f,
        renodx::math::Max(lut_black),
        renodx::math::Min(lut_black));

    if (lut_black_floor > 0.0001f) {
      const float mid_y = max(0.f, renodx::color::yf::from::AP1(lut_mid));
      const float neutral_y = max(0.f, renodx::color::yf::from::AP1(input_color));
      const float shadow_t = renodx::math::Select(
          mid_y > 0.f,
          saturate((mid_y - neutral_y) / mid_y),
          0.f);
      const float3 floor_remove = lut_black_floor * shadow_t;
      const float3 unclamped = max(0.f, graded_color - floor_remove);

      graded_color = lerp(
          graded_color,
          unclamped,
          saturate(SCENE_GRADE_LUT_SCALING));
    }
  }

  return lerp(
      input_color,
      graded_color,
      saturate(SCENE_GRADE_LUT_STRENGTH));
}

// White balance via Kang 2002 Planckian locus and Bradford chromatic adaptation.
float3 ApplyColorTemperatureTint(float3 color_bt709, float temp_k, float tint) {
  if (temp_k == 6500.f && tint == 0.f) return color_bt709;

  float T = clamp(temp_k, 2500.f, 15000.f);
  float inv_T = 1.f / T;
  float inv_T2 = inv_T * inv_T;
  float inv_T3 = inv_T2 * inv_T;

  float x = (T <= 4000.f)
                ? (-0.2661239e9f * inv_T3 - 0.2343589e6f * inv_T2 + 0.8776956e3f * inv_T + 0.179910f)
                : (-3.0258469e9f * inv_T3 + 2.1070379e6f * inv_T2 + 0.2226347e3f * inv_T + 0.240390f);
  float x2 = x * x;
  float x3 = x2 * x;
  float y = (T <= 4000.f)
                ? (-0.9549476f * x3 - 1.37418593f * x2 + 2.09137015f * x - 0.16748867f)
                : (3.0817580f * x3 - 5.87338670f * x2 + 3.75112997f * x - 0.37001483f);

  const float2 xy_ref = float2(0.313524f, 0.323664f);
  float2 xy_target = float2(x, max(y - tint * 0.0008f, 1e-4f));

  float3 xyz_ref = float3(xy_ref.x / xy_ref.y, 1.f, (1.f - xy_ref.x - xy_ref.y) / xy_ref.y);
  float3 xyz_target = float3(xy_target.x / xy_target.y, 1.f, (1.f - xy_target.x - xy_target.y) / xy_target.y);

  const float3x3 M_bradford = float3x3(
      0.8951f, 0.2664f, -0.1614f,
      -0.7502f, 1.7135f, 0.0367f,
      0.0389f, -0.0685f, 1.0296f);
  const float3x3 M_bradford_inv = renodx::math::Invert3x3(M_bradford);

  float3 lms_ref = mul(M_bradford, xyz_ref);
  float3 lms_target = mul(M_bradford, xyz_target);
  float3 gain = lms_target / max(lms_ref, float3(1e-6f, 1e-6f, 1e-6f));

  float3 xyz_in = renodx::color::xyz::from::BT709(color_bt709);
  float3 lms_out = mul(M_bradford, xyz_in) * gain;
  float3 xyz_out = mul(M_bradford_inv, lms_out);
  return renodx::color::bt709::from::XYZ(xyz_out);
}

renodx::tonemap::prism::Config CreatePrismToneMapConfig(
    float peak_value,
    int output_gamut_mode,
    float3x3 inset_low,
    float3x3 inset_mid,
    float3x3 inset_high) {
  const bool recommended_curve = RENODX_TONE_MAP_CURVE == 0.f;
  float prism_highlight_intensity = RENODX_TONE_MAP_HIGHLIGHT_INTENSITY;
  float prism_shadow_brightness = RENODX_TONE_MAP_SHADOW_BRIGHTNESS;
  float prism_saturation = RENODX_TONE_MAP_SATURATION;
  float prism_highlight_saturation = RENODX_TONE_MAP_HIGHLIGHT_SATURATION;
  float prism_attenuation = RENODX_TONE_MAP_ATTENUATION;
  float prism_deep_shadow = RENODX_TONE_MAP_DEEP_SHADOW;
  float prism_mid_gray_in = RENODX_TONE_MAP_MID_GRAY_IN;
  float prism_mid_gray_out = RENODX_TONE_MAP_MID_GRAY_OUT;
  float prism_contrast = RENODX_TONE_MAP_CONTRAST;
  float prism_highlight_definition = RENODX_TONE_MAP_HIGHLIGHT_DEFINITION;
  float prism_shadow_softness = RENODX_TONE_MAP_SHADOW_SOFTNESS;

  if (recommended_curve) {
    prism_contrast = 1.2f * RENODX_TONE_MAP_CONTRAST;
    prism_shadow_brightness = 0.6f * RENODX_TONE_MAP_SHADOW_BRIGHTNESS;
    prism_shadow_softness = 0.6f * RENODX_TONE_MAP_SHADOW_SOFTNESS;
    prism_deep_shadow = 0.004f + RENODX_TONE_MAP_DEEP_SHADOW;
    prism_mid_gray_in = 0.18f;
    prism_mid_gray_out = 0.15f;
  }

  const float safe_peak = max(peak_value, 0.0002f);
  const float safe_anchor_out = min(prism_mid_gray_out, safe_peak - 0.0001f);

  return renodx::tonemap::prism::config::CreateResolved(
      safe_peak,
      prism_mid_gray_in.xxx,
      safe_anchor_out.xxx,
      inset_low,
      inset_mid,
      inset_high,
      1.5f,
      renodx::tonemap::prism::CONTRAST_FUNCTION_POW,
      prism_highlight_intensity,
      prism_shadow_brightness,
      prism_contrast,
      prism_saturation,
      prism_highlight_saturation,
      prism_attenuation,
      prism_deep_shadow,
      prism_highlight_definition,
      prism_shadow_softness,
      100.f,
      renodx::tonemap::prism::SHOUDER_CINFINITY_ROLLOFF,
      output_gamut_mode,
      true,
      renodx::tonemap::prism::INPUT_GAMUT_BT709);
}

float3 ApplyPrismToneMap(
    float3 untonemapped_bt709,
    float peak_value,
    int output_gamut_mode) {
  float prism_exposure = RENODX_TONE_MAP_EXPOSURE;
  if (RENODX_TONE_MAP_CURVE == 0.f) {
    prism_exposure = 0.4f * RENODX_TONE_MAP_EXPOSURE;
  }

  const renodx::tonemap::prism::Config prism_config =
      CreatePrismToneMapConfig(
          peak_value,
          output_gamut_mode,
          PRISM_DEFAULT_INSET_LOW,
          PRISM_DEFAULT_INSET_MID,
          PRISM_DEFAULT_INSET_HIGH);

  return renodx::tonemap::prism::BT709(
      untonemapped_bt709 * prism_exposure,
      prism_config);
}

float3 GenerateOptimizedPrismHDR(float3 source_ap1) {
  float3 output_color = ApplyPrismToneMap(
      renodx::color::bt709::from::AP1(source_ap1),
      RENODX_PEAK_WHITE_NITS / RENODX_DIFFUSE_WHITE_NITS,
      renodx::tonemap::prism::GAMUT_TARGET_P3);
  output_color = renodx::color::bt2020::from::BT709(output_color);
  output_color = renodx::color::gamut::GamutCompressBT2020(
      SanitizeGamutInputBT2020(output_color));
  return renodx::color::pq::EncodeSafe(
      output_color,
      RENODX_DIFFUSE_WHITE_NITS);
}

float3 GenerateOptimizedPrismSDR(float3 source_ap1) {
  float3 output_color = ApplyPrismToneMap(
      renodx::color::bt709::from::AP1(source_ap1),
      1.f,
      renodx::tonemap::prism::GAMUT_TARGET_BT709);
  output_color = renodx::color::gamut::GamutCompressBT709(
      SanitizeGamutInputBT709(output_color));
  return EncodePrismSDR(output_color);
}

float3 ApplyVanillaPlusToneMap(
    float3 source_ap1,
    float peak_value) {
  renodx::tonemap::prism::Config prism_config =
      CreatePrismToneMapConfig(
          peak_value,
          renodx::tonemap::prism::GAMUT_TARGET_OFF,
          renodx::color::IDENTITY_MAT,
          renodx::color::IDENTITY_MAT,
          renodx::color::IDENTITY_MAT);
  // Override Y weights for AP1 since IDENTITY_MAT bypasses BT.709 conversion.
  prism_config.y_weights = renodx::color::AP1_TO_XYZ_MAT[1];

  float exposure = RENODX_TONE_MAP_EXPOSURE;
  if (RENODX_TONE_MAP_CURVE == 0.f) {
    exposure *= 0.4f;
  }

  const float3 exposed_ap1 = source_ap1 * exposure;
  const float3 rrt_ap1 = renodx::tonemap::aces::RRT(
      mul(renodx::color::AP1_TO_AP0_MAT, exposed_ap1));
  return renodx::tonemap::prism::Apply(rrt_ap1, prism_config);
}

float3 GenerateOptimizedVanillaPlusHDR(float3 source_ap1) {
  float3 output_color = renodx::color::bt709::from::AP1(
      ApplyVanillaPlusToneMap(
          source_ap1,
          RENODX_PEAK_WHITE_NITS / RENODX_DIFFUSE_WHITE_NITS));
  output_color = renodx::color::bt2020::from::BT709(output_color);
  output_color = renodx::color::gamut::GamutCompressBT2020(
      SanitizeGamutInputBT2020(output_color));
  return renodx::color::pq::EncodeSafe(
      output_color,
      RENODX_DIFFUSE_WHITE_NITS);
}

float3 GenerateOptimizedVanillaPlusSDR(float3 source_ap1) {
  float3 output_color = renodx::color::bt709::from::AP1(
      ApplyVanillaPlusToneMap(source_ap1, 1.f));
  output_color = renodx::color::gamut::GamutCompressBT709(
      SanitizeGamutInputBT709(output_color));
  return EncodePrismSDR(output_color);
}

void CustomVignette(inout float vignette) {
  vignette = lerp(1.f, vignette, CUSTOM_VIGNETTE);
}

float3 UpgradeToneMapMaxChannel(
    float3 color_untonemapped,
    float3 color_tonemapped,
    float3 color_tonemapped_graded,
    float post_process_strength = 1.f,
    float auto_correction = 1.f) {
  float ratio = 1.f;

  const float max_untonemapped = renodx::math::Max(color_untonemapped);
  const float max_tonemapped = renodx::math::Max(color_tonemapped);
  const float max_tonemapped_graded = renodx::math::Max(color_tonemapped_graded);

  if (max_untonemapped < max_tonemapped) {
    // If subtracting (user contrast or paperwhite), scale down instead.
    ratio = max_untonemapped / max_tonemapped;
  } else {
    float max_delta = max_untonemapped - max_tonemapped;
    max_delta = max(0, max_delta);  // Cleans up NaN.
    const float max_new = max_tonemapped_graded + max_delta;

    const bool max_valid = max_tonemapped_graded > 0;  // Ignore black and NaN.
    ratio = max_valid ? (max_new / max_tonemapped_graded) : 0;
  }
  const float auto_correct_ratio = lerp(1.f, ratio, saturate(max_untonemapped));
  ratio = lerp(ratio, auto_correct_ratio, auto_correction);

  const float3 color_scaled = color_tonemapped_graded * ratio;
  return lerp(color_untonemapped, color_scaled, post_process_strength);
}
