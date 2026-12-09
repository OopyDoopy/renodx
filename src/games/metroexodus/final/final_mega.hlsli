TEX_DECLS

#ifdef INNER_TEX
#define OVERLAY_GOGGLE INNER_TEX
#endif
#ifdef OUTER_TEX
#define OVERLAY_GOGGLE_OUTER OUTER_TEX
#endif
#ifdef MASK_TEX
#define OVERLAY_MASK MASK_TEX
#define OVERLAY_MASK_NORMAL MASK_NORM_TEX
#endif

cbuffer cb1 : register(b1) {
  float4 cb_instance_000 : packoffset(c000.x);
  float4 cb_instance_016 : packoffset(c001.x);
};

cbuffer cb8 : register(b8) {
  float4 cb_misc_000 : packoffset(c000.x);
  float4 cb_misc_016 : packoffset(c001.x);
  float4 cb_misc_032 : packoffset(c002.x);
  float4 cb_misc_048 : packoffset(c003.x);
  float4 cb_misc_064 : packoffset(c004.x);
  float4 cb_misc_080 : packoffset(c005.x);
  row_major float4x4 cb_misc_096 : packoffset(c006.x);
  float4 cb_misc_160 : packoffset(c010.x);
  float4 cb_misc_176 : packoffset(c011.x);
  float4 cb_misc_192 : packoffset(c012.x);
  float4 cb_misc_208 : packoffset(c013.x);
  float4 cb_misc_224 : packoffset(c014.x);
  float4 cb_misc_240 : packoffset(c015.x);
  float4 cb_misc_256 : packoffset(c016.x);
  float4 cb_misc_272 : packoffset(c017.x);
  float4 cb_misc_288 : packoffset(c018.x);
  float4 cb_misc_304 : packoffset(c019.x);
  float4 cb_misc_320 : packoffset(c020.x);
  float4 cb_misc_336 : packoffset(c021.x);
  float4 cb_misc_352 : packoffset(c022.x);
  float4 cb_misc_368 : packoffset(c023.x);
  float4 cb_misc_384 : packoffset(c024.x);
  float4 cb_misc_400 : packoffset(c025.x);
  float4 cb_misc_416 : packoffset(c026.x);
  float4 cb_misc_432 : packoffset(c027.x);
  row_major float4x4 cb_misc_448 : packoffset(c028.x);
  int4 cb_misc_512 : packoffset(c032.x);
  float4 cb_misc_528 : packoffset(c033.x);
  float4 cb_misc_544 : packoffset(c034.x);
  float4 cb_misc_560 : packoffset(c035.x);
  float4 cb_misc_576 : packoffset(c036.x);
  float4 cb_misc_592 : packoffset(c037.x);
  row_major float3x4 cb_misc_608 : packoffset(c038.x);
  row_major float3x4 cb_misc_656 : packoffset(c041.x);
  float4 cb_misc_704 : packoffset(c044.x);
  float4 cb_misc_720 : packoffset(c045.x);
  float4 cb_misc_736 : packoffset(c046.x);
  float4 cb_misc_752 : packoffset(c047.x);
  float4 cb_misc_768 : packoffset(c048.x);
  float4 cb_misc_784[4] : packoffset(c049.x);
};

SamplerState s5 : register(s5);

SamplerState s6 : register(s6);

#include "./tonemap.hlsli"

#if HAS_DOF || defined(DISTORT_TEX) || defined(MASK_TEX)
#define SAMPLE_SCENE(uv) SCENE_TEX.SampleLevel(s6, uv, 0.f)
#else
#define SAMPLE_SCENE(uv) SCENE_TEX.Sample(s6, uv)
#endif

