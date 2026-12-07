#ifndef SRC_MHWILDS_OUTPUT_HLSL_
#define SRC_MHWILDS_OUTPUT_HLSL_
#include "./common.hlsl"
#include "./lilium_rcas.hlsl"

Texture2D<float4> SrcTexture : register(t0);

Texture3D<float4> SrcLUT : register(t1);

cbuffer HDRMapping : register(b0) {
  float whitePaperNits : packoffset(c000.x);
  float configImageAlphaScale : packoffset(c000.y);
  float displayMaxNits : packoffset(c000.z);
  float displayMinNits : packoffset(c000.w);
  float4 displayMaxNitsRect : packoffset(c001.x);
  float4 secondaryDisplayMaxNitsRect : packoffset(c002.x);
  float4 standardMaxNitsRect : packoffset(c003.x);
  float4 secondaryStandardMaxNitsRect : packoffset(c004.x);
  float2 displayMaxNitsRectSize : packoffset(c005.x);
  float2 standardMaxNitsRectSize : packoffset(c005.z);
  float4 mdrOutRangeRect : packoffset(c006.x);
  uint drawMode : packoffset(c007.x);
  float gammaForHDR : packoffset(c007.y);
  float displayMaxNitsST2084 : packoffset(c007.z);
  float displayMinNitsST2084 : packoffset(c007.w);
  uint drawModeOnMDRPass : packoffset(c008.x);
  float saturationForHDR : packoffset(c008.y);
  float2 targetInvSize : packoffset(c008.z);
  float toeEnd : packoffset(c009.x);
  float toeStrength : packoffset(c009.y);
  float blackPoint : packoffset(c009.z);
  float shoulderStartPoint : packoffset(c009.w);
  float shoulderStrength : packoffset(c010.x);
  float whitePaperNitsForOverlay : packoffset(c010.y);
  float saturationOnDisplayMapping : packoffset(c010.z);
  float graphScale : packoffset(c010.w);
  float4 hdrImageRect : packoffset(c011.x);
  float2 hdrImageRectSize : packoffset(c012.x);
  float secondaryDisplayMaxNits : packoffset(c012.z);
  float secondaryDisplayMinNits : packoffset(c012.w);
  float2 secondaryDisplayMaxNitsRectSize : packoffset(c013.x);
  float2 secondaryStandardMaxNitsRectSize : packoffset(c013.z);
  float shoulderAngle : packoffset(c014.x);
  uint enableHDRAdjustmentForOverlay : packoffset(c014.y);
  float brightnessAdjustmentForOverlay : packoffset(c014.z);
  float saturateAdjustmentForOverlay : packoffset(c014.w);
};

SamplerState PointBorder : register(s2, space32);

SamplerState TrilinearClamp : register(s9, space32);

float3 PrepareLutInput(float3 color) {
  //return renodx::color::pq::EncodeSafe(renodx::color::ap1::from::BT709(color), 100.f);
  return renodx::color::ap1::from::BT709(color);
}

// float3 DecodeLutOutput(float3 color, bool is_sdr = false) {
//   if (is_sdr) {
//     color = renodx::color::srgb::DecodeSafe(color);
//   } else {
//     color = renodx::color::pq::DecodeSafe(color, 100.f);
//     color = renodx::color::bt709::from::BT2020(color);
//   }
//   return color;
// }

float3 SampleOutputColor(float2 texcoord) {
  float4 source = SrcTexture.SampleLevel(PointBorder, texcoord, 0.0f);
  float3 input_color_bt709 = renodx::color::bt709::from::AP1(source.rgb);
  return ApplyRCAS(input_color_bt709, texcoord, SrcTexture, PointBorder);
}

