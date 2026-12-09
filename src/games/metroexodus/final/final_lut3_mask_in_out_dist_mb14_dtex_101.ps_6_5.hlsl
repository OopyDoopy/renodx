#define TEX_DECLS \
  Texture2D<float2> t0 : register(t0); \
  Texture2D<min16float4> t1 : register(t1); \
  Texture2D<min16float4> t2 : register(t2); \
  Texture3D<min16float4> t3 : register(t3); \
  Texture2D<float4> t4 : register(t4); \
  Texture2D<float> t5 : register(t5); \
  Texture2D<min16float4> t6 : register(t6); \
  Texture2D<float4> t7 : register(t7); \
  Texture2D<float4> t8 : register(t8); \
  Texture2D<float4> t9 : register(t9); \
  Texture2D<float4> t10 : register(t10); \
  Texture2D<float4> t11 : register(t11);
#define SCENE_TEX t2
#define BLOOM_TEX t6
#define DIRT_TEX t4
#define LUT_TEX t3
#define UI_TEX t1
#define DEPTH_TEX t5
#define INNER_TEX t9
#define OUTER_TEX t10
#define MASK_TEX t7
#define MASK_NORM_TEX t8
#define DISTORT_TEX t11
#define VELOCITY_TEX t0
#define HAS_LUT 1
#define HAS_FADE 1
#define HAS_MBLUR 1
#define HAS_DOF 1
#define MB_STEPS 14

#include "./final_mega.hlsli"