float4 main(noperspective float4 SV_Position : SV_Position,
            linear float3 TEXCOORD : TEXCOORD) : SV_Target {
  float2 screen_uv = cb_misc_048.xy * SV_Position.xy;
  float2 scene_uv = screen_uv;
#ifdef DISTORT_TEX
  scene_uv += -0.035f + DISTORT_TEX.Sample(s5, screen_uv).xy * 0.07f;
#endif
#ifdef MASK_TEX
  float4 normal = MASK_NORM_TEX.Sample(s5, screen_uv);
  float2 surface_offset = normal.xy * 0.28f - 0.14f;
  float2 lens_offset = normal.zw * 6.72f - 3.36f;
  float mask_strength = saturate(cb_instance_016.x * 40.f);
  float refraction_weight = saturate(mask_strength * MASK_TEX.Sample(s5, screen_uv).w
                                     - surface_offset.x - surface_offset.y);
  float lens_weight = saturate(-lens_offset.x * cb_instance_016.y * mask_strength);
  scene_uv += lerp(surface_offset, lens_offset, lens_weight) * refraction_weight;
#endif

  min16float4 center = SAMPLE_SCENE(scene_uv);
  half3 scene_color = center.rgb;
  float dof_amount = 0.f;
#if HAS_MBLUR
  const float sharpening_strength = CUSTOM_SHARPENING_STRENGTH;
  float2 velocity_uv = scene_uv;
#if !HAS_DOF && defined(DISTORT_TEX) && !defined(MASK_TEX)
  velocity_uv = screen_uv;
#endif
  float2 velocity = VELOCITY_TEX.Sample(s6, cb_misc_032.xy * velocity_uv);
  float speed_squared = dot(velocity, velocity);
#if HAS_DOF
  const float motion_blur_strength = CUSTOM_MOTION_BLUR_STRENGTH;
  const float dof_strength = CUSTOM_DOF_STRENGTH;
#ifdef DEPTH_TEX
  float center_depth = DEPTH_TEX.SampleLevel(s6, cb_misc_032.xy * scene_uv, 0.f);
#else
  float center_depth = center.a;
#endif
  [branch]
  if (motion_blur_strength > 0.f && speed_squared > 0.00025f) {
    float2 noise_uv = SV_Position.xy * 0.00023148147738538682f + float2(0.25f, 0.f);
    float noise = frac(dot(noise_uv * noise_uv, float2(3571.f, 3571.f)));
    noise *= noise;
    const float step_size = 2.f / MB_STEPS;
    float jitter = frac(dot(float2(noise, noise), float2(3571.f, 3571.f))) * (2.f * step_size);
    float blur_scale = cb_instance_016.w / (sqrt(speed_squared) * 4.f + 1.f) * motion_blur_strength;
#ifdef DEPTH_TEX
    float3 accumulated = scene_color;
    float total_weight = 1.f;
#else
    half3 accumulated = scene_color;
    half total_weight = 1.h;
#endif
    [unroll]
    for (int tap = 0; tap < MB_STEPS; ++tap) {
      // Skip the offset represented by the center sample.
      int offset_index = (tap < MB_STEPS / 2 ? tap : tap + 1);
      float offset = blur_scale * (jitter + (offset_index - MB_STEPS / 2 - 1) * step_size);
      float2 tap_uv = saturate(scene_uv + velocity * offset);
      min16float4 tap_color = SAMPLE_SCENE(tap_uv);
#ifdef DEPTH_TEX
      float tap_depth = DEPTH_TEX.SampleLevel(s6, cb_misc_032.xy * tap_uv, 0.f);
#else
      float tap_depth = tap_color.a;
#endif
      float weight = rcp(max(center_depth - tap_depth, 0.f) * 3.f + 1.f);
      accumulated += float3(tap_color.rgb) * weight;
      total_weight += weight;
    }
    scene_color = lerp(float3(scene_color), float3(accumulated) / total_weight,
                       saturate((speed_squared - 0.00025f) * 3999.999755859375f) * saturate(motion_blur_strength));
  } else {
    dof_amount = abs(1.f - saturate(cb_misc_256.z * center_depth - cb_misc_256.y)
                         - saturate(cb_misc_256.w * center_depth - cb_misc_256.x));
    half box_weight = half(dof_amount - 0.5f);
    box_weight = box_weight < 0.h
        ? box_weight * half(sharpening_strength)
        : min(box_weight * half(dof_strength), 1.h);
    dof_amount *= saturate(dof_strength);
    float box_radius = 0.5f - saturate(speed_squared * 3999.999755859375f) * 0.5f * saturate(motion_blur_strength);
#else
    half box_weight = half(saturate(sqrt(speed_squared) * 9.142857551574707f) * 0.75f - 0.75f) * half(sharpening_strength);
    float box_radius = 0.5f;
#endif
    float2 offset = cb_misc_000.xy * box_radius;
    half3 top_right = SAMPLE_SCENE(scene_uv + float2(offset.x, -offset.y)).rgb;
    half3 top_left = SAMPLE_SCENE(scene_uv - offset).rgb;
    half3 bottom_left = SAMPLE_SCENE(scene_uv + float2(-offset.x, offset.y)).rgb;
    half3 bottom_right = SAMPLE_SCENE(scene_uv + offset).rgb;
    scene_color = max((top_right + top_left + bottom_left + bottom_right) * (box_weight * 0.25h)
                          + scene_color * (1.h - box_weight), 0.h);
#if HAS_DOF
  }
#endif
#endif
  return ProcessFinalPixel(scene_color, scene_uv, screen_uv, dof_amount);
}
