#define TEX_DECLS \
  Texture2D<min16float4> t0 : register(t0); \
  Texture2D<min16float4> t1 : register(t1); \
  Texture3D<min16float4> t2 : register(t2); \
  Texture2D<float4> t3 : register(t3); \
  Texture2D<min16float4> t4 : register(t4); \
  Texture2D<float4> t5 : register(t5); \
  Texture2D<float4> t6 : register(t6); \
  Texture2D<float4> t7 : register(t7); \
  Texture2D<float4> t8 : register(t8); \
  Texture2D<float4> t9 : register(t9);
#define SCENE_TEX t1
#define BLOOM_TEX t4
#define DIRT_TEX t3
#define LUT_TEX t2
#define UI_TEX t0
#define INNER_TEX t7
#define OUTER_TEX t8
#define MASK_TEX t5
#define MASK_NORM_TEX t6
#define DISTORT_TEX t9
#define USE_LOW
#define HAS_LUT 1
#define HAS_FADE 1
#define HAS_MBLUR 0
#define HAS_DOF 0
#define MB_STEPS 0

#include "./final_mega.hlsli"
