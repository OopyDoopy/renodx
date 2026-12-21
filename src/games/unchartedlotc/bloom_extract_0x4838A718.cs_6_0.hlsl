#include "./shared.h"

// Cs_CreateBaseBloomTexSimplify
cbuffer BloomBlurInfo : register(b0) {
  float4 buffer_size : packoffset(c2);
  float4 pre_min_scale_bias_exp : packoffset(c3);
  float4 post_min_scale_bias_exp : packoffset(c4);
  float4 bloom_threshold : packoffset(c5);
  float4 tonemap_control : packoffset(c6);
};

ByteAddressBuffer exposure_control : register(t0);
Texture2D<float4> source : register(t1);
SamplerState linear_sampler : register(s0);
RWTexture2D<float4> destination : register(u0);

[numthreads(8, 8, 1)]
void main(uint2 pixel : SV_DispatchThreadID) {
  float4 sample_color = source.SampleLevel(linear_sampler, (pixel + 0.5f) * buffer_size.zw, 0.f);
  if (shader_injection.bloom_mode == 1.f) {
    // Match the scene RGB used by the composite, without the native alpha mask or threshold.
    destination[pixel] = float4(sample_color.rgb, 1.f);
    return;
  }
  float3 color = sample_color.rgb * sample_color.a;
  float exposure = asfloat(exposure_control.Load(0));
  float luminance = max(exposure * dot(color, float3(0.2125f, 0.7154f, 0.0721f)) + tonemap_control.z, 0.f);
  float capped = min(luminance, bloom_threshold.z);
  float excess = max(capped - bloom_threshold.x, 0.f);
  float contribution = pre_min_scale_bias_exp.x * capped;
  if (excess > 0.f) {
    contribution = max(contribution, post_min_scale_bias_exp.x * excess);
  }
  // The cap limits the numerator only. Keep the original exposed luminance in the denominator.
  destination[pixel] = float4(luminance <= 0.f ? 0.f : color * (contribution / luminance), 1.f);
}