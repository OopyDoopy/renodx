#ifndef SRC_SONICFRONTIERS_SCALING_HLSLI_
#define SRC_SONICFRONTIERS_SCALING_HLSLI_

#include "./shared.h"

float3 IntermediateScaling(float3 color, bool compensate_white = true) {
  // Blur taps already carry the scene/UI white ratio. Apply it only once.
  if (compensate_white && RENODX_SWAP_CHAIN_OUTPUT_PRESET != 0.f) {
    color *= RENODX_DIFFUSE_WHITE_NITS / RENODX_GRAPHICS_WHITE_NITS;
  }
  if (CUSTOM_TONE_MAP_MODE == 1.f) return renodx::color::srgb::EncodeSafe(color);
  return renodx::color::gamma::EncodeSafe(color, 2.2f);
}

float3 FinalScaling(float3 composite) {
  const bool hdr = RENODX_SWAP_CHAIN_OUTPUT_PRESET != 0.f;
  if (!hdr && RENODX_SDR_ENCODING == 1.f) return saturate(composite);

  // Emulate a 2.2 display for both UI and scene, including Vanilla+'s sRGB scene.
  float3 color = renodx::color::gamma::DecodeSafe(composite, 2.2f);
  color = min(color * RENODX_GRAPHICS_WHITE_NITS, RENODX_PEAK_WHITE_NITS);
  if (hdr) {
    // Preserve negative BT.709 components until conversion to the output gamut.
    float3 bt2020 = max(0.f, renodx::color::bt2020::from::BT709(color));
    return renodx::color::pq::EncodeSafe(bt2020, 1.f);
  }
  color = max(0.f, color);
  if (RENODX_SDR_ENCODING == 0.f) return renodx::color::srgb::EncodeSafe(color);
  return renodx::color::gamma::EncodeSafe(color, 2.4f);
}

#endif  // SRC_SONICFRONTIERS_SCALING_HLSLI_