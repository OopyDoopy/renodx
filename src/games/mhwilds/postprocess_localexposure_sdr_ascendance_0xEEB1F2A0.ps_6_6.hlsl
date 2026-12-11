#define USE_LOCALEXPOSURE_SDR
#include "./postprocess.hlsl"

struct RGCParam {
  float CyanLimit;
  float MagentaLimit;
  float YellowLimit;
  float CyanThreshold;
  float MagentaThreshold;
  float YellowThreshold;
  float RollOff;
  uint EnableReferenceGamutCompress;
  float InvCyanSTerm;
  float InvMagentaSTerm;
  float InvYellowSTerm;
  float InvRollOff;
};


Texture2D<float4> RE_POSTPROCESS_Color : register(t0);

ByteAddressBuffer WhitePtSrv : register(t1);

Texture3D<float2> BilateralLuminanceSRV : register(t2);

Texture2D<float> BlurredLuminanceSRV : register(t3);

Texture3D<float4> tTextureMap0 : register(t4);

Texture3D<float4> tTextureMap1 : register(t5);

Texture3D<float4> tTextureMap2 : register(t6);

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

cbuffer CameraKerare : register(b3) {
  float kerare_scale : packoffset(c000.x);
  float kerare_offset : packoffset(c000.y);
  float kerare_brightness : packoffset(c000.z);
  float film_aspect : packoffset(c000.w);
};

cbuffer TonemapParam : register(b4) {
  float contrast : packoffset(c000.x);
  float linearBegin : packoffset(c000.y);
  float linearLength : packoffset(c000.z);
  float toe : packoffset(c000.w);
  float maxNit : packoffset(c001.x);
  float linearStart : packoffset(c001.y);
  float displayMaxNitSubContrastFactor : packoffset(c001.z);
  float contrastFactor : packoffset(c001.w);
  float mulLinearStartContrastFactor : packoffset(c002.x);
  float invLinearBegin : packoffset(c002.y);
  float madLinearStartContrastFactor : packoffset(c002.z);
  float tonemapParam_isHDRMode : packoffset(c002.w);
  float useDynamicRangeConversion : packoffset(c003.x);
  float useHuePreserve : packoffset(c003.y);
  float exposureScale : packoffset(c003.z);
  float kneeStartNit : packoffset(c003.w);
  float knee : packoffset(c004.x);
  float curve_HDRip : packoffset(c004.y);
  float curve_k2 : packoffset(c004.z);
  float curve_k4 : packoffset(c004.w);
  row_major float4x4 RGBToXYZViaCrosstalkMatrix : packoffset(c005.x);
  row_major float4x4 XYZToRGBViaCrosstalkMatrix : packoffset(c009.x);
  float tonemapGraphScale : packoffset(c013.x);
  float offsetEVCurveStart : packoffset(c013.y);
  float offsetEVCurveRange : packoffset(c013.z);
};

