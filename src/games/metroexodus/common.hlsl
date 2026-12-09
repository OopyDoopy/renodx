#include "./shared.h"
#include "./prism/prism.hlsl"

float3 SanitizeGamutInput(float3 color, float3x3 gamut_xyz) {
  const float3 luminance_weights = gamut_xyz[1];
  const float y = dot(color, luminance_weights);

  [branch]
  if (y >= 0.f) {
    return color;
  }

  const float3 positive = max(color, 0.f);
  const float positive_y = dot(positive, luminance_weights);
  const float scale = positive_y / (positive_y - y);

  return mad(color - positive, scale, positive);
}

float3 SanitizeGamutInputBT709(float3 color) {
  return SanitizeGamutInput(color, renodx::color::BT709_TO_XYZ_MAT);
}

float3 SanitizeGamutInputBT2020(float3 color) {
  return SanitizeGamutInput(color, renodx::color::BT2020_TO_XYZ_MAT);
}

float3 CustomPostProcessing(float3 color, float2 uv) {
  //color = ApplyRCAS(color, uv, t1, s1);
  color = renodx::effects::ApplyFilmGrain(color, uv, CUSTOM_RANDOM, CUSTOM_FILM_GRAIN_STRENGTH * 0.03f);
  return color;
}

float3 GammaCorrectionPrismPerChannel(float3 color, float3x3 inset_matrix, float3x3 outset_matrix, bool pow_to_srgb = false, float gamma = 2.2f) {
  float3 prism_color = mul(inset_matrix, color);
  float3 gamma_corrected_prism_color = renodx::color::correct::GammaSafe(prism_color, pow_to_srgb, gamma);
  return mul(outset_matrix, gamma_corrected_prism_color);
}

float3 GammaCorrectionByLuminosity(float3 color, bool pow_to_srgb = false, float gamma = 2.2f) {
  float lumin_in = renodx::color::yf::from::BT709(color);
  float lumin_out = renodx::color::correct::GammaSafe(lumin_in, pow_to_srgb, gamma);
  float3 color_out = renodx::color::correct::Luminance(color, lumin_in, lumin_out);
  return color_out;
}

float3 ProcessGammaCorrection(float3 color, bool pow_to_srgb = false, float gamma = 2.2f, float3x3 prism_inset = PRISM_DEFAULT_INSET, float3x3 prism_outset = PRISM_DEFAULT_OUTSET) {
  if (RENODX_GAMMA_CORRECTION == 1) {
    if (RENODX_TONE_MAP_TYPE == RENODX_TONE_MAP_TYPE_PRISM && CUSTOM_PRISM_PRIMARIES == CUSTOM_PRISM_PRIMARIES_RECOMMENDED) {
      return GammaCorrectionPrismPerChannel(color, prism_inset, prism_outset, pow_to_srgb, gamma);
    }
    else {
      return renodx::color::correct::GammaSafe(color, pow_to_srgb, gamma);
    }
  } 
  return color;
}


float2 DaylightChromaticityFromKelvin(float kelvin) {
  float temperature = clamp(kelvin, 4000.f, 25000.f);
  float inverse_temperature = 1.f / temperature;
  float inverse_temperature_squared = inverse_temperature * inverse_temperature;
  float inverse_temperature_cubed = inverse_temperature_squared * inverse_temperature;

  float x = temperature <= 7000.f
                ? 0.244063f + 99.11f * inverse_temperature + 2967800.f * inverse_temperature_squared - 4607000000.f * inverse_temperature_cubed
                : 0.237040f + 247.48f * inverse_temperature + 1901800.f * inverse_temperature_squared - 2006400000.f * inverse_temperature_cubed;
  float y = -3.f * x * x + 2.87f * x - 0.275f;

  return float2(x, y);
}

float3 ColorTempAdjustment(float3 color) {
  float kelvin = COLOR_TEMP_KELVIN * 100.f;
  float target_kelvin = clamp(kelvin > 0.f ? kelvin : 6500.f, 4000.f, 9300.f);
  if (abs(target_kelvin - 6500.f) < 0.5f) {
    return color;
  }

  static const float3x3 BRADFORD_LMS_TO_XYZ_MAT = renodx::math::Invert3x3(renodx::color::XYZ_D65_TO_BRADFORD_LMS_MAT);

  float3 source_white_xyz = renodx::color::xyz::from::xyY(float3(renodx::color::WHITE_POINT_D65, 1.f));
  float3 target_white_xyz = renodx::color::xyz::from::xyY(float3(DaylightChromaticityFromKelvin(target_kelvin), 1.f));

  float3 source_white_lms = mul(renodx::color::XYZ_D65_TO_BRADFORD_LMS_MAT, source_white_xyz);
  float3 target_white_lms = mul(renodx::color::XYZ_D65_TO_BRADFORD_LMS_MAT, target_white_xyz);

  float3 color_xyz = renodx::color::xyz::from::BT709(color);
  float3 color_lms = mul(renodx::color::XYZ_D65_TO_BRADFORD_LMS_MAT, color_xyz);
  float3 adapted_lms = color_lms * renodx::math::DivideSafe(target_white_lms, max(source_white_lms, float3(1e-6f, 1e-6f, 1e-6f)), float3(1.f, 1.f, 1.f));
  float3 adapted_xyz = mul(BRADFORD_LMS_TO_XYZ_MAT, adapted_lms);

  return renodx::color::bt709::from::XYZ(adapted_xyz);
}

