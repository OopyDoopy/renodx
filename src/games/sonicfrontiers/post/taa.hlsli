#include "../shared.h"

cbuffer cbTAA : register(b10) {
  float4 taa : packoffset(c0);
  float4 rejection : packoffset(c1);
  float4 frame : packoffset(c2);
  float4 jitter_scale : packoffset(c3);
  float4 kernel : packoffset(c12);
};

Texture2D<float4> gbuffer : register(t0);
SamplerState gbuffer_sampler : register(s0);
SamplerState scene_sampler : register(s1);
SamplerState history_sampler : register(s2);
#if TAA_DEPTH
Texture2D<float4> scene : register(t1);
Texture2D<float4> history : register(t2);
Texture2D<float> depth : register(t3);
Texture2D<float4> velocity : register(t4);
SamplerState depth_sampler : register(s3);
SamplerState velocity_sampler : register(s4);
#if TAA_STENCIL
Texture2D<uint2> stencil : register(t5);
#endif
#else
Texture2D<float4> history : register(t1);
Texture2D<float4> scene : register(t2);
Texture2D<float4> velocity : register(t3);
SamplerState velocity_sampler : register(s3);
#if TAA_STENCIL
Texture2D<uint2> stencil : register(t4);
#endif
#endif

float4 ToYCoCg(float4 c) {
  float rb = (c.r + c.b) * 0.25f;
  return float4(rb + c.g * 0.5f, (c.r - c.b) * 0.5f, c.g * 0.5f - rb, c.a);
}

float4 main(float4 position : SV_Position, float2 uv : TEXCOORD0) : SV_Target {
  float2 texel = frame.zw;
  float2 current_uv = uv - jitter_scale.xy;
  float2 previous_uv = uv;
#if TAA_SCALE_SCENE
  current_uv *= frame.xy;
#else
  previous_uv *= jitter_scale.zw;
#endif
  float2 motion_uv = current_uv;
#if TAA_DEPTH
  float4 z = depth.GatherRed(depth_sampler, current_uv + texel);
  float2 nearest = float2(-1, 1);
  if (z.y < z.x) nearest = float2(1, 1);
  if (z.z < min(z.x, z.y)) nearest = float2(1, -1);
  if (z.w < min(min(z.x, z.y), z.z)) nearest = float2(-1, -1);
  motion_uv += nearest * texel;
#endif
  float2 motion = gbuffer.Sample(gbuffer_sampler, motion_uv).zw;
  float4 speeds = velocity.GatherBlue(velocity_sampler, motion_uv);
  speeds -= dot(speeds, 0.25f.xxxx);
  float edge = saturate((dot(speeds, speeds) * 0.25f - rejection.x) / rejection.z);
  float weight = saturate(taa.x + edge * taa.y);
  float4 previous = ToYCoCg(history.Sample(history_sampler, previous_uv - motion * texel));

  // Keep both frames in the same extended, encoded domain. Clip history to
  // the current neighborhood, not to display white.
  float4 taps[9];
  float3 mean = 0.f;
  [unroll] for (int i = 0; i < 9; ++i) {
    float2 offset = float2(i % 3 - 1, i / 3 - 1);
    taps[i] = ToYCoCg(scene.Sample(scene_sampler, current_uv + offset * texel));
    mean += taps[i].xyz;
  }
  mean /= 9.f;
  float3 variance = 0.f;
  [unroll] for (int j = 0; j < 9; ++j) {
    float3 delta = taps[j].xyz - mean;
    variance += delta * delta;
  }
  float3 extent = sqrt(variance / 9.f) * lerp(rejection.w, taa.z, edge);
  float4 center = float4(mean, 1.f);
  float3 distance = abs(previous.xyz - mean) / max(extent, 1e-6f);
  previous = center + (previous - center) / max(1.f, max(distance.x, max(distance.y, distance.z)));

  float4 current = taps[4];
#if TAA_DEPTH && TAA_SCALE_SCENE
  float2 quarter = texel * 0.25f;
  current = ToYCoCg(scene.Sample(scene_sampler, current_uv - quarter) * kernel.x
                    + scene.Sample(scene_sampler, current_uv + float2(quarter.x, -quarter.y)) * kernel.y
                    + scene.Sample(scene_sampler, current_uv + float2(-quarter.x, quarter.y)) * kernel.z
                    + scene.Sample(scene_sampler, current_uv + quarter) * kernel.w);
#endif
#if TAA_STENCIL
  int2 pixel = int2(current_uv / texel);
  uint mask = (uint)taa.w;
  bool marked = stencil.Load(int3(pixel, 0)).y == mask;
  [unroll] for (int k = 0; k < 4; ++k) {
    int2 corner = int2((k & 1) * 2 - 1, (k >> 1) * 2 - 1);
    marked = marked || stencil.Load(int3(max(pixel + corner, 0), 0)).y == mask;
  }
  float3 filtered = taps[4].xyz * 0.25f
                    + (taps[1].xyz + taps[3].xyz + taps[5].xyz + taps[7].xyz) * 0.125f
                    + (taps[0].xyz + taps[2].xyz + taps[6].xyz + taps[8].xyz) * 0.0625f;
  if (marked) {
    float max_speed_sq = dot(motion, motion);
    [unroll] for (int n = 0; n < 4; ++n) {
      float2 corner = float2((n & 1) * 2 - 1, (n >> 1) * 2 - 1);
#if TAA_DEPTH
      float2 v = velocity.SampleLevel(history_sampler, current_uv + corner * texel * 1.5f, 0).zw;
#else
      float2 v = velocity.SampleLevel(velocity_sampler, current_uv + corner * texel * 1.5f, 0).zw;
#endif
      max_speed_sq = max(max_speed_sq, dot(v, v));
    }
    weight = saturate(sqrt(max_speed_sq) * 0.5f);
    current.xyz = lerp(current.xyz, filtered, weight);
  } else {
    previous.xyz = lerp(previous.xyz, filtered, saturate(previous.w));
  }
#endif
  float4 resolved = lerp(previous, current, weight);
  float3 rgb = resolved.x + float3(resolved.y - resolved.z, resolved.z, -resolved.y - resolved.z);
  if (RENODX_SWAP_CHAIN_OUTPUT_PRESET == 0.f || RENODX_TONE_MAP_TYPE == 0.f) {
#if TAA_DEPTH
    rgb = saturate(rgb);
#else
    rgb = max(rgb, 0.f);
#endif
  }
#if TAA_STENCIL
  return float4(rgb, marked ? 1.f : 0.f);
#else
  return float4(rgb, saturate(resolved.w));
#endif
}