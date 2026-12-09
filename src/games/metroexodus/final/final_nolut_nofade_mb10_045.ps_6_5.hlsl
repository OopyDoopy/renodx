#define TEX_DECLS \
  Texture2D<float2> t0 : register(t0); \
  Texture2D<min16float4> t1 : register(t1); \
  Texture2D<min16float4> t2 : register(t2); \
  Texture2D<float4> t3 : register(t3); \
  Texture2D<min16float4> t4 : register(t4);
#define SCENE_TEX t2
#define BLOOM_TEX t4
#define DIRT_TEX t3
#define UI_TEX t1
#define VELOCITY_TEX t0
#define HAS_LUT 0
#define HAS_FADE 0
#define HAS_MBLUR 1
#define HAS_DOF 1
#define MB_STEPS 10

#include "./final_mega.hlsli"