float CInfinityTransition(float x) {
  x = saturate(x);
  if (x <= 0.f) return 0.f;
  if (x >= 1.f) return 1.f;
  return rcp(1.f + exp2((1.f - 2.f * x) / (x * (1.f - x))));
}

float CInfinityInverseTonemapRamp(float c, float start, float ramp_intensity) {
  if (c <= start) return 0.f;
  float pos = (c - start) / max(1.f - start, 1e-6f);
  float warped = pos / (1.f + pos);
  return pos * pow(2.f * CInfinityTransition(warped), rcp(max(ramp_intensity, 1e-3f)));
}

float CInfinityInverseTonemapChannel(float c, float peak_multiplier, float start, float ramp_intensity, float peak_ramp) {
  if (peak_multiplier <= 1.f || c <= start || peak_ramp <= 1e-6f) return c;
  float ramp = CInfinityInverseTonemapRamp(c, start, ramp_intensity);
  return c * (1.f + (peak_multiplier - 1.f) * (ramp / max(peak_ramp, 1e-6f)));
}

float3 ApplyVideoHDRBoostBT709(float3 source_bt709, float peak_multiplier, float gamut_expansion = 0.5f) {
  const float start = 0.1687209879f;
  const float ramp_intensity = 1.f;
  const float input_peak = 1.f;
  const float peak_ramp = CInfinityInverseTonemapRamp(input_peak, start, ramp_intensity);
  float3 boosted_bt709 = float3(
      CInfinityInverseTonemapChannel(source_bt709.r, peak_multiplier, start, ramp_intensity, peak_ramp),
      CInfinityInverseTonemapChannel(source_bt709.g, peak_multiplier, start, ramp_intensity, peak_ramp),
      CInfinityInverseTonemapChannel(source_bt709.b, peak_multiplier, start, ramp_intensity, peak_ramp));
  float source_y = renodx::color::yf::from::BT709(source_bt709);
  float boosted_y = renodx::color::yf::from::BT709(boosted_bt709);
  float3 brightness_only = source_bt709 * renodx::math::DivideSafe(boosted_y, source_y, 1.f);
  return lerp(brightness_only, boosted_bt709, saturate(gamut_expansion));
}

float4 ProcessCustomVideo(float3 ycbcr_raw, bool in_bounds, bool is_hdr_shader) {
  // YCbCrLimited leaves bars near 16/255 (~0.27 nits at 203 diffuse white), while neutral highlights reach ~242/255 (~180 nits), above the 235/255 (~167 nit) ceiling of double-limited 16-235 encoding. This points to a baked pedestal or film-grade lift. Using 255/239 instead of 255/219 lowers black to zero without clipping highlights in the 235-255 range.
  float3 video_rgb = in_bounds ? saturate((renodx::color::bt709::from::YCbCrLimited(ycbcr_raw) - (16.f / 255.f)) * (255.f / 239.f)) : 0.f;
  float3 linear_bt709 = renodx::color::gamma::DecodeSafe(video_rgb, 2.4f);
  if (is_hdr_shader) {
    const bool is_sdr_in_hdr = RENODX_OUTPUT_MODE == OUTPUT_MODE_SDR_IN_HDR;
    if (!is_sdr_in_hdr && CUSTOM_VIDEO > 1.f) {
      float peak_ratio = max(1.f, RENODX_PEAK_WHITE_NITS / RENODX_DIFFUSE_WHITE_NITS);
      if (CUSTOM_VIDEO == 2.f) {
        peak_ratio = min(2.f, peak_ratio);
      }
      linear_bt709 = ApplyVideoHDRBoostBT709(linear_bt709, peak_ratio, 0.5f);
    }
    float white_nits = is_sdr_in_hdr ? RENODX_SDR_WHITE_NITS : RENODX_DIFFUSE_WHITE_NITS;
    return float4(renodx::color::pq::EncodeSafe(renodx::color::bt2020::from::BT709(linear_bt709), white_nits), 1.f);
  }

  float3 sdr_encoded = RENODX_SDR_OUTPUT_ENCODING == 0.f
      ? renodx::color::srgb::EncodeSafe(linear_bt709)
      : renodx::color::gamma::EncodeSafe(linear_bt709, RENODX_SDR_OUTPUT_ENCODING == 1.f ? 2.2f : 2.4f);
  return float4(sdr_encoded, 1.f);
}

float4 ProcessCustomVideoUI(float3 straight_srgb, float alpha) {
  float a = saturate(alpha);
  float3 linear_color = renodx::color::srgb::DecodeSafe(saturate(straight_srgb));
  if (RENODX_GAMMA_CORRECTION_UI == 1.f && RENODX_OUTPUT_MODE == OUTPUT_MODE_HDR) {
    linear_color = renodx::color::correct::GammaSafe(linear_color);
  }
  float white_nits = (RENODX_OUTPUT_MODE == OUTPUT_MODE_SDR_IN_HDR)
      ? RENODX_SDR_WHITE_NITS
      : RENODX_GRAPHICS_WHITE_NITS;
  float3 pq_straight = renodx::color::pq::EncodeSafe(
      renodx::color::bt2020::from::BT709(linear_color), white_nits);
  return float4(pq_straight * a, a);
}
