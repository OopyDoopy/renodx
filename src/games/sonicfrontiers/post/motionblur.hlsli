#include "../scaling.hlsli"

#ifndef BLUR_DUAL_VELOCITY
#define BLUR_DUAL_VELOCITY 1
#endif

// Same world constants and jitter convention as the G-buffer pass (0x25EBADEF).
cbuffer cbWorld : register(b0) {
  row_major float4x4 inv_view_proj : packoffset(c22);
  row_major float4x4 prev_view_proj : packoffset(c26);
  float4 jitter : packoffset(c34);
  float4 viewport_info : packoffset(c395);
};

cbuffer cbDynamicFactor : register(b10) {
  float4 blur_factor[2] : packoffset(c0);
  float4 view_param : packoffset(c4);
};

Texture2D<float4> source : register(t0);
Texture2D<float4> velocity : register(t1);
Texture2D<float4> neighbor_max : register(t2);
Texture2D<float> depth : register(t3);
Buffer<float4> camera_rows : register(t4);

struct CameraMotion {
  float4x4 inverse_vp;
  float4x4 previous_vp;
  float4 offsets;
  float2 size;
};

float2 LoadMotion(float2 pixel) {
  float2 v = velocity.Load(int3(int2(pixel), 0)).zw * blur_factor[1].x;
  float speed = length(v);
  return v * (clamp(speed, 0.5f, 20.f) / (speed + 1e-5f));
}

float ViewDepth(float2 pixel) {
  return -view_param.x / (depth.Load(int3(int2(pixel), 0)) * view_param.w - view_param.z);
}

float2 FrameMotion(int2 coord, float z, bool objects_only, CameraMotion camera) {
  float2 motion = velocity.Load(int3(coord, 0)).zw;
  if (objects_only) {
    float2 pixel = float2(coord) + 0.5f;
    float2 uv = pixel / camera.size;
    float4 world = mul(float4((uv - 0.5f) * float2(2.f, -2.f), z, 1.f), camera.inverse_vp);
    float4 previous = mul(world, camera.previous_vp);
    if (previous.w <= 1e-6f) return 0.f;
    float2 previous_pixel = (previous.xy / previous.w * float2(0.5f, -0.5f) + 0.5f) * camera.size;
    motion -= (pixel - camera.offsets.xy) - (previous_pixel - camera.offsets.zw);
  }
  return motion;
}

// The game binds no sampler here. Interpolate the half-resolution scene at
// full-resolution pixel centers, clamping the footprint at screen edges.
float3 SampleScene(float2 pixel, int2 last) {
  float2 pos = clamp(pixel * 0.5f - 0.5f, 0.f, float2(last));
  int2 lo = int2(pos);
  int2 hi = min(lo + 1, last);
  float2 f = frac(pos);
  float3 a = lerp(source.Load(int3(lo, 0)).rgb, source.Load(int3(hi.x, lo.y, 0)).rgb, f.x);
  float3 b = lerp(source.Load(int3(lo.x, hi.y, 0)).rgb, source.Load(int3(hi, 0)).rgb, f.x);
  float3 color = lerp(a, b, f.y);
  if (RENODX_TONE_MAP_TYPE == 0.f) return color;
  if (CUSTOM_TONE_MAP_MODE == 1.f) return renodx::color::srgb::DecodeSafe(color);
  return renodx::color::gamma::DecodeSafe(color, 2.2f);
}

float4 ResolveMotionBlur(float2 pixel, bool objects_only) {
  uint2 size, scene_size;
  velocity.GetDimensions(size.x, size.y);
  source.GetDimensions(scene_size.x, scene_size.y);
  CameraMotion camera = (CameraMotion)0;
  [branch]
  if (objects_only) {
    camera.size = float2(size);
    uint rows;
    camera_rows.GetDimensions(rows);
    if (rows == 13) {
      camera.inverse_vp = float4x4(camera_rows[0], camera_rows[1], camera_rows[2], camera_rows[3]);
      camera.previous_vp = float4x4(camera_rows[4], camera_rows[5], camera_rows[6], camera_rows[7]);
      camera.offsets = camera_rows[12];
    } else {
      if (any(abs(viewport_info.xy - camera.size) > 0.5f)) return 0.f;
      camera.inverse_vp = inv_view_proj;
      camera.previous_vp = prev_view_proj;
      camera.offsets = jitter;
    }
  }

  float z = depth.Load(int3(int2(pixel), 0));
  float2 motion = FrameMotion(int2(pixel), z, objects_only, camera);
  float speed = length(motion);
  // TAA vectors are pixels/frame. A 216 degree shutter at 60 Hz spans
  // 10 ms total, not 10 ms on either side of the current frame.
  float radius = min(0.3f * speed, min(24.f, size.y / 72.f));
  if (radius <= 0.5f) return 0.f;
  float2 axis = motion / speed;
  int pairs = min(16, (int)ceil(radius * 0.75f));
  float center_inv_depth = abs(z * view_param.w - view_param.z);
  float3 sum = 0.f;
  float total = 0.f;
  // Reserve the central pixel for the sharp full-resolution destination.
  // Sample opposing pairs so the kernel stays centered without temporal noise.
  [loop] for (int i = 0; i < pairs; ++i) {
    float distance = 0.5f + (radius - 0.5f) * ((i + 0.5f) / pairs);
    [unroll] for (int side = -1; side <= 1; side += 2) {
      float2 tap = pixel + axis * (distance * side);
      if (any(tap < 0.5f) || any(tap > float2(size) - 0.5f)) continue;
      int2 coord = int2(tap);
      float tap_z = depth.Load(int3(coord, 0));
      float2 tap_motion = FrameMotion(coord, tap_z, objects_only, camera);
      float tap_inv_depth = abs(tap_z * view_param.w - view_param.z);
      float depth_error = abs(tap_inv_depth - center_inv_depth) / max(max(tap_inv_depth, center_inv_depth), 1e-6f);
      float velocity_error = length(tap_motion - motion) / max(speed, 4.f);
      float weight = (1.f - smoothstep(0.02f, 0.12f, depth_error)) * (1.f - smoothstep(0.15f, 0.75f, velocity_error));
      sum += SampleScene(tap, int2(scene_size) - 1) * weight;
      total += weight;
    }
  }
  if (total <= 1e-5f) return 0.f;
  float3 color = sum / total;
  if (RENODX_TONE_MAP_TYPE != 0.f) color = IntermediateScaling(color, false);
  float coverage = (1.f - 0.5f / radius) * smoothstep(0.5f, 2.f, radius);
  return float4(color, saturate(coverage * total / (2.f * pairs)));
}

