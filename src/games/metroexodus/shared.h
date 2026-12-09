#ifndef SRC_METROEXODUS_SHARED_H_
#define SRC_METROEXODUS_SHARED_H_

#define RENODX_TONE_MAP_TYPE                   shader_injection.tone_map_type
#define RENODX_TONE_MAP_TYPE_VANILLA           0.f
#define RENODX_TONE_MAP_TYPE_PRISM             1.f
#define OUTPUT_MODE_HDR                         0.f
#define OUTPUT_MODE_SDR_IN_HDR                  1.f
#define OUTPUT_MODE_SDR_DIRECT                  2.f
#define OUTPUT_MODE_SDR_LINEAR                  3.f
#define RENODX_SDR_WHITE_NITS                   shader_injection.sdr_white_nits
#define RENODX_OUTPUT_MODE                      shader_injection.output_mode
#define RENODX_SDR_OUTPUT_ENCODING              shader_injection.sdr_output_encoding
#define RENODX_TONE_MAP_HIGHLIGHT_SATURATION     shader_injection.tone_map_highlight_saturation
#define RENODX_TONE_MAP_FLARE                    shader_injection.tone_map_flare
#define RENODX_TONE_MAP_HIGHLIGHT_CONTRAST       shader_injection.tone_map_highlight_contrast
#define RENODX_TONE_MAP_SHADOW_CONTRAST          shader_injection.tone_map_shadow_contrast
#define CUSTOM_PRISM_PRIMARIES shader_injection.custom_prism_primaries
#define CUSTOM_PRISM_PRIMARIES_RECOMMENDED 0.f
#define CUSTOM_PRISM_PRIMARIES_VANILLA 1.f
#define COLOR_TEMP_KELVIN                       shader_injection.color_temp_kelvin
#define CUSTOM_TONE_MAP_CURVE                  shader_injection.tone_map_curve
#define RENODX_PEAK_WHITE_NITS                 shader_injection.peak_white_nits
#define RENODX_DIFFUSE_WHITE_NITS              shader_injection.diffuse_white_nits
#define RENODX_GRAPHICS_WHITE_NITS             shader_injection.graphics_white_nits
#define RENODX_GAMMA_CORRECTION                shader_injection.gamma_correction
#define RENODX_GAMMA_CORRECTION_UI             shader_injection.gamma_correction_ui
#define CUSTOM_CLAMP_TYPE                      0.f
//#define TONEMAP_UNDER_UI                       shader_injection.tonemap_under_ui

// #define SCENE_GRADE_SCALING                    shader_injection.scene_grade_scaling
// #define SCENE_GRADE_SATURATION_CORRECTION      shader_injection.scene_grade_saturation_correction
// #define SCENE_GRADE_HUE_SHIFT                  shader_injection.scene_grade_hue_shift

#define RENODX_TONE_MAP_EXPOSURE               shader_injection.tone_map_exposure
#define RENODX_TONE_MAP_HIGHLIGHTS             shader_injection.tone_map_highlights
#define RENODX_TONE_MAP_SHADOWS                shader_injection.tone_map_shadows
#define RENODX_TONE_MAP_CONTRAST               shader_injection.tone_map_contrast
#define RENODX_TONE_MAP_SATURATION             shader_injection.tone_map_saturation
#define RENODX_TONE_MAP_BLOWOUT                shader_injection.tone_map_blowout
#define CUSTOM_LUT_SCALING                     shader_injection.custom_lut_scaling
#define CUSTOM_LUT_STRENGTH                    shader_injection.custom_lut_strength
//#define CUSTOM_LUT_SCALING_BRIGHTNESS          shader_injection.custom_lut_scaling_brightness

#define CUSTOM_COLOR_GRADE                     1.f // Hard code since LUTs are used for fade to black

#define CUSTOM_FILM_GRAIN_STRENGTH             shader_injection.custom_film_grain
#define CUSTOM_RANDOM                          shader_injection.custom_random
#define CUSTOM_VIDEO                           shader_injection.custom_video
#define CUSTOM_BLOOM_STRENGTH                  shader_injection.custom_bloom_strength
#define CUSTOM_BLOOM_TYPE                      shader_injection.custom_bloom_type
#define CUSTOM_BLOOM_TYPE_VANILLA              0.f
#define CUSTOM_BLOOM_TYPE_ENERGY_CONSERVING    1.f
#define CUSTOM_LENS_DIRT_STRENGTH              shader_injection.custom_lens_dirt_strength
#define CUSTOM_DOF_STRENGTH                    shader_injection.custom_dof_strength
#define CUSTOM_SHARPENING_STRENGTH             shader_injection.custom_sharpening_strength
#define CUSTOM_MOTION_BLUR_STRENGTH            shader_injection.custom_motion_blur_strength

//#define TONEMAP_UNDER_UI                      shader_injection.tonemap_under_ui

// Must be 32bit aligned
// Should be 4x32
struct ShaderInjectData {
  float peak_white_nits;
  float diffuse_white_nits;
  float graphics_white_nits;
  float tone_map_type;
  float gamma_correction;
  float gamma_correction_ui;
  //float custom_clamp_type;
  //float tonemap_under_ui;

  // float scene_grade_scaling;
  // float scene_grade_saturation_correction;
  // float scene_grade_hue_shift;

  float tone_map_exposure;
  float tone_map_highlights;
  float tone_map_shadows;
  float tone_map_contrast;
  float tone_map_saturation;
  float tone_map_blowout;
  float custom_lut_scaling;
  //float custom_lut_scaling_brightness;
  //float custom_color_grade;

  //float custom_film_grain_type;
  float custom_film_grain;
  float custom_random;
  float custom_video;
  float output_mode;
  float sdr_output_encoding;
  float sdr_white_nits;
  float custom_lut_strength;
  float tone_map_highlight_saturation;
  float tone_map_flare;
  float tone_map_highlight_contrast;
  float tone_map_shadow_contrast;
  float color_temp_kelvin;
  float custom_prism_primaries;
  float custom_bloom_strength;
  float custom_lens_dirt_strength;
  float custom_dof_strength;
  float custom_sharpening_strength;
  float custom_motion_blur_strength;
  float custom_bloom_type;
  //float tonemap_under_ui;
};

#ifndef __cplusplus
#if ((__SHADER_TARGET_MAJOR == 5 && __SHADER_TARGET_MINOR >= 1) || __SHADER_TARGET_MAJOR >= 6)
cbuffer injectedBuffer : register(b13, space50) {
#elif (__SHADER_TARGET_MAJOR < 5) || ((__SHADER_TARGET_MAJOR == 5) && (__SHADER_TARGET_MINOR < 1))
cbuffer injectedBuffer : register(b13) {
#endif
  ShaderInjectData shader_injection : packoffset(c0);
}

#if (__SHADER_TARGET_MAJOR >= 6)
#pragma dxc diagnostic ignored "-Wparentheses-equality"
#endif

#include "../../shaders/renodx.hlsl"
#endif

#endif  // SRC_METROEXODUS_SHARED_H_
