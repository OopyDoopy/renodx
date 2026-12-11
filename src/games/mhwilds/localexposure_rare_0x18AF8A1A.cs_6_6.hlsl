#define USE_LOCALEXPOSURE_RARE

#include "./postprocess.hlsl"

ByteAddressBuffer WhitePtSrv : register(t0);

Texture3D<float2> BilateralLuminanceSRV : register(t1);

Texture2D<float> BlurredLuminanceSRV : register(t2);

Texture2D<float4> RE_POSTPROCESS_Color : register(t3);

RWTexture2D<float3> OutputTex : register(u0);

cbuffer SceneInfo : register(b0) {
  row_major float4x4 viewProjMat : packoffset(c000.x);
  row_major float3x4 transposeViewMat : packoffset(c004.x);
  row_major float3x4 transposeViewInvMat : packoffset(c007.x);
  float4 projElement[2] : packoffset(c010.x);
  float4 projInvElements[2] : packoffset(c012.x);
  row_major float4x4 viewProjInvMat : packoffset(c014.x);
  row_major float4x4 prevViewProjMat : packoffset(c018.x);
  float3 ZToLinear : packoffset(c022.x);
  float subdivisionLevel : packoffset(c022.w);
  float2 screenSize : packoffset(c023.x);
  float2 screenInverseSize : packoffset(c023.z);
  float2 cullingHelper : packoffset(c024.x);
  float cameraNearPlane : packoffset(c024.z);
  float cameraFarPlane : packoffset(c024.w);
  float4 viewFrustum[8] : packoffset(c025.x);
  float4 clipplane : packoffset(c033.x);
  float2 vrsVelocityThreshold : packoffset(c034.x);
  uint GPUVisibleMask : packoffset(c034.z);
  uint resolutionRatioPacked : packoffset(c034.w);
  float3 worldOffset : packoffset(c035.x);
  float SceneInfo_Reserve0 : packoffset(c035.w);
  uint4 rayTracingParams : packoffset(c036.x);
  float4 sceneExtendedData : packoffset(c037.x);
  float2 projectionSpaceJitterOffset : packoffset(c038.x);
  uint blueNoiseJitterIndex : packoffset(c038.z);
  float2 SceneInfo_Reserve2 : packoffset(c039.x);
};

cbuffer RangeCompressInfo : register(b1) {
  float rangeCompress : packoffset(c000.x);
  float rangeDecompress : packoffset(c000.y);
  float prevRangeCompress : packoffset(c000.z);
  float prevRangeDecompress : packoffset(c000.w);
  float rangeCompressForResource : packoffset(c001.x);
  float rangeDecompressForResource : packoffset(c001.y);
  float rangeCompressForCommon : packoffset(c001.z);
  float rangeDecompressForCommon : packoffset(c001.w);
};

cbuffer Tonemap : register(b2) {
  float exposureAdjustment : packoffset(c000.x);
  float tonemapRange : packoffset(c000.y);
  float specularSuppression : packoffset(c000.z);
  float sharpness : packoffset(c000.w);
  float preTonemapRange : packoffset(c001.x);
  int useAutoExposure : packoffset(c001.y);
  float echoBlend : packoffset(c001.z);
  float AABlend : packoffset(c001.w);
  float AASubPixel : packoffset(c002.x);
  float ResponsiveAARate : packoffset(c002.y);
  float VelocityWeightRate : packoffset(c002.z);
  float DepthRejectionRate : packoffset(c002.w);
  float ContrastTrackingRate : packoffset(c003.x);
  float ContrastTrackingThreshold : packoffset(c003.y);
  float LEHighlightContrast : packoffset(c003.z);
  float LEShadowContrast : packoffset(c003.w);
  float LEDetailStrength : packoffset(c004.x);
  float LEMiddleGreyLog : packoffset(c004.y);
  float LEBilateralGridScale : packoffset(c004.z);
  float LEBilateralGridBias : packoffset(c004.w);
  float LEPreExposureLog : packoffset(c005.x);
  int LEBlurredLogDownsampleMip : packoffset(c005.y);
  int2 LELuminanceTextureSize : packoffset(c005.z);
  float Tonemap_CASEncodeScale : packoffset(c006.x);
  float3 Tonemap_reserved : packoffset(c006.y);
};