cbuffer LDRPostProcessParam : register(b5) {
  float fHazeFilterStart : packoffset(c000.x);
  float fHazeFilterInverseRange : packoffset(c000.y);
  float fHazeFilterHeightStart : packoffset(c000.z);
  float fHazeFilterHeightInverseRange : packoffset(c000.w);
  float4 fHazeFilterUVWOffset : packoffset(c001.x);
  float fHazeFilterScale : packoffset(c002.x);
  float fHazeFilterBorder : packoffset(c002.y);
  float fHazeFilterBorderFade : packoffset(c002.z);
  float fHazeFilterDepthDiffBias : packoffset(c002.w);
  uint fHazeFilterAttribute : packoffset(c003.x);
  uint fHazeFilterReductionResolution : packoffset(c003.y);
  uint fHazeFilterReserved1 : packoffset(c003.z);
  uint fHazeFilterReserved2 : packoffset(c003.w);
  float fDistortionCoef : packoffset(c004.x);
  float fRefraction : packoffset(c004.y);
  float fRefractionCenterRate : packoffset(c004.z);
  float fGradationStartOffset : packoffset(c004.w);
  float fGradationEndOffset : packoffset(c005.x);
  uint aberrationEnable : packoffset(c005.y);
  uint distortionType : packoffset(c005.z);
  float fCorrectCoef : packoffset(c005.w);
  uint aberrationBlurEnable : packoffset(c006.x);
  float fBlurNoisePower : packoffset(c006.y);
  float2 LensDistortion_Reserve : packoffset(c006.z);
  float4 fOptimizedParam : packoffset(c007.x);
  float2 fNoisePower : packoffset(c008.x);
  float2 fNoiseUVOffset : packoffset(c008.z);
  float fNoiseDensity : packoffset(c009.x);
  float fNoiseContrast : packoffset(c009.y);
  float fBlendRate : packoffset(c009.z);
  float fReverseNoiseSize : packoffset(c009.w);
  float fTextureSize : packoffset(c010.x);
  float fTextureBlendRate : packoffset(c010.y);
  float fTextureBlendRate2 : packoffset(c010.z);
  float fTextureInverseSize : packoffset(c010.w);
  float fHalfTextureInverseSize : packoffset(c011.x);
  float fOneMinusTextureInverseSize : packoffset(c011.y);
  float fColorCorrectTextureReserve : packoffset(c011.z);
  float fColorCorrectTextureReserve2 : packoffset(c011.w);
  row_major float4x4 fColorMatrix : packoffset(c012.x);
  float4 cvdR : packoffset(c016.x);
  float4 cvdG : packoffset(c017.x);
  float4 cvdB : packoffset(c018.x);
  float4 ColorParam : packoffset(c019.x);
  float Levels_Rate : packoffset(c020.x);
  float Levels_Range : packoffset(c020.y);
  uint Blend_Type : packoffset(c020.z);
  float ImagePlane_Reserve : packoffset(c020.w);
  float4 cbRadialColor : packoffset(c021.x);
  float2 cbRadialScreenPos : packoffset(c022.x);
  float2 cbRadialMaskSmoothstep : packoffset(c022.z);
  float2 cbRadialMaskRate : packoffset(c023.x);
  float cbRadialBlurPower : packoffset(c023.z);
  float cbRadialSharpRange : packoffset(c023.w);
  uint cbRadialBlurFlags : packoffset(c024.x);
  float cbRadialReserve0 : packoffset(c024.y);
  float cbRadialReserve1 : packoffset(c024.z);
  float cbRadialReserve2 : packoffset(c024.w);
};

cbuffer CBControl : register(b6) {
  float3 CBControl_reserve : packoffset(c000.x);
  uint cPassEnabled : packoffset(c000.w);
  row_major float4x4 fOCIOTransformMatrix : packoffset(c001.x);
  RGCParam cbControlRGCParam : packoffset(c005.x);
  float ocioParam_whitePaperNitsDiv100 : packoffset(c008.x);
  float cbControl_CASEncodeScale : packoffset(c008.y);
  float2 ocioParam_reserved : packoffset(c008.z);
};

SamplerState BilinearClamp : register(s5, space32);

SamplerState TrilinearClamp : register(s9, space32);

// DXIL FirstbitHi: returns bit position counting from MSB (leading zeros count)
uint firstbithigh_msb(int value) { return (value == 0) ? 0xFFFFFFFF : (31u - firstbithigh(value)); }
uint firstbithigh_msb(uint value) { return (value == 0) ? 0xFFFFFFFF : (31u - firstbithigh(value)); }

