#include "./scaling.hlsli"

Texture2D<float4> composite : register(t0);
SamplerState composite_sampler : register(s0);

float4 main(float4 position : SV_Position, float2 uv : TEXCOORD0) : SV_Target {
  float4 color = composite.Sample(composite_sampler, uv);
  color.rgb = FinalScaling(color.rgb);
  return color;
}