SamplerState BilinearClamp : register(s5, space32);

// DXIL FirstbitHi: returns bit position counting from MSB (leading zeros count)
uint firstbithigh_msb(int value) { return (value == 0) ? 0xFFFFFFFF : (31u - firstbithigh(value)); }
uint firstbithigh_msb(uint value) { return (value == 0) ? 0xFFFFFFFF : (31u - firstbithigh(value)); }

[numthreads(8, 8, 1)]
void main(
  uint3 SV_DispatchThreadID : SV_DispatchThreadID,
  uint3 SV_GroupID : SV_GroupID,
  uint3 SV_GroupThreadID : SV_GroupThreadID,
  uint SV_GroupIndex : SV_GroupIndex
) {
  float _15;
  float _45;
  float _20;
  float4 _25;
  float _31;
  float _32;
  float _33;
  int _42;
  float _46;
  float _52;
  float _57;
  float _58;
  float2 _67;
  float _71;
  float _75;
  float _81;
  float _82;
  float _85;
  float _97;
  _15 = float((uint)SV_DispatchThreadID.x);
  if (_15 < screenSize.x) {
    _20 = float((uint)SV_DispatchThreadID.y);
    if (_20 < screenSize.y) {
      _25 = RE_POSTPROCESS_Color.Load(int3((int)(SV_DispatchThreadID.x), (int)(SV_DispatchThreadID.y), 0));
      _31 = rangeDecompress * _25.x;
      _32 = rangeDecompress * _25.y;
      _33 = rangeDecompress * _25.z;
      do {
        _45 = 1.0f;
        if (!(useAutoExposure == 0)) {
          _42 = asint(WhitePtSrv.Load(16));
          _45 = asfloat(_42);
        }
        _46 = _45 * exposureAdjustment;
        _52 = log2(dot(float3((_46 * _31), (_46 * _32), (_46 * _33)), float3(0.2125999927520752f, 0.7152000069618225f, 0.0722000002861023f)) + 9.999999747378752e-06f);
        _57 = screenInverseSize.x * (_15 + 0.5f);
        _58 = screenInverseSize.y * (_20 + 0.5f);
        _67 = BilateralLuminanceSRV.SampleLevel(BilinearClamp, float3(_57, _58, ((LEBilateralGridBias + -0.0078125f) + (LEBilateralGridScale * _52))), 0.0f);
        _71 = BlurredLuminanceSRV.SampleLevel(BilinearClamp, float2(_57, _58), 0.0f);
        _75 = select((_67.y >= 9.999999747378752e-06f), (_67.x / _67.y), _71.x);
        _81 = (LEPreExposureLog + _75) + ((_71.x - _75) * 0.6000000238418579f);
        _82 = LEPreExposureLog + _52;
        float custom_middle_grey_log = lerp(log2(0.18f), LEMiddleGreyLog, CUSTOM_LOCAL_EXPOSURE_MID_GREY);
        float custom_highlight_contrast = lerp(1.0f, LEHighlightContrast, CUSTOM_LOCAL_EXPOSURE_HIGHLIGHTS);
        float custom_shadow_contrast = lerp(1.0f, LEShadowContrast, CUSTOM_LOCAL_EXPOSURE_SHADOWS);
        float custom_detail_strength = lerp(1.0f, LEDetailStrength, CUSTOM_LOCAL_EXPOSURE_DETAIL);
        _85 = _81 - custom_middle_grey_log;
        _97 = exp2((((select((_85 > 0.0f), custom_highlight_contrast, custom_shadow_contrast) * _85) - _82) + custom_middle_grey_log) + (custom_detail_strength * (_82 - _81)));
        OutputTex[int2((int)(SV_DispatchThreadID.x), (int)(SV_DispatchThreadID.y))] = float3(((_97 * _31) * rangeCompress), ((_97 * _32) * rangeCompress), ((_97 * _33) * rangeCompress));
      } while (false);
    }
  }
}