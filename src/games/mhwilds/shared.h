#ifndef SRC_MHWILDS_SHARED_H_
#define SRC_MHWILDS_SHARED_H_

#define RENODX_TONE_MAP_TYPE                   shader_injection.tone_map_type
#define RENODX_TONE_MAP_CURVE                  shader_injection.tone_map_curve
#define RENODX_PEAK_WHITE_NITS                 shader_injection.peak_white_nits
#define RENODX_DIFFUSE_WHITE_NITS              shader_injection.diffuse_white_nits
#define RENODX_GRAPHICS_WHITE_NITS             shader_injection.graphics_white_nits
#define RENODX_TONE_MAP_PER_CHANNEL            0.f
#define CUSTOM_FXAA                            shader_injection.custom_fxaa
#define RENODX_TONE_MAP_EXPOSURE               shader_injection.tone_map_exposure
#define RENODX_TONE_MAP_HIGHLIGHTS             shader_injection.tone_map_highlights
#define RENODX_TONE_MAP_SHADOWS                shader_injection.tone_map_shadows
#define RENODX_TONE_MAP_CONTRAST               shader_injection.tone_map_contrast
#define RENODX_TONE_MAP_SATURATION             shader_injection.tone_map_saturation
#define RENODX_TONE_MAP_HIGHLIGHT_SATURATION   shader_injection.tone_map_highlight_saturation
#define RENODX_TONE_MAP_BLOWOUT                shader_injection.tone_map_blowout
#define RENODX_TONE_MAP_FLARE                  shader_injection.tone_map_flare
#define RENODX_TONE_MAP_HIGHLIGHT_CONTRAST     shader_injection.tone_map_highlight_contrast
#define RENODX_TONE_MAP_SHADOW_CONTRAST        shader_injection.tone_map_shadow_contrast
#define RENODX_TONE_MAP_MID_GRAY_IN            shader_injection.tone_map_mid_gray_in
#define RENODX_TONE_MAP_MID_GRAY_OUT           shader_injection.tone_map_mid_gray_out
#define COLOR_TEMP_KELVIN                      shader_injection.color_temp_kelvin
#define RENODX_SDR_ENCODING                    shader_injection.sdr_encoding
#define CUSTOM_TONE_MAP_PARAMETERS             shader_injection.tone_map_parameters
#define CUSTOM_VANILLA_FIXES                   shader_injection.vanilla_fixes
#define RENODX_RENO_DRT_TONE_MAP_METHOD        renodx::tonemap::renodrt::config::tone_map_method::HERMITE_SPLINE
#define RENODX_RENO_DRT_NEUTRAL_SDR_TONE_MAP_METHOD   renodx::tonemap::renodrt::config::tone_map_method::HERMITE_SPLINE
#define RENODX_RENO_DRT_WHITE_CLIP             100.f
#define CUSTOM_FILM_GRAIN_STRENGTH             shader_injection.custom_film_grain
#define CUSTOM_RANDOM                          shader_injection.custom_random
#define CUSTOM_VIGNETTE                        shader_injection.custom_vignette
#define CUSTOM_LENS_DISTORTION                 1.f
#define CUSTOM_LUT_STRENGTH                    shader_injection.custom_lut_strength
#define CUSTOM_ABERRATION                      1.f
#define CUSTOM_LOCAL_EXPOSURE_HIGHLIGHTS       shader_injection.custom_local_exposure_highlights
#define CUSTOM_LOCAL_EXPOSURE_SHADOWS          shader_injection.custom_local_exposure_shadows
#define CUSTOM_LOCAL_EXPOSURE_DETAIL           shader_injection.custom_local_exposure_detail
#define CUSTOM_LOCAL_EXPOSURE_MID_GREY         shader_injection.custom_local_exposure_mid_grey
#define CUSTOM_SHARPNESS                       shader_injection.custom_sharpness
#define CUSTOM_FOG_AMOUNT                      1.f
#define CUSTOM_LUT_SCALING                     shader_injection.custom_lut_scaling
#define PRISM_MATRIX_SOURCE                    shader_injection.prism_matrix_source

struct ShaderInjectData {
  float peak_white_nits;
  float diffuse_white_nits;
  float graphics_white_nits;
  float tone_map_type;
  float custom_fxaa;
  float tone_map_curve;
  float sdr_encoding;
  float tone_map_parameters;
  float tone_map_exposure;
  float tone_map_highlights;
  float tone_map_shadows;
  float tone_map_contrast;
  float tone_map_saturation;
  float tone_map_highlight_saturation;
  float tone_map_blowout;
  float tone_map_flare;
  float tone_map_highlight_contrast;
  float tone_map_shadow_contrast;
  float custom_film_grain;
  float custom_lut_strength;
  float custom_vignette;
  float custom_lut_scaling;
  float custom_random;
  float custom_local_exposure_highlights;
  float custom_local_exposure_shadows;
  float custom_local_exposure_detail;
  float custom_local_exposure_mid_grey;
  float custom_sharpness;
  float tone_map_mid_gray_in;
  float tone_map_mid_gray_out;
  float prism_matrix_source;
  float color_temp_kelvin;
  float vanilla_fixes;
};

#ifdef __cplusplus
static_assert(sizeof(ShaderInjectData) == 33u * sizeof(float));
#endif

#ifndef __cplusplus
#if ((__SHADER_TARGET_MAJOR == 5 && __SHADER_TARGET_MINOR >= 1) || __SHADER_TARGET_MAJOR >= 6)
cbuffer injectedBuffer : register(b13, space50) {
#elif (__SHADER_TARGET_MAJOR < 5) || ((__SHADER_TARGET_MAJOR == 5) && (__SHADER_TARGET_MINOR < 1))
cbuffer injectedBuffer : register(b13) {
#endif
  ShaderInjectData shader_injection : packoffset(c0);
}

#include "../../shaders/renodx.hlsl"
#endif

#endif  // SRC_MHWILDS_SHARED_H_