float4 main(
  precise noperspective float4 SV_Position : SV_Position,
  linear float4 Kerare : Kerare,
  linear float Exposure : Exposure
) : SV_Target {
  float4 SV_Target;
  float _77;
  float _103;
  float _217;
  float _238;
  float _258;
  float _266;
  float _267;
  float _268;
  float _300;
  float _310;
  float _320;
  float _346;
  float _360;
  float _374;
  float _385;
  float _394;
  float _403;
  float _428;
  float _442;
  float _456;
  float _477;
  float _487;
  float _497;
  float _522;
  float _536;
  float _550;
  float _572;
  float _582;
  float _592;
  float _617;
  float _631;
  float _645;
  float _656;
  float _657;
  float _658;
  float _698;
  float _707;
  float _716;
  float _787;
  float _788;
  float _789;
  float _38;
  float _39;
  float _40;
  float _44;
  float _49;
  float _60;
  float _62;
  float _64;
  float _72;
  float _80;
  float _84;
  float _85;
  float4 _88;
  int _100;
  float _104;
  float _115;
  float2 _123;
  float _127;
  float _131;
  float _137;
  float _138;
  float _141;
  float _153;
  float _155;
  float _157;
  float _159;
  float _174;
  float _177;
  float _180;
  float _186;
  float _192;
  float _193;
  float _194;
  float _195;
  float _205;
  float _226;
  float _246;
  bool _291;
  bool _301;
  bool _311;
  float4 _329;
  float4 _411;
  float _463;
  float _464;
  float _465;
  float4 _505;
  float4 _600;
  float _674;
  float _675;
  float _676;
  bool _679;
  float _680;
  float _681;
  float _682;
  float _690;
  float _699;
  float _708;
  float _725;
  float _726;
  float _727;
  [branch]
  if (film_aspect == 0.0f) {
    _38 = Kerare.x / Kerare.w;
    _39 = Kerare.y / Kerare.w;
    _40 = Kerare.z / Kerare.w;
    _44 = abs(rsqrt(dot(float3(_38, _39, _40), float3(_38, _39, _40))) * _40);
    _49 = _44 * _44;
    _77 = ((_49 * _49) * (1.0f - saturate((kerare_scale * _44) + kerare_offset)));
  } else {
    _60 = ((screenInverseSize.y * SV_Position.y) + -0.5f) * 2.0f;
    _62 = (film_aspect * 2.0f) * ((screenInverseSize.x * SV_Position.x) + -0.5f);
    _64 = sqrt(dot(float2(_62, _60), float2(_62, _60)));
    _72 = (_64 * _64) + 1.0f;
    _77 = ((1.0f / (_72 * _72)) * (1.0f - saturate((kerare_scale * (1.0f / (_64 + 1.0f))) + kerare_offset)));
  }
  _80 = saturate(_77 + kerare_brightness);
  CustomVignette(_80);
  _80 *= Exposure;
  _84 = screenInverseSize.x * SV_Position.x;
  _85 = screenInverseSize.y * SV_Position.y;
  _88 = RE_POSTPROCESS_Color.Sample(BilinearClamp, float2(_84, _85));
  if (!(useAutoExposure == 0)) {
    _100 = asint(WhitePtSrv.Load(16));
    _103 = asfloat(_100);
  } else {
    _103 = 1.0f;
  }
  _104 = _103 * exposureAdjustment;
  _115 = log2(dot(float3(((_104 * _88.x) * rangeDecompress), ((_104 * _88.y) * rangeDecompress), ((_104 * _88.z) * rangeDecompress)), float3(0.2125999927520752f, 0.7152000069618225f, 0.0722000002861023f)) + 9.999999747378752e-06f);
  _123 = BilateralLuminanceSRV.SampleLevel(BilinearClamp, float3(_84, _85, ((LEBilateralGridBias + -0.0078125f) + (LEBilateralGridScale * _115))), 0.0f);
  _127 = BlurredLuminanceSRV.SampleLevel(BilinearClamp, float2(_84, _85), 0.0f);
  _131 = select((_123.y >= 9.999999747378752e-06f), (_123.x / _123.y), _127.x);
  _137 = (LEPreExposureLog + _131) + ((_127.x - _131) * 0.6000000238418579f);
  _138 = LEPreExposureLog + _115;
  float custom_middle_grey_log = lerp(log2(0.18f), LEMiddleGreyLog, CUSTOM_LOCAL_EXPOSURE_MID_GREY);
  float custom_highlight_contrast = lerp(1.0f, LEHighlightContrast, CUSTOM_LOCAL_EXPOSURE_HIGHLIGHTS);
  float custom_shadow_contrast = lerp(1.0f, LEShadowContrast, CUSTOM_LOCAL_EXPOSURE_SHADOWS);
  float custom_detail_strength = lerp(1.0f, LEDetailStrength, CUSTOM_LOCAL_EXPOSURE_DETAIL);
  _141 = _137 - custom_middle_grey_log;
  _153 = exp2((((select((_141 > 0.0f), custom_highlight_contrast, custom_shadow_contrast) * _141) - _138) + custom_middle_grey_log) + (custom_detail_strength * (_138 - _137)));
  _155 = (_88.x * _80) * _153;
  _157 = (_88.y * _80) * _153;
  _159 = (_88.z * _80) * _153;
  _174 = mad(_159, (fOCIOTransformMatrix[2].x), mad(_157, (fOCIOTransformMatrix[1].x), (_155 * (fOCIOTransformMatrix[0].x))));
  _177 = mad(_159, (fOCIOTransformMatrix[2].y), mad(_157, (fOCIOTransformMatrix[1].y), (_155 * (fOCIOTransformMatrix[0].y))));
  _180 = mad(_159, (fOCIOTransformMatrix[2].z), mad(_157, (fOCIOTransformMatrix[1].z), (_155 * (fOCIOTransformMatrix[0].z))));
  if (!(cbControlRGCParam.EnableReferenceGamutCompress == 0)) {
    _186 = max(max(_174, _177), _180);
    if (_186 != 0.0f) {
      _192 = abs(_186);
      _193 = (_186 - _174) / _192;
      _194 = (_186 - _177) / _192;
      _195 = (_186 - _180) / _192;
      do {
        _217 = _193;
        if (!(_193 < cbControlRGCParam.CyanThreshold)) {
          _205 = _193 - cbControlRGCParam.CyanThreshold;
          _217 = ((_205 / exp2(log2(exp2(log2(_205 * cbControlRGCParam.InvCyanSTerm) * cbControlRGCParam.RollOff) + 1.0f) * cbControlRGCParam.InvRollOff)) + cbControlRGCParam.CyanThreshold);
        }
        do {
          _238 = _194;
          if (!(_194 < cbControlRGCParam.MagentaThreshold)) {
            _226 = _194 - cbControlRGCParam.MagentaThreshold;
            _238 = ((_226 / exp2(log2(exp2(log2(_226 * cbControlRGCParam.InvMagentaSTerm) * cbControlRGCParam.RollOff) + 1.0f) * cbControlRGCParam.InvRollOff)) + cbControlRGCParam.MagentaThreshold);
          }
          do {
            _258 = _195;
            if (!(_195 < cbControlRGCParam.YellowThreshold)) {
              _246 = _195 - cbControlRGCParam.YellowThreshold;
              _258 = ((_246 / exp2(log2(exp2(log2(_246 * cbControlRGCParam.InvYellowSTerm) * cbControlRGCParam.RollOff) + 1.0f) * cbControlRGCParam.InvRollOff)) + cbControlRGCParam.YellowThreshold);
            }
            _266 = (_186 - (_192 * _217));
            _267 = (_186 - (_192 * _238));
            _268 = (_186 - (_192 * _258));
          } while (false);
        } while (false);
      } while (false);
    } else {
      _266 = _174;
      _267 = _177;
      _268 = _180;
    }
  } else {
    _266 = _174;
    _267 = _177;
    _268 = _180;
  }
  float3 lut_output = SampleColorLUTs(float3(_266, _267, _268), tTextureMap0, tTextureMap1, tTextureMap2,
                                      TrilinearClamp, fTextureBlendRate, fTextureBlendRate2, fColorMatrix);
  float3 new_color = CustomLUTColor(float3(_266, _267, _268), lut_output);
  _674 = min(new_color.r, 65000.0f);
  _675 = min(new_color.g, 65000.0f);
  _676 = min(new_color.b, 65000.0f);
#if 0  // Original LUT path.
  _291 = (_266 > 0.0078125f);
  if (!(_291)) {
    _300 = ((_266 * 10.540237426757812f) + 0.072905533015728f);
  } else {
    _300 = ((log2(_266) + 9.720000267028809f) * 0.05707762390375137f);
  }
  _301 = (_267 > 0.0078125f);
  if (!(_301)) {
    _310 = ((_267 * 10.540237426757812f) + 0.072905533015728f);
  } else {
    _310 = ((log2(_267) + 9.720000267028809f) * 0.05707762390375137f);
  }
  _311 = (_268 > 0.0078125f);
  if (!(_311)) {
    _320 = ((_268 * 10.540237426757812f) + 0.072905533015728f);
  } else {
    _320 = ((log2(_268) + 9.720000267028809f) * 0.05707762390375137f);
  }
  _329 = tTextureMap0.SampleLevel(TrilinearClamp, float3(((_300 * fOneMinusTextureInverseSize) + fHalfTextureInverseSize), ((_310 * fOneMinusTextureInverseSize) + fHalfTextureInverseSize), ((_320 * fOneMinusTextureInverseSize) + fHalfTextureInverseSize)), 0.0f);
  if (_329.x < 0.155251145362854f) {
    _346 = ((_329.x + -0.072905533015728f) * 0.09487452358007431f);
  } else {
    if ((_329.x >= 0.155251145362854f) && (_329.x < 1.4679962396621704f)) {
      _346 = exp2((_329.x * 17.520000457763672f) + -9.720000267028809f);
    } else {
      _346 = 65504.0f;
    }
  }
  if (_329.y < 0.155251145362854f) {
    _360 = ((_329.y + -0.072905533015728f) * 0.09487452358007431f);
  } else {
    if ((_329.y >= 0.155251145362854f) && (_329.y < 1.4679962396621704f)) {
      _360 = exp2((_329.y * 17.520000457763672f) + -9.720000267028809f);
    } else {
      _360 = 65504.0f;
    }
  }
  if (_329.z < 0.155251145362854f) {
    _374 = ((_329.z + -0.072905533015728f) * 0.09487452358007431f);
  } else {
    if ((_329.z >= 0.155251145362854f) && (_329.z < 1.4679962396621704f)) {
      _374 = exp2((_329.z * 17.520000457763672f) + -9.720000267028809f);
    } else {
      _374 = 65504.0f;
    }
  }
  [branch]
  if (fTextureBlendRate > 0.0f) {
    do {
      if (!(_291)) {
        _385 = ((_266 * 10.540237426757812f) + 0.072905533015728f);
      } else {
        _385 = ((log2(_266) + 9.720000267028809f) * 0.05707762390375137f);
      }
      do {
        if (!(_301)) {
          _394 = ((_267 * 10.540237426757812f) + 0.072905533015728f);
        } else {
          _394 = ((log2(_267) + 9.720000267028809f) * 0.05707762390375137f);
        }
        do {
          if (!(_311)) {
            _403 = ((_268 * 10.540237426757812f) + 0.072905533015728f);
          } else {
            _403 = ((log2(_268) + 9.720000267028809f) * 0.05707762390375137f);
          }
          _411 = tTextureMap1.SampleLevel(TrilinearClamp, float3(((_385 * fOneMinusTextureInverseSize) + fHalfTextureInverseSize), ((_394 * fOneMinusTextureInverseSize) + fHalfTextureInverseSize), ((_403 * fOneMinusTextureInverseSize) + fHalfTextureInverseSize)), 0.0f);
          do {
            if (_411.x < 0.155251145362854f) {
              _428 = ((_411.x + -0.072905533015728f) * 0.09487452358007431f);
            } else {
              if ((_411.x >= 0.155251145362854f) && (_411.x < 1.4679962396621704f)) {
                _428 = exp2((_411.x * 17.520000457763672f) + -9.720000267028809f);
              } else {
                _428 = 65504.0f;
              }
            }
            do {
              if (_411.y < 0.155251145362854f) {
                _442 = ((_411.y + -0.072905533015728f) * 0.09487452358007431f);
              } else {
                if ((_411.y >= 0.155251145362854f) && (_411.y < 1.4679962396621704f)) {
                  _442 = exp2((_411.y * 17.520000457763672f) + -9.720000267028809f);
                } else {
                  _442 = 65504.0f;
                }
              }
              do {
                if (_411.z < 0.155251145362854f) {
                  _456 = ((_411.z + -0.072905533015728f) * 0.09487452358007431f);
                } else {
                  if ((_411.z >= 0.155251145362854f) && (_411.z < 1.4679962396621704f)) {
                    _456 = exp2((_411.z * 17.520000457763672f) + -9.720000267028809f);
                  } else {
                    _456 = 65504.0f;
                  }
                }
                _463 = ((_428 - _346) * fTextureBlendRate) + _346;
                _464 = ((_442 - _360) * fTextureBlendRate) + _360;
                _465 = ((_456 - _374) * fTextureBlendRate) + _374;
                if (fTextureBlendRate2 > 0.0f) {
                  do {
                    if (!(_463 > 0.0078125f)) {
                      _477 = ((_463 * 10.540237426757812f) + 0.072905533015728f);
                    } else {
                      _477 = ((log2(_463) + 9.720000267028809f) * 0.05707762390375137f);
                    }
                    do {
                      if (!(_464 > 0.0078125f)) {
                        _487 = ((_464 * 10.540237426757812f) + 0.072905533015728f);
                      } else {
                        _487 = ((log2(_464) + 9.720000267028809f) * 0.05707762390375137f);
                      }
                      do {
                        if (!(_465 > 0.0078125f)) {
                          _497 = ((_465 * 10.540237426757812f) + 0.072905533015728f);
                        } else {
                          _497 = ((log2(_465) + 9.720000267028809f) * 0.05707762390375137f);
                        }
                        _505 = tTextureMap2.SampleLevel(TrilinearClamp, float3(((_477 * fOneMinusTextureInverseSize) + fHalfTextureInverseSize), ((_487 * fOneMinusTextureInverseSize) + fHalfTextureInverseSize), ((_497 * fOneMinusTextureInverseSize) + fHalfTextureInverseSize)), 0.0f);
                        do {
                          if (_505.x < 0.155251145362854f) {
                            _522 = ((_505.x + -0.072905533015728f) * 0.09487452358007431f);
                          } else {
                            if ((_505.x >= 0.155251145362854f) && (_505.x < 1.4679962396621704f)) {
                              _522 = exp2((_505.x * 17.520000457763672f) + -9.720000267028809f);
                            } else {
                              _522 = 65504.0f;
                            }
                          }
                          do {
                            if (_505.y < 0.155251145362854f) {
                              _536 = ((_505.y + -0.072905533015728f) * 0.09487452358007431f);
                            } else {
                              if ((_505.y >= 0.155251145362854f) && (_505.y < 1.4679962396621704f)) {
                                _536 = exp2((_505.y * 17.520000457763672f) + -9.720000267028809f);
                              } else {
                                _536 = 65504.0f;
                              }
                            }
                            do {
                              if (_505.z < 0.155251145362854f) {
                                _550 = ((_505.z + -0.072905533015728f) * 0.09487452358007431f);
                              } else {
                                if ((_505.z >= 0.155251145362854f) && (_505.z < 1.4679962396621704f)) {
                                  _550 = exp2((_505.z * 17.520000457763672f) + -9.720000267028809f);
                                } else {
                                  _550 = 65504.0f;
                                }
                              }
                              _656 = (lerp(_463, _522, fTextureBlendRate2));
                              _657 = (lerp(_464, _536, fTextureBlendRate2));
                              _658 = (lerp(_465, _550, fTextureBlendRate2));
                            } while (false);
                          } while (false);
                        } while (false);
                      } while (false);
                    } while (false);
                  } while (false);
                } else {
                  _656 = _463;
                  _657 = _464;
                  _658 = _465;
                }
              } while (false);
            } while (false);
          } while (false);
        } while (false);
      } while (false);
    } while (false);
  } else {
    if (fTextureBlendRate2 > 0.0f) {
      do {
        if (!(_346 > 0.0078125f)) {
          _572 = ((_346 * 10.540237426757812f) + 0.072905533015728f);
        } else {
          _572 = ((log2(_346) + 9.720000267028809f) * 0.05707762390375137f);
        }
        do {
          if (!(_360 > 0.0078125f)) {
            _582 = ((_360 * 10.540237426757812f) + 0.072905533015728f);
          } else {
            _582 = ((log2(_360) + 9.720000267028809f) * 0.05707762390375137f);
          }
          do {
            if (!(_374 > 0.0078125f)) {
              _592 = ((_374 * 10.540237426757812f) + 0.072905533015728f);
            } else {
              _592 = ((log2(_374) + 9.720000267028809f) * 0.05707762390375137f);
            }
            _600 = tTextureMap2.SampleLevel(TrilinearClamp, float3(((_572 * fOneMinusTextureInverseSize) + fHalfTextureInverseSize), ((_582 * fOneMinusTextureInverseSize) + fHalfTextureInverseSize), ((_592 * fOneMinusTextureInverseSize) + fHalfTextureInverseSize)), 0.0f);
            do {
              if (_600.x < 0.155251145362854f) {
                _617 = ((_600.x + -0.072905533015728f) * 0.09487452358007431f);
              } else {
                if ((_600.x >= 0.155251145362854f) && (_600.x < 1.4679962396621704f)) {
                  _617 = exp2((_600.x * 17.520000457763672f) + -9.720000267028809f);
                } else {
                  _617 = 65504.0f;
                }
              }
              do {
                if (_600.y < 0.155251145362854f) {
                  _631 = ((_600.y + -0.072905533015728f) * 0.09487452358007431f);
                } else {
                  if ((_600.y >= 0.155251145362854f) && (_600.y < 1.4679962396621704f)) {
                    _631 = exp2((_600.y * 17.520000457763672f) + -9.720000267028809f);
                  } else {
                    _631 = 65504.0f;
                  }
                }
                do {
                  if (_600.z < 0.155251145362854f) {
                    _645 = ((_600.z + -0.072905533015728f) * 0.09487452358007431f);
                  } else {
                    if ((_600.z >= 0.155251145362854f) && (_600.z < 1.4679962396621704f)) {
                      _645 = exp2((_600.z * 17.520000457763672f) + -9.720000267028809f);
                    } else {
                      _645 = 65504.0f;
                    }
                  }
                  _656 = (lerp(_346, _617, fTextureBlendRate2));
                  _657 = (lerp(_360, _631, fTextureBlendRate2));
                  _658 = (lerp(_374, _645, fTextureBlendRate2));
                } while (false);
              } while (false);
            } while (false);
          } while (false);
        } while (false);
      } while (false);
    } else {
      _656 = _346;
      _657 = _360;
      _658 = _374;
    }
  }
  _674 = min(max((mad(_658, (fColorMatrix[2].x), mad(_657, (fColorMatrix[1].x), (_656 * (fColorMatrix[0].x)))) + (fColorMatrix[3].x)), 0.0f), 65000.0f);
  _675 = min(max((mad(_658, (fColorMatrix[2].y), mad(_657, (fColorMatrix[1].y), (_656 * (fColorMatrix[0].y)))) + (fColorMatrix[3].y)), 0.0f), 65000.0f);
  _676 = min(max((mad(_658, (fColorMatrix[2].z), mad(_657, (fColorMatrix[1].z), (_656 * (fColorMatrix[0].z)))) + (fColorMatrix[3].z)), 0.0f), 65000.0f);
#endif
  _679 = isfinite(max(max(_674, _675), _676));
  _680 = select(_679, _674, 1.0f);
  _681 = select(_679, _675, 1.0f);
  _682 = select(_679, _676, 1.0f);
#if 0  // Original tonemapping path.
  if (tonemapParam_isHDRMode == 0.0f) {
    _690 = invLinearBegin * _680;
    do {
      _698 = 1.0f;
      if (_680 < linearBegin) {
        _698 = ((_690 * _690) * (3.0f - (_690 * 2.0f)));
      }
      _699 = invLinearBegin * _681;
      do {
        _707 = 1.0f;
        if (_681 < linearBegin) {
          _707 = ((_699 * _699) * (3.0f - (_699 * 2.0f)));
        }
        _708 = invLinearBegin * _682;
        do {
          _716 = 1.0f;
          if (_682 < linearBegin) {
            _716 = ((_708 * _708) * (3.0f - (_708 * 2.0f)));
          }
          _725 = select((_680 < linearStart), 0.0f, 1.0f);
          _726 = select((_681 < linearStart), 0.0f, 1.0f);
          _727 = select((_682 < linearStart), 0.0f, 1.0f);
          _787 = (((((contrast * _680) + madLinearStartContrastFactor) * (_698 - _725)) + (((pow(_690, toe)) * (1.0f - _698)) * linearBegin)) + ((maxNit - (exp2((contrastFactor * _680) + mulLinearStartContrastFactor) * displayMaxNitSubContrastFactor)) * _725));
          _788 = (((((contrast * _681) + madLinearStartContrastFactor) * (_707 - _726)) + (((pow(_699, toe)) * (1.0f - _707)) * linearBegin)) + ((maxNit - (exp2((contrastFactor * _681) + mulLinearStartContrastFactor) * displayMaxNitSubContrastFactor)) * _726));
          _789 = (((((contrast * _682) + madLinearStartContrastFactor) * (_716 - _727)) + (((pow(_708, toe)) * (1.0f - _716)) * linearBegin)) + ((maxNit - (exp2((contrastFactor * _682) + mulLinearStartContrastFactor) * displayMaxNitSubContrastFactor)) * _727));
        } while (false);
      } while (false);
    } while (false);
  } else {
    _787 = _680;
    _788 = _681;
    _789 = _682;
  }
#endif
  CustomTonemapParam params;
  params.invLinearBegin = invLinearBegin;
  params.linearBegin = linearBegin;
  params.linearStart = linearStart;
  params.contrast = contrast;
  params.linearLength = linearLength;
  params.toe = toe;
  params.maxNit = maxNit;
  params.displayMaxNitSubContrastFactor = displayMaxNitSubContrastFactor;
  params.contrastFactor = contrastFactor;
  params.mulLinearStartContrastFactor = mulLinearStartContrastFactor;
  params.madLinearStartContrastFactor = madLinearStartContrastFactor;
  SV_Target.xyz = cbControl_CASEncodeScale * CustomTonemap(
      float3(_680, _681, _682), params, tonemapParam_isHDRMode == 0.0f);
  SV_Target.w = 0.0f;
  return SV_Target;
}