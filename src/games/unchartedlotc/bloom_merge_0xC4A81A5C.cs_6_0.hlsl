#include "./shared.h"

// CS_MergeDownBloomLayers
cbuffer BloomLayersMerge : register(b0) {
  float4 layers[7];  // xy: dimensions, z: layer weight
};

Texture2D<float4> source : register(t0);
SamplerState linear_sampler : register(s0);
RWTexture2D<float4> destination : register(u0);

[numthreads(8, 8, 1)]
void main(uint2 pixel : SV_DispatchThreadID) {
  // Level zero defines the output grid. The native merge uses no half-pixel offset here.
  float2 uv = float2(pixel) / layers[0].xy;
  float3 bloom = 0.f;
  [unroll] for (int mip = 6; mip >= 1; --mip) {
    float2 size = layers[mip].xy;
    float2 position = uv * size - 0.5f;
    float2 f = frac(position);
    float2 base = position - f;
    float2 f2 = f * f;
    float2 f3 = f2 * f;

    // Pair the four cubic B-spline weights on each axis for four bilinear reads per mip.
    float2 w0 = 1.f - 3.f * f + f2 * (3.f - f);
    float2 w1 = 3.f * f3 - 6.f * f2 + 4.f;
    float2 left = w0 + w1;
    float2 right = 1.f - 2.f * f3 + 3.f * (f2 + f);
    float2 inv_size = 1.f / size;
    float2 lo = (base - 0.5f + (w1 / 6.f) / (left / 6.f)) * inv_size;
    float2 hi = (base + 1.5f + (f3 / 6.f) / (right / 6.f)) * inv_size;
    float2 blend = (left / 6.f) / ((left + right) / 6.f);
    float3 a = source.SampleLevel(linear_sampler, lo, mip).rgb;
    float3 b = source.SampleLevel(linear_sampler, float2(hi.x, lo.y), mip).rgb;
    float3 c = source.SampleLevel(linear_sampler, float2(lo.x, hi.y), mip).rgb;
    float3 d = source.SampleLevel(linear_sampler, hi, mip).rgb;
    float3 layer = lerp(lerp(d, c, blend.x), lerp(b, a, blend.x), blend.y);
    if (shader_injection.bloom_mode == 1.f) {
      // Froyok's internal blend: seed with the coarsest layer so the weights sum to one.
      bloom = mip == 6 ? layer : lerp(layer, bloom, 0.8f);
    } else {
      bloom = (bloom + layer * layers[mip].z) * 1.5f;
    }
  }
  destination[pixel] = float4(bloom, 1.f);
}