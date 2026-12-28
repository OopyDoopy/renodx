#include "./shared.h"

Texture2D<float4> g_particle_src_color : register(t0);
RWTexture2D<float4> g_particle_dst_color : register(u0);
cbuffer ParticleBloomCompositeData : register(b0) { float4 g_params : packoffset(c000.x); };
SamplerState g_particle_ssampler : register(s0);

[numthreads(8, 8, 1)]
void main(uint2 pixel : SV_DispatchThreadID) {
  if (shader_injection.bloom_mode == 1.f) return;
  float4 dst = g_particle_dst_color.Load(int2(pixel));
  float4 src = g_particle_src_color.SampleLevel(g_particle_ssampler, (pixel + 0.5f) * g_params.zw, 0.f);
  g_particle_dst_color[pixel] = float4(src.rgb + dst.rgb, dst.a);
}
