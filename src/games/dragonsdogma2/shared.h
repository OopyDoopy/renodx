#ifndef SRC_DRAGONSDOGMA2_SHARED_H_
#define SRC_DRAGONSDOGMA2_SHARED_H_

#define RENODX_TONE_MAP_TYPE                   shader_injection.tone_map_type
#define RENODX_TONE_MAP_CURVE                  shader_injection.tone_map_curve
#define RENODX_PEAK_WHITE_NITS                 shader_injection.peak_white_nits
#define RENODX_DIFFUSE_WHITE_NITS              shader_injection.diffuse_white_nits
#define RENODX_GRAPHICS_WHITE_NITS             shader_injection.graphics_white_nits

#define SCENE_GRADE_LUT_STRENGTH               shader_injection.scene_grade_lut_strength
#define SCENE_GRADE_LUT_SCALING                shader_injection.scene_grade_lut_scaling
#define SCENE_GRADE_LUT_SCALING_TARGET        shader_injection.scene_grade_lut_scaling_target

#define RENODX_TONE_MAP_EXPOSURE               shader_injection.tone_map_exposure
#define RENODX_TONE_MAP_HIGHLIGHT_INTENSITY    shader_injection.tone_map_highlight_intensity
#define RENODX_TONE_MAP_SHADOW_BRIGHTNESS      shader_injection.tone_map_shadow_brightness
#define RENODX_TONE_MAP_CONTRAST               shader_injection.tone_map_contrast
#define RENODX_TONE_MAP_HIGHLIGHT_DEFINITION   shader_injection.tone_map_highlight_definition
#define RENODX_TONE_MAP_SHADOW_SOFTNESS        shader_injection.tone_map_shadow_softness
#define RENODX_TONE_MAP_SATURATION             shader_injection.tone_map_saturation
#define RENODX_TONE_MAP_HIGHLIGHT_SATURATION   shader_injection.tone_map_highlight_saturation
#define RENODX_TONE_MAP_ATTENUATION            shader_injection.tone_map_attenuation
#define RENODX_TONE_MAP_DEEP_SHADOW            shader_injection.tone_map_deep_shadow
#define RENODX_TONE_MAP_MID_GRAY_IN            shader_injection.tone_map_mid_gray_in
#define RENODX_TONE_MAP_MID_GRAY_OUT           shader_injection.tone_map_mid_gray_out
#define RENODX_TONE_MAP_OPTIMIZATION           shader_injection.optimize_tonemapping

#define CUSTOM_FILM_GRAIN_TYPE                shader_injection.custom_film_grain_type
#define CUSTOM_FILM_GRAIN_STRENGTH             shader_injection.custom_film_grain
#define CUSTOM_RANDOM                          shader_injection.custom_random
#define CUSTOM_VIGNETTE                        shader_injection.custom_vignette
#define CUSTOM_FXAA                            shader_injection.custom_fxaa
#define CUSTOM_COLOR_TEMP                      shader_injection.custom_color_temp
#define CUSTOM_COLOR_TINT                      shader_injection.custom_color_tint
#define CUSTOM_BLOOM                           shader_injection.custom_bloom
#define CUSTOM_LENS_GHOST                      shader_injection.custom_lens_ghost
#define CUSTOM_LENS_DISTORTION                 shader_injection.custom_lens_distortion
#define CUSTOM_CHROMATIC_ABERRATION            shader_injection.custom_chromatic_aberration
#define CUSTOM_GAMMA_CORRECTION_UI             shader_injection.custom_gamma_correction_ui
#define CUSTOM_UI_VISIBILITY                   shader_injection.custom_ui_visibility
#define RENODX_SDR_ENCODING                shader_injection.sdr_encoding

// Must be 32bit aligned
// Should be 4x32
struct ShaderInjectData {
  float peak_white_nits;
  float diffuse_white_nits;
  float graphics_white_nits;
  float tone_map_type;
  float tone_map_curve;
  float tone_map_highlight_definition;
  float tone_map_shadow_softness;

  float tone_map_exposure;
  float tone_map_highlight_intensity;
  float tone_map_shadow_brightness;
  float tone_map_contrast;
  float tone_map_saturation;
  float tone_map_attenuation;
  float tone_map_deep_shadow;
  float tone_map_mid_gray_in;
  float tone_map_mid_gray_out;

  float custom_film_grain_type;
  float custom_film_grain;
  float custom_random;
  float custom_vignette;
  float custom_fxaa;
  float custom_color_temp;
  float custom_color_tint;
  float custom_bloom;
  float custom_lens_ghost;
  float custom_lens_distortion;
  float custom_chromatic_aberration;
  float custom_gamma_correction_ui;
  float custom_ui_visibility;
  float sdr_encoding;
  float tone_map_highlight_saturation;
  float scene_grade_lut_strength;
  float scene_grade_lut_scaling;
  float scene_grade_lut_scaling_target;
  float optimize_tonemapping;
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

#endif  // SRC_DRAGONSDOGMA2_SHARED_H_
