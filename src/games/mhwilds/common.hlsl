#include "./shared.h"
#include "./prism/prism.hlsl"

float3 AP1toAP0(float3 color) {
  float _387 = mad(color.b, 0.1638689935207367f, mad(color.g, 0.1406790018081665f, (color.r * 0.6954519748687744f)));
  float _390 = mad(color.b, 0.0955343022942543f, mad(color.g, 0.8596709966659546f, (color.r * 0.04479460045695305f)));
  float _393 = mad(color.b, 1.0015000104904175f, mad(color.g, 0.004025210160762072f, (color.r * -0.00552588002756238f)));
  return float3(_387, _390, _393);
}

float3 EncodeSDR(float3 color) {
  if (RENODX_SDR_ENCODING == 0.f) {
    return renodx::color::srgb::EncodeSafe(color);
  }
  if (RENODX_SDR_ENCODING == 1.f) {
    return renodx::color::gamma::EncodeSafe(color, 2.2f);
  }
  return renodx::color::gamma::EncodeSafe(color, 2.4f);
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

float3x3 InvertMatrix(float3x3 matrix) {
  const float determinant = dot(
      matrix[0],
      cross(matrix[1], matrix[2]));
  const float determinant_rcp = rcp(
      abs(determinant) > renodx::math::FLT_MIN ? determinant : 1.f);

  return transpose(float3x3(
      cross(matrix[1], matrix[2]) * determinant_rcp,
      cross(matrix[2], matrix[0]) * determinant_rcp,
      cross(matrix[0], matrix[1]) * determinant_rcp));
}

float3 ApplyPrismToneMap(float3 untonemapped_bt709, float peak_value, int gamut_compression_mode) {
  float3x3 inset_matrix = PRISM_DEFAULT_INSET;
  float3x3 outset_matrix = PRISM_DEFAULT_OUTSET;
  float3x3 inset_to_xyz = PRISM_DEFAULT_INSET_TO_XYZ;
  if (PRISM_MATRIX_SOURCE == 1.f) {
    inset_matrix = float3x3(
        0.635588825f, 0.330627859f, 0.033783328f,
        0.109389909f, 0.758677542f, 0.131932527f,
        0.045342881f, 0.145099327f, 0.809557796f);
    outset_matrix = InvertMatrix(inset_matrix);
    inset_to_xyz = mul(renodx::color::BT709_TO_XYZ_MAT, outset_matrix);
  } else if (PRISM_MATRIX_SOURCE == 2.f) {
    inset_matrix = float3x3(
        0.553955563f, 0.371146062f, 0.074898378f,
        0.128478408f, 0.739991872f, 0.131529718f,
        0.063226231f, 0.162339867f, 0.774433889f);
    outset_matrix = float3x3(
        2.044584098f, -1.020098065f, -0.024486042f,
        -0.337903840f, 1.572255510f, -0.234351670f,
        -0.096090942f, -0.246299648f, 1.342390607f);
    inset_to_xyz = float3x3(
        0.704995980f, 0.097082537f, 0.148377410f,
        0.186163060f, 0.889734316f, -0.075897376f,
        -0.092090419f, -0.066430416f, 1.247578602f);
  }
  const bool recommended_curve = RENODX_TONE_MAP_CURVE == 0.f;
  const renodx::tonemap::prism::Config prism_config =
      renodx::tonemap::prism::config::CreateResolved(
          peak_value,
          recommended_curve ? 0.18f : RENODX_TONE_MAP_MID_GRAY_IN,
          recommended_curve ? 0.18f : RENODX_TONE_MAP_MID_GRAY_OUT,
          inset_matrix,
          outset_matrix,
          inset_to_xyz,
          1.5f,
          renodx::tonemap::prism::CONTRAST_FUNCTION_POW,
          RENODX_TONE_MAP_HIGHLIGHTS,
          RENODX_TONE_MAP_SHADOWS,
          (recommended_curve ? 1.16f : 1.f) * RENODX_TONE_MAP_CONTRAST,
          RENODX_TONE_MAP_SATURATION,
          RENODX_TONE_MAP_HIGHLIGHT_SATURATION,
          RENODX_TONE_MAP_BLOWOUT,
          (recommended_curve ? 0.004f : 0.f) + RENODX_TONE_MAP_FLARE,
          RENODX_TONE_MAP_HIGHLIGHT_CONTRAST,
          RENODX_TONE_MAP_SHADOW_CONTRAST,
          100.f,
          renodx::tonemap::prism::SHOULDER_CINFINITY_REINHARD,
          gamut_compression_mode);
  return renodx::tonemap::prism::BT709(
      untonemapped_bt709 * RENODX_TONE_MAP_EXPOSURE * (recommended_curve ? 0.32f : 1.f),
      prism_config);
}
float ComputeReinhardSmoothClampScale(float3 untonemapped, float rolloff_start = 0.375f, float output_max = 1.f, float white_clip = 100.f) {
  if (RENODX_TONE_MAP_TYPE == 0.f) return 1.f;
  float peak = renodx::math::Max(untonemapped);
  float mapped_peak = renodx::tonemap::ReinhardPiecewiseExtended(peak, white_clip, output_max, rolloff_start);
  float scale = renodx::math::DivideSafe(mapped_peak, peak, 1.f);

  return scale;
}

/// Applies Exponential Roll-Off tonemapping using the maximum channel.
/// Used to fit the color into a 0–output_max range for SDR LUT compatibility.
// float HDRBoost(float color, float power = 0.20f, float normalization_point = 0.02f) {
//   const float smoothing = abs(power) * 2.f;

//   float target = normalization_point * pow(color / normalization_point, 1.f + power);
//   float blended = lerp(color, target, renodx::tonemap::Reinhard(color, smoothing));
//   return (power >= 0.f) ? max(color, blended) : min(color, blended);
//   // float highlight_compression_scale = saturate(pow(saturate((color - highlight_compression_start) / (highlight_compression_peak - highlight_compression_start)), highlight_compression_curve));
//   // float smoothed = lerp(blended, color, highlight_compression_scale);
//   // return smoothed;
// }

// float3 HDRBoost(float3 color, float power = 0.20f, float normalization_point = 0.02f) {
//   return float3(
//       HDRBoost(color.r, power, normalization_point),
//       HDRBoost(color.g, power, normalization_point),
//       HDRBoost(color.b, power, normalization_point)
//   );
// }

// float3 ApplyHDRBoost(float3 color, float power = 0.20f, int mode = 0, float normalization_point = 0.02f) {
//   if (power == 0.f) return color;

//   color = max(0, renodx::color::bt2020::from::BT709(color));

//   if (mode == 0) {  // Per Channel
//     color = HDRBoost(color, power, normalization_point);
//   } 
//   else if (mode == 1) {  // By Luminance
//     float y_in = renodx::color::y::from::BT709(color);
//     float y_out = HDRBoost(y_in, power, normalization_point);
//     color = renodx::color::correct::Luminance(color, y_in, y_out);
//   }

//   color = renodx::color::bt709::from::BT2020(color);
//   return color;
// }

float NR(float x, float sigma, float n) {
  float ax = abs(x);
  float xn = pow(max(ax, 0.0f), n);
  float sn = pow(max(sigma, 1e-6f), n);
  float r = xn / (xn + sn);
  return (x < 0.0f) ? -r : r;
}

float NR_inv(float r, float sigma, float n) {
  float ar = abs(r);
  float rc = min(ar, 1.0f - 1e-6f);
  float denom = max(1.0f - rc, 1e-6f);
  float x = sigma * pow(rc / denom, 1.0f / n);
  return (r < 0.0f) ? -x : x;
}

// CVVDP-style chroma plateau, but with a cone-domain Naka-Rushton stage.
// The NR semi-saturation is anchored to CastleCSF achromatic sensitivity
// at the adapting background (heuristic tie between detectability and cone gain).
float3 CastleDechroma_CVVDPStyle_NakaRushton(
    float3 rgb_lin,
    float Lbkg_nits = 100.f,
    float diffuse_white = 100.f,
    float nr_n = 1.00f,
    float nr_response_at_thr = 0.18f) {
  // --------------------------------------------------------------------------
  // 1) Convert stimulus + background to LMS and apply cone-domain NR
  // --------------------------------------------------------------------------
  float3x3 XYZ_TO_LMS_2006 = float3x3(
      0.185082982238733f, 0.584081279463687f, -0.0240722415044404f,
      -0.134433056469973f, 0.405752392775348f, 0.0358252602217631f,
      0.000789456671966863f, -0.000912281325916184f, 0.0198490812339463f);

  float3x3 XYZ_TO_LMS_PROPOSED_2023 = float3x3(
      0.185083290265044, 0.584080232530060, -0.0240724126371618,
      -0.134432464433222, 0.405751419882862, 0.0358251078084051,
      0.000789395399878065, -0.000912213029667692, 0.0198489810108856);

  XYZ_TO_LMS_2006 = XYZ_TO_LMS_PROPOSED_2023;

  const float3x3 LMS_TO_XYZ_2006 = renodx::math::Invert3x3(XYZ_TO_LMS_2006);
  const float3x3 BT709_TO_XYZ = renodx::color::BT709_TO_XYZ_MAT;
  const float3x3 XYZ_TO_BT709 = renodx::color::XYZ_TO_BT709_MAT;
  float3x3 BT709_TO_LMS = mul(XYZ_TO_LMS_2006, BT709_TO_XYZ);

  float3 stim_nits = rgb_lin * diffuse_white;
  float3 lms_stim = mul(BT709_TO_LMS, stim_nits);

  float3 lms_bg = mul(BT709_TO_LMS, float3(1, 1, 1) * Lbkg_nits);

  // CastleCSF sensitivity at background (achromatic) -> contrast threshold proxy.
  const float rho = 1.0f;
  const float omega = 0.0f;
  const float ecc = 0.0f;
  const float vis_field = 0.0f;
  const float area = 3.14159265358979323846f;
  float S_ach = renodx::color::castlecsf::Eq27_29_MechSens(rho, omega, ecc, vis_field, area, Lbkg_nits).x;
  float c_thr = 1.0f / max(S_ach, 1e-6f);

  float r_target = clamp(nr_response_at_thr, 1e-3f, 0.999f);
  float sigma_scale = pow((1.0f - r_target) / r_target, 1.0f / max(nr_n, 1e-3f));
  float x_ref = 1.0f + c_thr;

  // Contrast-domain NR: normalize by background LMS so neutral stays neutral.
  float sigma_rel = max(x_ref * sigma_scale, 1e-6f);
  float3 lms_rel = lms_stim / max(abs(lms_bg), float3(1e-6f, 1e-6f, 1e-6f));

  float3 lms_rel_nr = float3(
      NR(lms_rel.x, sigma_rel, nr_n),
      NR(lms_rel.y, sigma_rel, nr_n),
      NR(lms_rel.z, sigma_rel, nr_n));
  float bg_rel_nr = NR(1.0f, sigma_rel, nr_n);

  float3 lms_stim_nr = lms_rel_nr * lms_bg;
  float3 lms_bg_nr = bg_rel_nr.xxx * lms_bg;

  // Test output
  float luminance_in = renodx::color::y::from::BT709(rgb_lin);
  float3 testout = mul(XYZ_TO_BT709, mul(LMS_TO_XYZ_2006, lms_stim_nr)) / diffuse_white;
  float luminance_out = renodx::color::y::from::BT709(testout);
  return testout * luminance_in / luminance_out;
}

float Highlights(float x, float highlights, float mid_gray) {
  if (highlights == 1.f) return x;

  if (highlights > 1.f) {
    return max(x, lerp(x, mid_gray * pow(x / mid_gray, highlights), min(x, 1.f)));
  } else {  // highlights < 1.f
    x /= mid_gray;
    return lerp(x, pow(x, highlights), step(1.f, x)) * mid_gray;
  }
}

float3 ApplyExposureContrastFlareHighlightsShadowsByLuminance(float3 untonemapped, float y, renodx::color::grade::Config config, float mid_gray = 0.18f) {
  if (config.exposure == 1.f && config.shadows == 1.f && config.highlights == 1.f && config.contrast == 1.f && config.flare == 0.f) {
    return untonemapped;
  }
  float3 color = untonemapped;

  color *= config.exposure;

  // contrast & flare
  const float y_normalized = y / mid_gray;
  float flare = renodx::math::DivideSafe(y_normalized + config.flare, y_normalized, 1.f);
  float exponent = config.contrast * flare;
  const float y_contrasted = pow(y_normalized, exponent) * mid_gray;

  // highlights
  float y_highlighted = Highlights(y_contrasted, config.highlights, mid_gray);
  //float y_highlighted = HDRBoost(y_contrasted, config.highlights - 1.f, mid_gray);
  //float y_highlighted = renodx::color::grade::Highlights(y_contrasted, config.highlights, mid_gray);

  // shadows
  float y_shadowed = renodx::color::grade::Shadows(y_highlighted, config.shadows, mid_gray);
  y_shadowed = max(0, y_shadowed);  // clamp to prevent artifacts

  const float y_final = y_shadowed;

  color = renodx::color::correct::Luminance(color, y, y_final);

  return color;
}

float3 ApplySaturationBlowoutHighlightSaturation(float3 tonemapped, float y, renodx::color::grade::Config config) {
  float3 color = tonemapped;
  if (config.saturation != 1.f || config.dechroma != 0.f || config.blowout != 0.f) {
    
    if (config.dechroma != 0.f) {
      // perceptual_new.yz *= lerp(1.f, 0.f, saturate(pow(y / (10000.f / 100.f), (1.f - config.dechroma))));
      //  perceptual_new.yz *= lerp(1.f, 0.f, saturate(pow(exp2(y) / (10000.f / 100.f), (1.f - config.dechroma))));
      color = CastleDechroma_CVVDPStyle_NakaRushton(color, lerp(1.f, 10000.f, saturate(1.f - pow(config.dechroma, 0.0144f))));
    }

    float3 perceptual_new = renodx::color::oklab::from::BT709(color);


    if (config.blowout != 0.f) {
      float percent_max = saturate(y * 100.f / 10000.f);
      // positive = 1 to 0, negative = 1 to 2
      float blowout_strength = 100.f;
      float blowout_change = pow(1.f - percent_max, blowout_strength * abs(config.blowout));
      if (config.blowout < 0) {
        blowout_change = (2.f - blowout_change);
      }

      perceptual_new.yz *= blowout_change;
    }

    perceptual_new.yz *= config.saturation;

    color = renodx::color::bt709::from::OkLab(perceptual_new);

    color = renodx::color::bt709::clamp::AP1(color);
  }
  return color;
}

float3 PreTonemapSliders(float3 untonemapped, float mid_gray = 0.18f) {
  // if (RENODX_TONE_MAP_TYPE == 0.f) return untonemapped;

  renodx::color::grade::Config config = renodx::color::grade::config::Create();
  config.exposure = RENODX_TONE_MAP_EXPOSURE;
  config.contrast = RENODX_TONE_MAP_CONTRAST;
  config.flare = RENODX_TONE_MAP_FLARE;
  config.shadows = RENODX_TONE_MAP_SHADOWS;
  config.highlights = RENODX_TONE_MAP_HIGHLIGHTS;

  float y = renodx::color::y::from::BT709(untonemapped);
  float3 outputColor = ApplyExposureContrastFlareHighlightsShadowsByLuminance(untonemapped, y, config, mid_gray);
  return outputColor;
}

float3 PostTonemapSliders(float3 hdr_color) {
  renodx::color::grade::Config config = renodx::color::grade::config::Create();
  config.saturation = RENODX_TONE_MAP_SATURATION;
  config.blowout = RENODX_TONE_MAP_HIGHLIGHT_SATURATION;
  config.dechroma = RENODX_TONE_MAP_BLOWOUT;
  config.blowout = -1.f * (RENODX_TONE_MAP_HIGHLIGHT_SATURATION - 1.f);

  float y = renodx::color::y::from::BT709(hdr_color);
  return ApplySaturationBlowoutHighlightSaturation(hdr_color, y, config);
}

// PsychoTM Beta4 (With N2 Per-Channel -- Neutral) [displaymap only]
// Basically N2 "By Luminosity"
float3 ProcessDisplayMap(float3 color, float peak, int gamut_compression_mode = 1, float mid_gray_in = 0.18f, float mid_gray_out = 0.18f) {
  float3 outputColor = color;
  if (RENODX_TONE_MAP_TYPE == 1.f) {
    outputColor = ApplyPrismToneMap(
        color,
        peak,
        gamut_compression_mode);
  }

  return outputColor;
}

// float3 DisplayMap(float3 color, float white_clip, float mid_gray_in = 0.18f, float mid_gray_out = 0.18f) {
//   renodx::draw::Config config = renodx::draw::BuildConfig();  // Pulls config values

//   float peak_nits = config.peak_white_nits / renodx::color::srgb::REFERENCE_WHITE;  // Normalizes peak
//   float diffuse_white_nits = config.swap_chain_scaling_nits / renodx::color::srgb::REFERENCE_WHITE;  // Normalizes game brightness | swap chain scaling nits because of use in shared.h

//   //peak_nits = renodx::color::correct::GammaSafe(peak_nits);
//   //diffuse_white_nits = renodx::color::correct::GammaSafe(diffuse_white_nits);

  
//   float tonemap_peak = peak_nits / diffuse_white_nits;

//   float3 outputColor = ProcessDisplayMap(color, white_clip, tonemap_peak, mid_gray_in, mid_gray_out);

//   return outputColor;
// }

// float3 SDRDisplayMap(float3 color, float white_clip) {
//   renodx::draw::Config config = renodx::draw::BuildConfig();  // Pulls config values

//   float peak = 1.f;

//   if (CUSTOM_TONE_MAP_PARAMETERS == 1) {
//     peak = renodx::color::correct::GammaSafe(peak, false);
//   }

//   float3 outputColor = ProcessDisplayMap(color, white_clip, peak);

//   return outputColor;
// }