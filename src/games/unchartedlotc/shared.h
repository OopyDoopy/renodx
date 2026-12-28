#ifndef SRC_UNCHARTEDLOTC_SHARED_H_
#define SRC_UNCHARTEDLOTC_SHARED_H_

struct ShaderInjectData {
	float tone_map_type;
	float peak_white_nits;
	float diffuse_white_nits;
	float exposure;
	float highlights;
	float highlight_definition;
	float contrast;
	float shadow_softness;
	float shadows;
	float deep_shadow;
	float saturation;
	float highlight_saturation;
	float attenuation;
	float input_gamut;
	float target_gamut;
	float graphics_white_nits;
	float hdr_output;
	float bloom_mode;
	float bloom_strength;
	float film_grain_mode;
	float film_grain_strength;
	float film_grain_seed;
	float lut_strength;
	float vanilla_exposure_boost;
};

#ifndef __cplusplus
cbuffer shader_injection : register(b13, space50) {
	ShaderInjectData shader_injection : packoffset(c0);
};

#include "../../shaders/renodx.hlsl"
#include "./prism.hlsl"

#define PRISM_TARGET (renodx::tonemap::prism::GAMUT_TARGET_BT709 + int(shader_injection.target_gamut))

#endif

#endif  // SRC_UNCHARTEDLOTC_SHARED_H_