float3 SampleVanillaOutputLUTACEScc(float2 texcoord, float input_scale) {
  const float3 source_color = SrcTexture.SampleLevel(PointBorder, texcoord, 0.0f).rgb;
  const float3 acescc_input = renodx::color::acescc::Encode(
  source_color * input_scale);
  const float3 centered_coordinates = mad(acescc_input, 0.984375f, 0.0078125f);
  return SrcLUT.SampleLevel(TrilinearClamp, centered_coordinates, 0.0f).rgb;
}

float3 ApplyOutputToneMap(float3 color, float peak_nits, int gamut_compression_mode) {
  return ProcessDisplayMap(
      color,
      peak_nits,
      gamut_compression_mode,
      0.18f,
      0.18f);
}

float3 ApplyOutputFilmGrain(float3 color, float2 texcoord) {
  if (CUSTOM_FILM_GRAIN_STRENGTH == 0) return color;

  return renodx::effects::ApplyFilmGrain(
      color,
      texcoord,
      CUSTOM_RANDOM,
      CUSTOM_FILM_GRAIN_STRENGTH * 0.03f);
}

float3 EncodeOutputSDR(float3 color) {
  return RENODX_TONE_MAP_TYPE == 0.f
      ? renodx::color::srgb::EncodeSafe(color)
      : EncodeSDR(color);
}

float3 EncodeOutputHDR(float3 color) {
  color *= RENODX_DIFFUSE_WHITE_NITS;
  float3 color_bt2020 = renodx::color::bt2020::from::BT709(color);
  color_bt2020 = min(color_bt2020, 10000.f.xxx);
  return renodx::color::pq::EncodeSafe(color_bt2020, 1.f);
}

float4 OutputTonemapSDR(noperspective float4 SV_Position: SV_Position,
                        linear float2 TEXCOORD: TEXCOORD) {
  if (RENODX_TONE_MAP_TYPE == 0.f) {
    float3 color = SampleVanillaOutputLUTACEScc(TEXCOORD, 1.f);
    if (abs(COLOR_TEMP_KELVIN - 65.f) >= 0.005f) {
      color = renodx::color::srgb::DecodeSafe(color);
      color = ColorTempAdjustment(color);
      color = renodx::color::srgb::EncodeSafe(color);
    }
    return float4(color, 1.f);
  }
  float3 color = SampleOutputColor(TEXCOORD);
  color = ApplyOutputToneMap(color, 1.f, renodx::tonemap::prism::GAMUT_CLIP_BT709);
  color = ColorTempAdjustment(color);
  color = ApplyOutputFilmGrain(color, TEXCOORD);
  return float4(EncodeOutputSDR(color), 1.f);
}

float4 OutputTonemapHDR(noperspective float4 SV_Position: SV_Position,
                        linear float2 TEXCOORD: TEXCOORD) {
  const float peak_nits = RENODX_PEAK_WHITE_NITS
      / max(RENODX_DIFFUSE_WHITE_NITS, 0.000001f);
  if (RENODX_TONE_MAP_TYPE == 0.f) {
    const float input_scale = (CUSTOM_VANILLA_FIXES != 0.f) ? 1.f : (whitePaperNits * 0.01f);
    float3 color = SampleVanillaOutputLUTACEScc(TEXCOORD, input_scale);
    if (abs(COLOR_TEMP_KELVIN - 65.f) >= 0.005f) {
      color = renodx::color::pq::DecodeSafe(color, 100.f);
      color = renodx::color::bt709::from::BT2020(color);
      color = ColorTempAdjustment(color);
      color = renodx::color::bt2020::from::BT709(color);
      color = renodx::color::pq::EncodeSafe(color, 100.f);
    }
    return float4(color, 1.f);
  }
  float3 color = SampleOutputColor(TEXCOORD);
  color = ApplyOutputToneMap(color, peak_nits, renodx::tonemap::prism::GAMUT_CLIP_P3);
  color = ColorTempAdjustment(color);
  color = ApplyOutputFilmGrain(color, TEXCOORD);
  return float4(EncodeOutputHDR(color), 1.f);
}

#endif  // SRC_MHWILDS_OUTPUT_HLSL_