float4 main(float4 position : SV_Position) : SV_Target {
  float2 pixel = position.xy;
  [branch]
  if (CUSTOM_MOTION_BLUR_MODE != 0.f) {
    return ResolveMotionBlur(pixel, CUSTOM_MOTION_BLUR_MODE == 2.f);
  }

  float2 seed = pixel * (1.f / 4320.f) + float2(0.25f, 0.f);
  seed.x = frac(dot(seed * seed, float2(3571.f, 3571.f)));
  float noise = frac(dot(seed * seed, float2(3571.f, 3571.f))) * 2.f - 1.f;

  // Stochastically select a neighboring 20x20 tile near its boundary.
  float2 local = frac(pixel / 20.f) * 2.f - 1.f;
  float2 offset = abs(local.x) > abs(local.y) ? float2(sign(local.x), 0.f) : float2(0.f, sign(local.y));
  if (noise <= 1.f - max(abs(local.x), abs(local.y))) offset = 0.f;
  float3 tile = neighbor_max.Load(int3(int2((pixel + offset * 20.f) * 0.05f), 0)).xyz;
  float2 tile_motion = (tile.xy * 2.f - 1.f) * 20.f;
  float tile_speed = length(tile_motion);
  if (tile_speed <= 0.515625f) return 0.f;

  float2 motion = LoadMotion(pixel);
  float speed = length(motion);
  float samples = blur_factor[1].y;
  if (speed * blur_factor[0].x <= 0.f || samples <= 0.f) return 0.f;
  bool use_depth = (tile_speed - tile.z * 20.f) >= 10.f;
  float center_depth = use_depth ? ViewDepth(pixel) : 0.f;
#if BLUR_DUAL_VELOCITY
  float2 fallback = -tile_motion.yx / tile_speed;
  if (dot(fallback, motion) < 0.f) fallback = -fallback;
  float2 center_dir = lerp(fallback, motion / speed, saturate((speed - 0.5f) / 1.5f));
#endif

  float3 sum = 0.f;
  float total = 0.f;
  [loop] for (int i = 0; i < samples; ++i) {
    float t = 2.f * ((i + noise * 0.732857168f + 1.f) / (samples + 1.f)) - 1.f;
    float distance = abs(tile_speed * t);
    float2 path = tile_motion;
    float sample_speed = tile_speed;
    float2 alignment = 1.f;
#if BLUR_DUAL_VELOCITY
    if ((i & 1) == 0) path = motion;
    float2 sample_motion = LoadMotion(pixel + path * t);
    sample_speed = length(sample_motion);
    alignment = max(0.f, float2(dot(sample_motion / max(sample_speed, 1e-6f), path), dot(center_dir, path)));
#endif
    float2 tap = pixel + path * t;
    float2 visibility = 1.f;
    if (use_depth) {
      float delta = ViewDepth(tap) - center_depth;
      visibility = saturate(float2(1.f - delta, 1.f + delta));
    }
    float2 radii = max(float2(sample_speed, speed) - 0.5f, 1e-5f);
    float radius = min(radii.x, radii.y);
    float weight = dot(visibility * alignment, saturate(1.f - distance / radii));
    weight += 2.f * max(alignment.x, alignment.y) * (1.f - smoothstep(0.95f * radius, 1.05f * radius, distance));
    sum += source.Load(int3(int2(tap * 0.5f), 0)).rgb * weight;
    total += weight;
  }

  // The destination already holds the sharp image. FP16 blending no longer
  // supplies UNORM's implicit alpha clamp; never extrapolate away from it.
  if (total <= 0.01f) return 0.f;
  float center_weight = samples / (speed * blur_factor[0].x);
  float alpha = saturate(1.f - center_weight / total);
  return float4(sum / total, alpha);
}