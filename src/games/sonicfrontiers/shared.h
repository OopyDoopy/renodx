#ifndef SRC_SONICFRONTIERS_SHARED_H_
#define SRC_SONICFRONTIERS_SHARED_H_

#define RENODX_PEAK_WHITE_NITS               shader_injection.peak_white_nits
#define RENODX_DIFFUSE_WHITE_NITS            shader_injection.diffuse_white_nits
#define RENODX_GRAPHICS_WHITE_NITS           shader_injection.graphics_white_nits
#define RENODX_SWAP_CHAIN_OUTPUT_PRESET     shader_injection.swap_chain_output_preset
#define RENODX_SDR_ENCODING                 shader_injection.sdr_encoding
#define RENODX_TONE_MAP_TYPE                 shader_injection.tone_map_type
#define CUSTOM_TONE_MAP_MODE                 shader_injection.tone_map_mode
#define CUSTOM_SHOW_TONE_MAP_MODE            shader_injection.show_tonemap_mode
#define RENODX_TONE_MAP_EXPOSURE             shader_injection.tone_map_exposure
#define RENODX_TONE_MAP_HIGHLIGHTS           shader_injection.tone_map_highlights
#define RENODX_TONE_MAP_SHADOWS              shader_injection.tone_map_shadows
#define RENODX_TONE_MAP_CONTRAST             shader_injection.tone_map_contrast
#define RENODX_TONE_MAP_HIGHLIGHT_CONTRAST   shader_injection.tone_map_highlight_contrast
#define RENODX_TONE_MAP_SHADOW_CONTRAST      shader_injection.tone_map_shadow_contrast
#define RENODX_TONE_MAP_SATURATION           shader_injection.tone_map_saturation
#define RENODX_TONE_MAP_HIGHLIGHT_SATURATION shader_injection.tone_map_highlight_saturation
#define RENODX_TONE_MAP_BLOWOUT              shader_injection.tone_map_blowout
#define RENODX_TONE_MAP_FLARE                shader_injection.tone_map_flare
//#define RENODX_TONE_MAP_WORKING_COLOR_SPACE  shader_injection.tone_map_working_color_space
#define RENODX_TONE_MAP_HUE_PROCESSOR        0.f
#define RENODX_TONE_MAP_HUE_SHIFT            0.f
#define RENODX_TONE_MAP_HUE_CORRECTION       1.f
#define RENODX_TONE_MAP_PER_CHANNEL          0.f
#define CUSTOM_LUT_STRENGTH                  shader_injection.custom_lut_strength
#define CUSTOM_LUT_TETRAHEDRAL               1.f
#define CUSTOM_RANDOM                        shader_injection.custom_random
#define CUSTOM_CHROMATIC_ABERRATION          shader_injection.custom_chromatic_aberration
#define CUSTOM_BLOOM                         shader_injection.custom_bloom
#define CUSTOM_SUN_SHAFTS                    shader_injection.custom_sun_shafts
#define CUSTOM_SCENE_CONTRAST_STRENGTH       shader_injection.scene_contrast_strength
#define CUSTOM_SCENE_HLS_STRENGTH            shader_injection.scene_hls_strength
#define CUSTOM_VIGNETTE_STRENGTH             shader_injection.vignette_strength
#define CUSTOM_SCENE_BLUR_STRENGTH           shader_injection.scene_blur_strength
#define CUSTOM_MOTION_BLUR_MODE              shader_injection.motion_blur_mode

// Must be 32bit aligned
// Should be 4x32
struct ShaderInjectData {
  float peak_white_nits;
  float diffuse_white_nits;
  float graphics_white_nits;
  float tone_map_type;
  float scene_contrast_strength;
  float tone_map_exposure;
  float tone_map_highlights;
  float tone_map_shadows;
  float tone_map_contrast;
  float tone_map_saturation;
  float tone_map_highlight_saturation;
  float tone_map_blowout;
  float tone_map_flare;
  float custom_lut_strength;
  float scene_hls_strength;
  //float tone_map_hue_processor;
  float custom_chromatic_aberration;
  float custom_bloom;
  float custom_sun_shafts;
  float vignette_strength;
  float scene_blur_strength;
  float custom_random;
  float tone_map_highlight_contrast;
  float tone_map_shadow_contrast;
  float swap_chain_output_preset;
  float sdr_encoding;
  float tone_map_mode;
  float show_tonemap_mode;
  float motion_blur_mode;
};

#ifndef __cplusplus
cbuffer cb13 : register(b13) {
  ShaderInjectData shader_injection : packoffset(c0);
}

#include "../../shaders/renodx.hlsl"

#endif

#endif  // SRC_SONICFRONTIERS_SHARED_H_
