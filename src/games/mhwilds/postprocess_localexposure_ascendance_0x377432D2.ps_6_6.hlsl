#define USE_LOCALEXPOSURE_HDR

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

struct RadialBlurComputeResult {
  float computeAlpha;
};


Texture2D<float> ReadonlyDepth : register(t0);

Texture2D<float4> RE_POSTPROCESS_Color : register(t1);

ByteAddressBuffer WhitePtSrv : register(t2);

Texture3D<float2> BilateralLuminanceSRV : register(t3);

Texture2D<float> BlurredLuminanceSRV : register(t4);

Texture2D<float> tFilterTempMap1 : register(t5);

Texture3D<float> tVolumeMap : register(t6);

Texture2D<float2> HazeNoiseResult : register(t7);

StructuredBuffer<RadialBlurComputeResult> ComputeResultSRV : register(t8);

Texture3D<float4> tTextureMap0 : register(t9);

Texture3D<float4> tTextureMap1 : register(t10);

Texture3D<float4> tTextureMap2 : register(t11);

Texture2D<float4> ImagePlameBase : register(t12);

Texture2D<float> ImagePlameAlpha : register(t13);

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

SamplerState PointClamp : register(s1, space32);

SamplerState BilinearWrap : register(s4, space32);

SamplerState BilinearClamp : register(s5, space32);

SamplerState BilinearBorder : register(s6, space32);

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
  bool _44;
  bool _50;
  bool _56;
  float _105;
  float _250;
  float _251;
  float _273;
  float _393;
  float _394;
  float _402;
  float _403;
  float _421;
  float _799;
  float _800;
  float _822;
  float _942;
  float _943;
  float _951;
  float _952;
  float _970;
  float _1049;
  float _1214;
  float _1215;
  float _1239;
  float _1359;
  float _1360;
  float _1366;
  float _1367;
  float _1387;
  float _1442;
  float _1443;
  float _1444;
  float _1449;
  float _1450;
  float _1451;
  float _1452;
  float _1453;
  float _1454;
  float _1455;
  float _1456;
  float _1457;
  float _1532;
  float _2135;
  float _2136;
  float _2137;
  float _2175;
  float _2176;
  float _2177;
  float _2188;
  float _2189;
  float _2190;
  float _2248;
  float _2269;
  float _2289;
  float _2297;
  float _2298;
  float _2299;
  float _2336;
  float _2352;
  float _2368;
  float _2396;
  float _2397;
  float _2398;
  float _2433;
  float _2443;
  float _2453;
  float _2479;
  float _2493;
  float _2507;
  float _2518;
  float _2527;
  float _2536;
  float _2561;
  float _2575;
  float _2589;
  float _2610;
  float _2620;
  float _2630;
  float _2655;
  float _2669;
  float _2683;
  float _2705;
  float _2715;
  float _2725;
  float _2750;
  float _2764;
  float _2778;
  float _2789;
  float _2790;
  float _2791;
  float _2808;
  float _2809;
  float _2810;
  float _2854;
  float _2855;
  float _2856;
  float _2902;
  float _2914;
  float _2926;
  float _2937;
  float _2938;
  float _2939;
  float _2955;
  float _2964;
  float _2973;
  float _3044;
  float _3045;
  float _3046;
  bool _58;
  float _66;
  float _67;
  float _68;
  float _72;
  float _77;
  float _88;
  float _90;
  float _92;
  float _100;
  float _107;
  float _108;
  float _125;
  float _126;
  float _127;
  float _130;
  float _131;
  float _132;
  float _133;
  float _134;
  float2 _144;
  bool _156;
  float _160;
  float _167;
  float _175;
  float _176;
  float _213;
  float _215;
  float _223;
  float _224;
  float _225;
  float _263;
  float _274;
  float _281;
  float _304;
  float _305;
  float _306;
  float _315;
  float _316;
  float _317;
  float _325;
  float _326;
  float _327;
  float _335;
  float _336;
  float _337;
  float _345;
  float _346;
  float _347;
  float _379;
  float _380;
  float4 _406;
  int _418;
  float _422;
  float _433;
  float2 _441;
  float _445;
  float _449;
  float _455;
  float _456;
  float _459;
  float _471;
  float _494;
  float _496;
  float _497;
  float _506;
  float _507;
  float _511;
  float _522;
  float _534;
  float4 _539;
  float _548;
  float4 _553;
  float _562;
  float _573;
  float4 _578;
  float _586;
  float4 _591;
  float _606;
  float _618;
  float _626;
  float _632;
  float _634;
  float _641;
  float _666;
  float _670;
  float _671;
  float _674;
  float _678;
  float _680;
  float _683;
  float _684;
  float _685;
  float2 _693;
  bool _705;
  float _709;
  float _716;
  float _724;
  float _725;
  float _762;
  float _764;
  float _772;
  float _773;
  float _774;
  float _812;
  float _823;
  float _830;
  float _853;
  float _854;
  float _855;
  float _864;
  float _865;
  float _866;
  float _874;
  float _875;
  float _876;
  float _884;
  float _885;
  float _886;
  float _894;
  float _895;
  float _896;
  float _928;
  float _929;
  float4 _955;
  int _967;
  float _971;
  float _982;
  float2 _991;
  float _995;
  float _999;
  float _1005;
  float _1006;
  float _1009;
  float _1021;
  float _1029;
  float _1030;
  float4 _1034;
  int _1046;
  float _1050;
  float _1061;
  float2 _1069;
  float _1073;
  float _1077;
  float _1083;
  float _1084;
  float _1087;
  float _1099;
  float2 _1110;
  bool _1120;
  float _1124;
  float _1131;
  float _1139;
  float _1140;
  float _1177;
  float _1179;
  float _1187;
  float _1188;
  float _1189;
  float _1229;
  float _1240;
  float _1247;
  float _1270;
  float _1271;
  float _1272;
  float _1281;
  float _1282;
  float _1283;
  float _1291;
  float _1292;
  float _1293;
  float _1301;
  float _1302;
  float _1303;
  float _1311;
  float _1312;
  float _1313;
  float _1345;
  float _1346;
  float _1368;
  float _1369;
  float4 _1372;
  int _1384;
  float _1388;
  float _1399;
  float2 _1407;
  float _1411;
  float _1415;
  float _1421;
  float _1422;
  float _1425;
  float _1437;
  float _1478;
  float _1481;
  float _1485;
  float _1488;
  float _1494;
  float _1495;
  float _1497;
  float _1499;
  float _1502;
  float _1505;
  float _1510;
  uint _1519;
  uint _1523;
  uint _1526;
  float _1538;
  float _1539;
  float _1548;
  float _1549;
  float _1551;
  float _1560;
  float _1561;
  float _1562;
  float _1571;
  float _1572;
  float _1573;
  float _1582;
  float _1583;
  float _1584;
  float _1593;
  float _1594;
  float _1595;
  float _1604;
  float _1605;
  float _1606;
  float _1615;
  float _1616;
  float _1617;
  float _1626;
  float _1627;
  float _1628;
  float _1637;
  float _1638;
  float _1640;
  float _1641;
  float _1645;
  float4 _1651;
  float _1655;
  float _1656;
  float _1659;
  float4 _1666;
  float _1673;
  float _1674;
  float _1677;
  float4 _1684;
  float _1691;
  float _1692;
  float _1695;
  float4 _1702;
  float _1709;
  float _1710;
  float _1713;
  float4 _1720;
  float _1727;
  float _1728;
  float _1731;
  float4 _1738;
  float _1745;
  float _1746;
  float _1749;
  float4 _1756;
  float _1763;
  float _1764;
  float _1767;
  float4 _1774;
  float _1781;
  float _1782;
  float _1785;
  float4 _1792;
  float _1800;
  float _1801;
  float _1802;
  float _1803;
  float _1804;
  float _1805;
  float _1806;
  float _1807;
  float _1808;
  float _1809;
  float _1810;
  float _1811;
  float _1812;
  float _1813;
  float _1814;
  float _1815;
  float _1816;
  float _1817;
  float _1818;
  float _1819;
  float _1823;
  float _1827;
  float _1828;
  float _1831;
  float _1835;
  float4 _1844;
  float _1850;
  float _1854;
  float _1855;
  float _1858;
  float4 _1869;
  float _1878;
  float _1882;
  float _1883;
  float _1886;
  float4 _1897;
  float _1906;
  float _1910;
  float _1911;
  float _1914;
  float4 _1925;
  float _1934;
  float _1938;
  float _1939;
  float _1942;
  float4 _1953;
  float _1962;
  float _1966;
  float _1967;
  float _1970;
  float4 _1981;
  float _1990;
  float _1994;
  float _1995;
  float _1998;
  float4 _2009;
  float _2018;
  float _2022;
  float _2023;
  float _2026;
  float4 _2037;
  float _2046;
  float _2050;
  float _2051;
  float _2054;
  float4 _2065;
  float4 _2074;
  float4 _2078;
  float4 _2085;
  float4 _2092;
  float4 _2099;
  float4 _2106;
  float4 _2113;
  float4 _2120;
  float4 _2127;
  float _2147;
  float _2148;
  float _2149;
  float _2158;
  float _2164;
  float _2205;
  float _2208;
  float _2211;
  float _2217;
  float _2223;
  float _2224;
  float _2225;
  float _2226;
  float _2236;
  float _2257;
  float _2277;
  float _2316;
  float _2318;
  float _2322;
  int _2327;
  uint _2328;
  float _2338;
  int _2342;
  uint _2343;
  float _2354;
  int _2358;
  uint _2359;
  float _2369;
  float _2370;
  float _2371;
  float _2385;
  bool _2424;
  bool _2434;
  bool _2444;
  float4 _2462;
  float4 _2544;
  float _2596;
  float _2597;
  float _2598;
  float4 _2638;
  float4 _2733;
  float _2811;
  float _2812;
  float _2813;
  bool _2816;
  float _2817;
  float _2818;
  float _2819;
  float _2871;
  float _2872;
  float4 _2875;
  float _2880;
  float _2881;
  float _2882;
  float _2890;
  float _2947;
  float _2956;
  float _2965;
  float _2982;
  float _2983;
  float _2984;
  _44 = ((cPassEnabled & 1) == 0);
  if (!(_44)) {
    _50 = (distortionType == 0);
  } else {
    _50 = false;
  }
  if (!(_44)) {
    _56 = ((distortionType == 1) && (CUSTOM_LENS_DISTORTION == 1));
  } else {
    _56 = false;
  }
  _58 = ((cPassEnabled & 64) != 0);
  [branch]
  if (film_aspect == 0.0f) {
    _66 = Kerare.x / Kerare.w;
    _67 = Kerare.y / Kerare.w;
    _68 = Kerare.z / Kerare.w;
    _72 = abs(rsqrt(dot(float3(_66, _67, _68), float3(_66, _67, _68))) * _68);
    _77 = _72 * _72;
    _105 = ((_77 * _77) * (1.0f - saturate((kerare_scale * _72) + kerare_offset)));
  } else {
    _88 = ((screenInverseSize.y * SV_Position.y) + -0.5f) * 2.0f;
    _90 = (film_aspect * 2.0f) * ((screenInverseSize.x * SV_Position.x) + -0.5f);
    _92 = sqrt(dot(float2(_90, _88), float2(_90, _88)));
    _100 = (_92 * _92) + 1.0f;
    _105 = ((1.0f / (_100 * _100)) * (1.0f - saturate((kerare_scale * (1.0f / (_92 + 1.0f))) + kerare_offset)));
  }
  _107 = saturate(_105 + kerare_brightness);
  CustomVignette(_107);
  _108 = _107 * Exposure;
  float custom_highlight_contrast = lerp(1.0f, LEHighlightContrast, CUSTOM_LOCAL_EXPOSURE_HIGHLIGHTS);
  float custom_shadow_contrast = lerp(1.0f, LEShadowContrast, CUSTOM_LOCAL_EXPOSURE_SHADOWS);
  float custom_middle_grey_log = lerp(log2(0.18f), LEMiddleGreyLog, CUSTOM_LOCAL_EXPOSURE_MID_GREY);
  float custom_detail_strength = lerp(1.0f, LEDetailStrength, CUSTOM_LOCAL_EXPOSURE_DETAIL);
  if (_50) {
    _125 = (screenInverseSize.x * SV_Position.x) + -0.5f;
    _126 = (screenInverseSize.y * SV_Position.y) + -0.5f;
    _127 = dot(float2(_125, _126), float2(_125, _126));
    _130 = ((_127 * fDistortionCoef) + 1.0f) * fCorrectCoef;
    _131 = _130 * _125;
    _132 = _130 * _126;
    _133 = _131 + 0.5f;
    _134 = _132 + 0.5f;
    if (aberrationEnable == 0) {
      do {
        _402 = _133;
        _403 = _134;
        if (_58) {
          if (!(fHazeFilterReductionResolution == 0)) {
            _144 = HazeNoiseResult.Sample(BilinearWrap, float2(_133, _134));
            _402 = ((fHazeFilterScale * _144.x) + _133);
            _403 = ((fHazeFilterScale * _144.y) + _134);
          } else {
            _156 = ((fHazeFilterAttribute & 2) != 0);
            _160 = tFilterTempMap1.Sample(BilinearWrap, float2(_133, _134));
            do {
              if (_156) {
                _167 = ReadonlyDepth.SampleLevel(PointClamp, float2(_133, _134), 0.0f);
                _175 = (((_133 * 2.0f) * screenSize.x) * screenInverseSize.x) + -1.0f;
                _176 = 1.0f - (((_134 * 2.0f) * screenSize.y) * screenInverseSize.y);
                _213 = 1.0f / (mad(_167.x, (viewProjInvMat[2].w), mad(_176, (viewProjInvMat[1].w), (_175 * (viewProjInvMat[0].w)))) + (viewProjInvMat[3].w));
                _215 = _213 * (mad(_167.x, (viewProjInvMat[2].y), mad(_176, (viewProjInvMat[1].y), (_175 * (viewProjInvMat[0].y)))) + (viewProjInvMat[3].y));
                _223 = (_213 * (mad(_167.x, (viewProjInvMat[2].x), mad(_176, (viewProjInvMat[1].x), (_175 * (viewProjInvMat[0].x)))) + (viewProjInvMat[3].x))) - (transposeViewInvMat[0].w);
                _224 = _215 - (transposeViewInvMat[1].w);
                _225 = (_213 * (mad(_167.x, (viewProjInvMat[2].z), mad(_176, (viewProjInvMat[1].z), (_175 * (viewProjInvMat[0].z)))) + (viewProjInvMat[3].z))) - (transposeViewInvMat[2].w);
                _250 = saturate(_160.x * max(((sqrt(((_224 * _224) + (_223 * _223)) + (_225 * _225)) - fHazeFilterStart) * fHazeFilterInverseRange), ((_215 - fHazeFilterHeightStart) * fHazeFilterHeightInverseRange)));
                _251 = _167.x;
              } else {
                _250 = select(((fHazeFilterAttribute & 1) != 0), (1.0f - _160.x), _160.x);
                _251 = 0.0f;
              }
              do {
                _273 = 1.0f;
                if (!((fHazeFilterAttribute & 4) == 0)) {
                  _263 = 0.5f / fHazeFilterBorder;
                  _273 = (1.0f - saturate(max(((_263 * min(max((abs(_131) - fHazeFilterBorder), 0.0f), 1.0f)) * fHazeFilterBorderFade), ((_263 * min(max((abs(_132) - fHazeFilterBorder), 0.0f), 1.0f)) * fHazeFilterBorderFade))));
                }
                _274 = _273 * _250;
                do {
                  _393 = 0.0f;
                  _394 = 0.0f;
                  if (_274 > 9.999999747378752e-06f) {
                    _281 = -0.0f - _134;
                    _304 = fHazeFilterUVWOffset.w * mad(-1.0f, (transposeViewInvMat[0].z), mad(_281, (transposeViewInvMat[0].y), ((transposeViewInvMat[0].x) * _133)));
                    _305 = fHazeFilterUVWOffset.w * mad(-1.0f, (transposeViewInvMat[1].z), mad(_281, (transposeViewInvMat[1].y), ((transposeViewInvMat[1].x) * _133)));
                    _306 = fHazeFilterUVWOffset.w * mad(-1.0f, (transposeViewInvMat[2].z), mad(_281, (transposeViewInvMat[2].y), ((transposeViewInvMat[2].x) * _133)));
                    _315 = _304 * 2.0f;
                    _316 = _305 * 2.0f;
                    _317 = _306 * 2.0f;
                    _325 = _304 * 4.0f;
                    _326 = _305 * 4.0f;
                    _327 = _306 * 4.0f;
                    _335 = _304 * 8.0f;
                    _336 = _305 * 8.0f;
                    _337 = _306 * 8.0f;
                    _345 = fHazeFilterUVWOffset.x + 0.5f;
                    _346 = fHazeFilterUVWOffset.y + 0.5f;
                    _347 = fHazeFilterUVWOffset.z + 0.5f;
                    _379 = ((((((((tVolumeMap.Sample(BilinearWrap, float3((_315 + fHazeFilterUVWOffset.x), (_316 + fHazeFilterUVWOffset.y), (_317 + fHazeFilterUVWOffset.z)))).x) * 0.25f) + (((tVolumeMap.Sample(BilinearWrap, float3((_304 + fHazeFilterUVWOffset.x), (_305 + fHazeFilterUVWOffset.y), (_306 + fHazeFilterUVWOffset.z)))).x) * 0.5f)) + (((tVolumeMap.Sample(BilinearWrap, float3((_325 + fHazeFilterUVWOffset.x), (_326 + fHazeFilterUVWOffset.y), (_327 + fHazeFilterUVWOffset.z)))).x) * 0.125f)) + (((tVolumeMap.Sample(BilinearWrap, float3((_335 + fHazeFilterUVWOffset.x), (_336 + fHazeFilterUVWOffset.y), (_337 + fHazeFilterUVWOffset.z)))).x) * 0.0625f)) * 2.0f) + -1.0f) * _274;
                    _380 = ((((((((tVolumeMap.Sample(BilinearWrap, float3((_315 + _345), (_316 + _346), (_317 + _347)))).x) * 0.25f) + (((tVolumeMap.Sample(BilinearWrap, float3((_304 + _345), (_305 + _346), (_306 + _347)))).x) * 0.5f)) + (((tVolumeMap.Sample(BilinearWrap, float3((_325 + _345), (_326 + _346), (_327 + _347)))).x) * 0.125f)) + (((tVolumeMap.Sample(BilinearWrap, float3((_335 + _345), (_336 + _346), (_337 + _347)))).x) * 0.0625f)) * 2.0f) + -1.0f) * _274;
                    if (_156) {
                      if ((((ReadonlyDepth.Sample(BilinearWrap, float2((_379 + _133), (_380 + _134)))).x) - _251) < fHazeFilterDepthDiffBias) {
                        _393 = _379;
                        _394 = _380;
                      } else {
                        _393 = 0.0f;
                        _394 = 0.0f;
                      }
                    } else {
                      _393 = _379;
                      _394 = _380;
                    }
                  }
                  _402 = ((fHazeFilterScale * _393) + _133);
                  _403 = ((fHazeFilterScale * _394) + _134);
                } while (false);
              } while (false);
            } while (false);
          }
        }
        _406 = RE_POSTPROCESS_Color.Sample(BilinearClamp, float2(_402, _403));
        do {
          _421 = 1.0f;
          if (!(useAutoExposure == 0)) {
            _418 = asint(WhitePtSrv.Load(16));
            _421 = asfloat(_418);
          }
          _422 = _421 * exposureAdjustment;
          _433 = log2(dot(float3(((_422 * _406.x) * rangeDecompress), ((_422 * _406.y) * rangeDecompress), ((_422 * _406.z) * rangeDecompress)), float3(0.2125999927520752f, 0.7152000069618225f, 0.0722000002861023f)) + 9.999999747378752e-06f);
          _441 = BilateralLuminanceSRV.SampleLevel(BilinearClamp, float3(_402, _403, ((LEBilateralGridBias + -0.0078125f) + (LEBilateralGridScale * _433))), 0.0f);
          _445 = BlurredLuminanceSRV.SampleLevel(BilinearClamp, float2(_402, _403), 0.0f);
          _449 = select((_441.y >= 9.999999747378752e-06f), (_441.x / _441.y), _445.x);
          _455 = (LEPreExposureLog + _449) + ((_445.x - _449) * 0.6000000238418579f);
          _456 = LEPreExposureLog + _433;
          _459 = _455 - custom_middle_grey_log;
          _471 = exp2((((select((_459 > 0.0f), custom_highlight_contrast, custom_shadow_contrast) * _459) - _456) + custom_middle_grey_log) + (custom_detail_strength * (_456 - _455)));
          _1449 = ((_406.x * _108) * _471);
          _1450 = ((_406.y * _108) * _471);
          _1451 = ((_406.z * _108) * _471);
          _1452 = fDistortionCoef;
          _1453 = 0.0f;
          _1454 = 0.0f;
          _1455 = 0.0f;
          _1456 = 0.0f;
          _1457 = fCorrectCoef;
        } while (false);
      } while (false);
    } else {
      _494 = ((saturate((sqrt((_125 * _125) + (_126 * _126)) - fGradationStartOffset) / (fGradationEndOffset - fGradationStartOffset)) * (1.0f - fRefractionCenterRate)) + fRefractionCenterRate) * fRefraction;
      _496 = _125 * fCorrectCoef;
      _497 = _126 * fCorrectCoef;
      if (!(aberrationBlurEnable == 0)) {
        _506 = (fBlurNoisePower * 0.125f) * frac(frac(dot(float2(SV_Position.x, SV_Position.y), float2(0.0671105608344078f, 0.005837149918079376f))) * 52.98291778564453f);
        _507 = _494 * 2.0f;
        _511 = (((_507 * _506) + _127) * fDistortionCoef) + 1.0f;
        _522 = (((_507 * (_506 + 0.125f)) + _127) * fDistortionCoef) + 1.0f;
        _534 = (((_507 * (_506 + 0.25f)) + _127) * fDistortionCoef) + 1.0f;
        _539 = RE_POSTPROCESS_Color.Sample(BilinearClamp, float2(((_496 * _534) + 0.5f), ((_497 * _534) + 0.5f)));
        _548 = (((_507 * (_506 + 0.375f)) + _127) * fDistortionCoef) + 1.0f;
        _553 = RE_POSTPROCESS_Color.Sample(BilinearClamp, float2(((_496 * _548) + 0.5f), ((_497 * _548) + 0.5f)));
        _562 = (((_507 * (_506 + 0.5f)) + _127) * fDistortionCoef) + 1.0f;
        _573 = (((_507 * (_506 + 0.625f)) + _127) * fDistortionCoef) + 1.0f;
        _578 = RE_POSTPROCESS_Color.Sample(BilinearClamp, float2(((_496 * _573) + 0.5f), ((_497 * _573) + 0.5f)));
        _586 = (((_507 * (_506 + 0.75f)) + _127) * fDistortionCoef) + 1.0f;
        _591 = RE_POSTPROCESS_Color.Sample(BilinearClamp, float2(((_496 * _586) + 0.5f), ((_497 * _586) + 0.5f)));
        _606 = (((_507 * (_506 + 0.875f)) + _127) * fDistortionCoef) + 1.0f;
        _618 = (((_507 * (_506 + 1.0f)) + _127) * fDistortionCoef) + 1.0f;
        _626 = _108 * 0.3199999928474426f;
        _1449 = (_626 * ((((((float4)(RE_POSTPROCESS_Color.Sample(BilinearClamp, float2(((_496 * _522) + 0.5f), ((_497 * _522) + 0.5f))))).x) + (((float4)(RE_POSTPROCESS_Color.Sample(BilinearClamp, float2(((_496 * _511) + 0.5f), ((_497 * _511) + 0.5f))))).x)) + (_539.x * 0.75f)) + (_553.x * 0.375f)));
        _1450 = ((_108 * 0.3636363744735718f) * ((((_578.y + _553.y) * 0.625f) + (((float4)(RE_POSTPROCESS_Color.Sample(BilinearClamp, float2(((_496 * _562) + 0.5f), ((_497 * _562) + 0.5f))))).y)) + ((_591.y + _539.y) * 0.25f)));
        _1451 = (_626 * ((((_591.z * 0.75f) + (_578.z * 0.375f)) + (((float4)(RE_POSTPROCESS_Color.Sample(BilinearClamp, float2(((_496 * _606) + 0.5f), ((_497 * _606) + 0.5f))))).z)) + (((float4)(RE_POSTPROCESS_Color.Sample(BilinearClamp, float2(((_496 * _618) + 0.5f), ((_497 * _618) + 0.5f))))).z)));
        _1452 = fDistortionCoef;
        _1453 = 0.0f;
        _1454 = 0.0f;
        _1455 = 0.0f;
        _1456 = 0.0f;
        _1457 = fCorrectCoef;
      } else {
        _632 = _494 + _127;
        _634 = (_632 * fDistortionCoef) + 1.0f;
        _641 = ((_632 + _494) * fDistortionCoef) + 1.0f;
        _1449 = ((((float4)(RE_POSTPROCESS_Color.Sample(BilinearClamp, float2(_133, _134)))).x) * _108);
        _1450 = ((((float4)(RE_POSTPROCESS_Color.Sample(BilinearClamp, float2(((_496 * _634) + 0.5f), ((_497 * _634) + 0.5f))))).y) * _108);
        _1451 = ((((float4)(RE_POSTPROCESS_Color.Sample(BilinearClamp, float2(((_496 * _641) + 0.5f), ((_497 * _641) + 0.5f))))).z) * _108);
        _1452 = fDistortionCoef;
        _1453 = 0.0f;
        _1454 = 0.0f;
        _1455 = 0.0f;
        _1456 = 0.0f;
        _1457 = fCorrectCoef;
      }
    }
  } else {
    if (_56) {
      _666 = ((SV_Position.x * 2.0f) * screenInverseSize.x) + -1.0f;
      _670 = sqrt((_666 * _666) + 1.0f);
      _671 = 1.0f / _670;
      _674 = (_670 * fOptimizedParam.z) * (_671 + fOptimizedParam.x);
      _678 = fOptimizedParam.w * 0.5f;
      _680 = (_678 * _666) * _674;
      _683 = ((_678 * (((SV_Position.y * 2.0f) * screenInverseSize.y) + -1.0f)) * (((_671 + -1.0f) * fOptimizedParam.y) + 1.0f)) * _674;
      _684 = _680 + 0.5f;
      _685 = _683 + 0.5f;
      do {
        _951 = _684;
        _952 = _685;
        if (_58) {
          if (!(fHazeFilterReductionResolution == 0)) {
            _693 = HazeNoiseResult.Sample(BilinearWrap, float2(_684, _685));
            _951 = ((fHazeFilterScale * _693.x) + _684);
            _952 = ((fHazeFilterScale * _693.y) + _685);
          } else {
            _705 = ((fHazeFilterAttribute & 2) != 0);
            _709 = tFilterTempMap1.Sample(BilinearWrap, float2(_684, _685));
            do {
              if (_705) {
                _716 = ReadonlyDepth.SampleLevel(PointClamp, float2(_684, _685), 0.0f);
                _724 = (((_684 * 2.0f) * screenSize.x) * screenInverseSize.x) + -1.0f;
                _725 = 1.0f - (((_685 * 2.0f) * screenSize.y) * screenInverseSize.y);
                _762 = 1.0f / (mad(_716.x, (viewProjInvMat[2].w), mad(_725, (viewProjInvMat[1].w), (_724 * (viewProjInvMat[0].w)))) + (viewProjInvMat[3].w));
                _764 = _762 * (mad(_716.x, (viewProjInvMat[2].y), mad(_725, (viewProjInvMat[1].y), (_724 * (viewProjInvMat[0].y)))) + (viewProjInvMat[3].y));
                _772 = (_762 * (mad(_716.x, (viewProjInvMat[2].x), mad(_725, (viewProjInvMat[1].x), (_724 * (viewProjInvMat[0].x)))) + (viewProjInvMat[3].x))) - (transposeViewInvMat[0].w);
                _773 = _764 - (transposeViewInvMat[1].w);
                _774 = (_762 * (mad(_716.x, (viewProjInvMat[2].z), mad(_725, (viewProjInvMat[1].z), (_724 * (viewProjInvMat[0].z)))) + (viewProjInvMat[3].z))) - (transposeViewInvMat[2].w);
                _799 = saturate(_709.x * max(((sqrt(((_773 * _773) + (_772 * _772)) + (_774 * _774)) - fHazeFilterStart) * fHazeFilterInverseRange), ((_764 - fHazeFilterHeightStart) * fHazeFilterHeightInverseRange)));
                _800 = _716.x;
              } else {
                _799 = select(((fHazeFilterAttribute & 1) != 0), (1.0f - _709.x), _709.x);
                _800 = 0.0f;
              }
              do {
                _822 = 1.0f;
                if (!((fHazeFilterAttribute & 4) == 0)) {
                  _812 = 0.5f / fHazeFilterBorder;
                  _822 = (1.0f - saturate(max(((_812 * min(max((abs(_680) - fHazeFilterBorder), 0.0f), 1.0f)) * fHazeFilterBorderFade), ((_812 * min(max((abs(_683) - fHazeFilterBorder), 0.0f), 1.0f)) * fHazeFilterBorderFade))));
                }
                _823 = _822 * _799;
                do {
                  _942 = 0.0f;
                  _943 = 0.0f;
                  if (_823 > 9.999999747378752e-06f) {
                    _830 = -0.0f - _685;
                    _853 = fHazeFilterUVWOffset.w * mad(-1.0f, (transposeViewInvMat[0].z), mad(_830, (transposeViewInvMat[0].y), ((transposeViewInvMat[0].x) * _684)));
                    _854 = fHazeFilterUVWOffset.w * mad(-1.0f, (transposeViewInvMat[1].z), mad(_830, (transposeViewInvMat[1].y), ((transposeViewInvMat[1].x) * _684)));
                    _855 = fHazeFilterUVWOffset.w * mad(-1.0f, (transposeViewInvMat[2].z), mad(_830, (transposeViewInvMat[2].y), ((transposeViewInvMat[2].x) * _684)));
                    _864 = _853 * 2.0f;
                    _865 = _854 * 2.0f;
                    _866 = _855 * 2.0f;
                    _874 = _853 * 4.0f;
                    _875 = _854 * 4.0f;
                    _876 = _855 * 4.0f;
                    _884 = _853 * 8.0f;
                    _885 = _854 * 8.0f;
                    _886 = _855 * 8.0f;
                    _894 = fHazeFilterUVWOffset.x + 0.5f;
                    _895 = fHazeFilterUVWOffset.y + 0.5f;
                    _896 = fHazeFilterUVWOffset.z + 0.5f;
                    _928 = ((((((((tVolumeMap.Sample(BilinearWrap, float3((_864 + fHazeFilterUVWOffset.x), (_865 + fHazeFilterUVWOffset.y), (_866 + fHazeFilterUVWOffset.z)))).x) * 0.25f) + (((tVolumeMap.Sample(BilinearWrap, float3((_853 + fHazeFilterUVWOffset.x), (_854 + fHazeFilterUVWOffset.y), (_855 + fHazeFilterUVWOffset.z)))).x) * 0.5f)) + (((tVolumeMap.Sample(BilinearWrap, float3((_874 + fHazeFilterUVWOffset.x), (_875 + fHazeFilterUVWOffset.y), (_876 + fHazeFilterUVWOffset.z)))).x) * 0.125f)) + (((tVolumeMap.Sample(BilinearWrap, float3((_884 + fHazeFilterUVWOffset.x), (_885 + fHazeFilterUVWOffset.y), (_886 + fHazeFilterUVWOffset.z)))).x) * 0.0625f)) * 2.0f) + -1.0f) * _823;
                    _929 = ((((((((tVolumeMap.Sample(BilinearWrap, float3((_864 + _894), (_865 + _895), (_866 + _896)))).x) * 0.25f) + (((tVolumeMap.Sample(BilinearWrap, float3((_853 + _894), (_854 + _895), (_855 + _896)))).x) * 0.5f)) + (((tVolumeMap.Sample(BilinearWrap, float3((_874 + _894), (_875 + _895), (_876 + _896)))).x) * 0.125f)) + (((tVolumeMap.Sample(BilinearWrap, float3((_884 + _894), (_885 + _895), (_886 + _896)))).x) * 0.0625f)) * 2.0f) + -1.0f) * _823;
                    if (_705) {
                      if ((((ReadonlyDepth.Sample(BilinearWrap, float2((_928 + _684), (_929 + _685)))).x) - _800) < fHazeFilterDepthDiffBias) {
                        _942 = _928;
                        _943 = _929;
                      } else {
                        _942 = 0.0f;
                        _943 = 0.0f;
                      }
                    } else {
                      _942 = _928;
                      _943 = _929;
                    }
                  }
                  _951 = ((fHazeFilterScale * _942) + _684);
                  _952 = ((fHazeFilterScale * _943) + _685);
                } while (false);
              } while (false);
            } while (false);
          }
        }
        _955 = RE_POSTPROCESS_Color.Sample(BilinearBorder, float2(_951, _952));
        do {
          _970 = 1.0f;
          if (!(useAutoExposure == 0)) {
            _967 = asint(WhitePtSrv.Load(16));
            _970 = asfloat(_967);
          }
          _971 = _970 * exposureAdjustment;
          _982 = log2(dot(float3(((_971 * _955.x) * rangeDecompress), ((_971 * _955.y) * rangeDecompress), ((_971 * _955.z) * rangeDecompress)), float3(0.2125999927520752f, 0.7152000069618225f, 0.0722000002861023f)) + 9.999999747378752e-06f);
          _991 = BilateralLuminanceSRV.SampleLevel(BilinearClamp, float3(_951, _952, ((LEBilateralGridBias + -0.0078125f) + (LEBilateralGridScale * _982))), 0.0f);
          _995 = BlurredLuminanceSRV.SampleLevel(BilinearClamp, float2(_951, _952), 0.0f);
          _999 = select((_991.y >= 9.999999747378752e-06f), (_991.x / _991.y), _995.x);
          _1005 = (LEPreExposureLog + _999) + ((_995.x - _999) * 0.6000000238418579f);
          _1006 = LEPreExposureLog + _982;
          _1009 = _1005 - custom_middle_grey_log;
          _1021 = exp2((((select((_1009 > 0.0f), custom_highlight_contrast, custom_shadow_contrast) * _1009) - _1006) + custom_middle_grey_log) + (custom_detail_strength * (_1006 - _1005)));
          _1449 = ((_955.x * _108) * _1021);
          _1450 = ((_955.y * _108) * _1021);
          _1451 = ((_955.z * _108) * _1021);
          _1452 = 0.0f;
          _1453 = fOptimizedParam.x;
          _1454 = fOptimizedParam.y;
          _1455 = fOptimizedParam.z;
          _1456 = fOptimizedParam.w;
          _1457 = 1.0f;
        } while (false);
      } while (false);
    } else {
      _1029 = screenInverseSize.x * SV_Position.x;
      _1030 = screenInverseSize.y * SV_Position.y;
      do {
        if (!(_58)) {
          _1034 = RE_POSTPROCESS_Color.Sample(BilinearClamp, float2(_1029, _1030));
          do {
            _1049 = 1.0f;
            if (!(useAutoExposure == 0)) {
              _1046 = asint(WhitePtSrv.Load(16));
              _1049 = asfloat(_1046);
            }
            _1050 = _1049 * exposureAdjustment;
            _1061 = log2(dot(float3(((_1050 * _1034.x) * rangeDecompress), ((_1050 * _1034.y) * rangeDecompress), ((_1050 * _1034.z) * rangeDecompress)), float3(0.2125999927520752f, 0.7152000069618225f, 0.0722000002861023f)) + 9.999999747378752e-06f);
            _1069 = BilateralLuminanceSRV.SampleLevel(BilinearClamp, float3(_1029, _1030, ((LEBilateralGridBias + -0.0078125f) + (LEBilateralGridScale * _1061))), 0.0f);
            _1073 = BlurredLuminanceSRV.SampleLevel(BilinearClamp, float2(_1029, _1030), 0.0f);
            _1077 = select((_1069.y >= 9.999999747378752e-06f), (_1069.x / _1069.y), _1073.x);
            _1083 = (LEPreExposureLog + _1077) + ((_1073.x - _1077) * 0.6000000238418579f);
            _1084 = LEPreExposureLog + _1061;
            _1087 = _1083 - custom_middle_grey_log;
            _1099 = exp2((((select((_1087 > 0.0f), custom_highlight_contrast, custom_shadow_contrast) * _1087) - _1084) + custom_middle_grey_log) + (custom_detail_strength * (_1084 - _1083)));
            _1442 = (_1099 * _1034.x);
            _1443 = (_1099 * _1034.y);
            _1444 = (_1099 * _1034.z);
          } while (false);
        } else {
          do {
            if (!(fHazeFilterReductionResolution == 0)) {
              _1110 = HazeNoiseResult.Sample(BilinearWrap, float2(_1029, _1030));
              _1366 = (fHazeFilterScale * _1110.x);
              _1367 = (fHazeFilterScale * _1110.y);
            } else {
              _1120 = ((fHazeFilterAttribute & 2) != 0);
              _1124 = tFilterTempMap1.Sample(BilinearWrap, float2(_1029, _1030));
              do {
                if (_1120) {
                  _1131 = ReadonlyDepth.SampleLevel(PointClamp, float2(_1029, _1030), 0.0f);
                  _1139 = (((_1029 * 2.0f) * screenSize.x) * screenInverseSize.x) + -1.0f;
                  _1140 = 1.0f - (((_1030 * 2.0f) * screenSize.y) * screenInverseSize.y);
                  _1177 = 1.0f / (mad(_1131.x, (viewProjInvMat[2].w), mad(_1140, (viewProjInvMat[1].w), (_1139 * (viewProjInvMat[0].w)))) + (viewProjInvMat[3].w));
                  _1179 = _1177 * (mad(_1131.x, (viewProjInvMat[2].y), mad(_1140, (viewProjInvMat[1].y), (_1139 * (viewProjInvMat[0].y)))) + (viewProjInvMat[3].y));
                  _1187 = (_1177 * (mad(_1131.x, (viewProjInvMat[2].x), mad(_1140, (viewProjInvMat[1].x), (_1139 * (viewProjInvMat[0].x)))) + (viewProjInvMat[3].x))) - (transposeViewInvMat[0].w);
                  _1188 = _1179 - (transposeViewInvMat[1].w);
                  _1189 = (_1177 * (mad(_1131.x, (viewProjInvMat[2].z), mad(_1140, (viewProjInvMat[1].z), (_1139 * (viewProjInvMat[0].z)))) + (viewProjInvMat[3].z))) - (transposeViewInvMat[2].w);
                  _1214 = saturate(_1124.x * max(((sqrt(((_1188 * _1188) + (_1187 * _1187)) + (_1189 * _1189)) - fHazeFilterStart) * fHazeFilterInverseRange), ((_1179 - fHazeFilterHeightStart) * fHazeFilterHeightInverseRange)));
                  _1215 = _1131.x;
                } else {
                  _1214 = select(((fHazeFilterAttribute & 1) != 0), (1.0f - _1124.x), _1124.x);
                  _1215 = 0.0f;
                }
                do {
                  _1239 = 1.0f;
                  if (!((fHazeFilterAttribute & 4) == 0)) {
                    _1229 = 0.5f / fHazeFilterBorder;
                    _1239 = (1.0f - saturate(max(((_1229 * min(max((abs(_1029 + -0.5f) - fHazeFilterBorder), 0.0f), 1.0f)) * fHazeFilterBorderFade), ((_1229 * min(max((abs(_1030 + -0.5f) - fHazeFilterBorder), 0.0f), 1.0f)) * fHazeFilterBorderFade))));
                  }
                  _1240 = _1239 * _1214;
                  do {
                    _1359 = 0.0f;
                    _1360 = 0.0f;
                    if (_1240 > 9.999999747378752e-06f) {
                      _1247 = -0.0f - _1030;
                      _1270 = fHazeFilterUVWOffset.w * mad(-1.0f, (transposeViewInvMat[0].z), mad(_1247, (transposeViewInvMat[0].y), ((transposeViewInvMat[0].x) * _1029)));
                      _1271 = fHazeFilterUVWOffset.w * mad(-1.0f, (transposeViewInvMat[1].z), mad(_1247, (transposeViewInvMat[1].y), ((transposeViewInvMat[1].x) * _1029)));
                      _1272 = fHazeFilterUVWOffset.w * mad(-1.0f, (transposeViewInvMat[2].z), mad(_1247, (transposeViewInvMat[2].y), ((transposeViewInvMat[2].x) * _1029)));
                      _1281 = _1270 * 2.0f;
                      _1282 = _1271 * 2.0f;
                      _1283 = _1272 * 2.0f;
                      _1291 = _1270 * 4.0f;
                      _1292 = _1271 * 4.0f;
                      _1293 = _1272 * 4.0f;
                      _1301 = _1270 * 8.0f;
                      _1302 = _1271 * 8.0f;
                      _1303 = _1272 * 8.0f;
                      _1311 = fHazeFilterUVWOffset.x + 0.5f;
                      _1312 = fHazeFilterUVWOffset.y + 0.5f;
                      _1313 = fHazeFilterUVWOffset.z + 0.5f;
                      _1345 = ((((((((tVolumeMap.Sample(BilinearWrap, float3((_1281 + fHazeFilterUVWOffset.x), (_1282 + fHazeFilterUVWOffset.y), (_1283 + fHazeFilterUVWOffset.z)))).x) * 0.25f) + (((tVolumeMap.Sample(BilinearWrap, float3((_1270 + fHazeFilterUVWOffset.x), (_1271 + fHazeFilterUVWOffset.y), (_1272 + fHazeFilterUVWOffset.z)))).x) * 0.5f)) + (((tVolumeMap.Sample(BilinearWrap, float3((_1291 + fHazeFilterUVWOffset.x), (_1292 + fHazeFilterUVWOffset.y), (_1293 + fHazeFilterUVWOffset.z)))).x) * 0.125f)) + (((tVolumeMap.Sample(BilinearWrap, float3((_1301 + fHazeFilterUVWOffset.x), (_1302 + fHazeFilterUVWOffset.y), (_1303 + fHazeFilterUVWOffset.z)))).x) * 0.0625f)) * 2.0f) + -1.0f) * _1240;
                      _1346 = ((((((((tVolumeMap.Sample(BilinearWrap, float3((_1281 + _1311), (_1282 + _1312), (_1283 + _1313)))).x) * 0.25f) + (((tVolumeMap.Sample(BilinearWrap, float3((_1270 + _1311), (_1271 + _1312), (_1272 + _1313)))).x) * 0.5f)) + (((tVolumeMap.Sample(BilinearWrap, float3((_1291 + _1311), (_1292 + _1312), (_1293 + _1313)))).x) * 0.125f)) + (((tVolumeMap.Sample(BilinearWrap, float3((_1301 + _1311), (_1302 + _1312), (_1303 + _1313)))).x) * 0.0625f)) * 2.0f) + -1.0f) * _1240;
                      if (_1120) {
                        if ((((ReadonlyDepth.Sample(BilinearWrap, float2((_1345 + _1029), (_1346 + _1030)))).x) - _1215) < fHazeFilterDepthDiffBias) {
                          _1359 = _1345;
                          _1360 = _1346;
                        } else {
                          _1359 = 0.0f;
                          _1360 = 0.0f;
                        }
                      } else {
                        _1359 = _1345;
                        _1360 = _1346;
                      }
                    }
                    _1366 = (fHazeFilterScale * _1359);
                    _1367 = (fHazeFilterScale * _1360);
                  } while (false);
                } while (false);
              } while (false);
            }
            _1368 = _1366 + _1029;
            _1369 = _1367 + _1030;
            _1372 = RE_POSTPROCESS_Color.Sample(BilinearClamp, float2(_1368, _1369));
            do {
              _1387 = 1.0f;
              if (!(useAutoExposure == 0)) {
                _1384 = asint(WhitePtSrv.Load(16));
                _1387 = asfloat(_1384);
              }
              _1388 = _1387 * exposureAdjustment;
              _1399 = log2(dot(float3(((_1388 * _1372.x) * rangeDecompress), ((_1388 * _1372.y) * rangeDecompress), ((_1388 * _1372.z) * rangeDecompress)), float3(0.2125999927520752f, 0.7152000069618225f, 0.0722000002861023f)) + 9.999999747378752e-06f);
              _1407 = BilateralLuminanceSRV.SampleLevel(BilinearClamp, float3(_1368, _1369, ((LEBilateralGridBias + -0.0078125f) + (LEBilateralGridScale * _1399))), 0.0f);
              _1411 = BlurredLuminanceSRV.SampleLevel(BilinearClamp, float2(_1368, _1369), 0.0f);
              _1415 = select((_1407.y >= 9.999999747378752e-06f), (_1407.x / _1407.y), _1411.x);
              _1421 = (LEPreExposureLog + _1415) + ((_1411.x - _1415) * 0.6000000238418579f);
              _1422 = LEPreExposureLog + _1399;
              _1425 = _1421 - custom_middle_grey_log;
              _1437 = exp2((((select((_1425 > 0.0f), custom_highlight_contrast, custom_shadow_contrast) * _1425) - _1422) + custom_middle_grey_log) + (custom_detail_strength * (_1422 - _1421)));
              _1442 = (_1437 * _1372.x);
              _1443 = (_1437 * _1372.y);
              _1444 = (_1437 * _1372.z);
            } while (false);
          } while (false);
        }
        _1449 = (_1442 * _108);
        _1450 = (_1443 * _108);
        _1451 = (_1444 * _108);
        _1452 = 0.0f;
        _1453 = 0.0f;
        _1454 = 0.0f;
        _1455 = 0.0f;
        _1456 = 0.0f;
        _1457 = 1.0f;
      } while (false);
    }
  }
  if (!((cPassEnabled & 32) == 0)) {
    _1478 = _107 * Exposure;
    _1481 = float((bool)(uint)((cbRadialBlurFlags & 2) != 0));
    _1485 = ComputeResultSRV[0].computeAlpha;
    _1488 = ((1.0f - _1481) + (_1485 * _1481)) * cbRadialColor.w;
    if (!(_1488 == 0.0f)) {
      _1494 = screenInverseSize.x * SV_Position.x;
      _1495 = screenInverseSize.y * SV_Position.y;
      _1497 = (-0.5f - cbRadialScreenPos.x) + _1494;
      _1499 = (-0.5f - cbRadialScreenPos.y) + _1495;
      _1502 = select((_1497 < 0.0f), (1.0f - _1494), _1494);
      _1505 = select((_1499 < 0.0f), (1.0f - _1495), _1495);
      do {
        _1532 = 1.0f;
        if (!((cbRadialBlurFlags & 1) == 0)) {
          _1510 = rsqrt(dot(float2(_1497, _1499), float2(_1497, _1499)));
          _1519 = uint(abs((_1499 * cbRadialSharpRange) * _1510)) + uint(abs((_1497 * cbRadialSharpRange) * _1510));
          _1523 = ((_1519 ^ 61) ^ ((uint)(_1519) >> 16)) * 9;
          _1526 = (((uint)(_1523) >> 4) ^ _1523) * 668265261;
          _1532 = (float((uint)((uint)(((uint)(_1526) >> 15) ^ _1526))) * 2.3283064365386963e-10f);
        }
        _1538 = 1.0f / max(1.0f, sqrt((_1497 * _1497) + (_1499 * _1499)));
        _1539 = cbRadialBlurPower * -0.0011111111380159855f;
        _1548 = ((((_1539 * _1502) * _1532) * _1538) + 1.0f) * _1497;
        _1549 = ((((_1539 * _1505) * _1532) * _1538) + 1.0f) * _1499;
        _1551 = cbRadialBlurPower * -0.002222222276031971f;
        _1560 = ((((_1551 * _1502) * _1532) * _1538) + 1.0f) * _1497;
        _1561 = ((((_1551 * _1505) * _1532) * _1538) + 1.0f) * _1499;
        _1562 = cbRadialBlurPower * -0.0033333334140479565f;
        _1571 = ((((_1562 * _1502) * _1532) * _1538) + 1.0f) * _1497;
        _1572 = ((((_1562 * _1505) * _1532) * _1538) + 1.0f) * _1499;
        _1573 = cbRadialBlurPower * -0.004444444552063942f;
        _1582 = ((((_1573 * _1502) * _1532) * _1538) + 1.0f) * _1497;
        _1583 = ((((_1573 * _1505) * _1532) * _1538) + 1.0f) * _1499;
        _1584 = cbRadialBlurPower * -0.0055555556900799274f;
        _1593 = ((((_1584 * _1502) * _1532) * _1538) + 1.0f) * _1497;
        _1594 = ((((_1584 * _1505) * _1532) * _1538) + 1.0f) * _1499;
        _1595 = cbRadialBlurPower * -0.006666666828095913f;
        _1604 = ((((_1595 * _1502) * _1532) * _1538) + 1.0f) * _1497;
        _1605 = ((((_1595 * _1505) * _1532) * _1538) + 1.0f) * _1499;
        _1606 = cbRadialBlurPower * -0.007777777966111898f;
        _1615 = ((((_1606 * _1502) * _1532) * _1538) + 1.0f) * _1497;
        _1616 = ((((_1606 * _1505) * _1532) * _1538) + 1.0f) * _1499;
        _1617 = cbRadialBlurPower * -0.008888889104127884f;
        _1626 = ((((_1617 * _1502) * _1532) * _1538) + 1.0f) * _1497;
        _1627 = ((((_1617 * _1505) * _1532) * _1538) + 1.0f) * _1499;
        _1628 = cbRadialBlurPower * -0.009999999776482582f;
        _1637 = ((((_1628 * _1502) * _1532) * _1538) + 1.0f) * _1497;
        _1638 = ((((_1628 * _1505) * _1532) * _1538) + 1.0f) * _1499;
        do {
          if (_50) {
            _1640 = _1548 + cbRadialScreenPos.x;
            _1641 = _1549 + cbRadialScreenPos.y;
            _1645 = ((dot(float2(_1640, _1641), float2(_1640, _1641)) * _1452) + 1.0f) * _1457;
            _1651 = RE_POSTPROCESS_Color.SampleLevel(BilinearClamp, float2(((_1645 * _1640) + 0.5f), ((_1645 * _1641) + 0.5f)), 0.0f);
            _1655 = _1560 + cbRadialScreenPos.x;
            _1656 = _1561 + cbRadialScreenPos.y;
            _1659 = (dot(float2(_1655, _1656), float2(_1655, _1656)) * _1452) + 1.0f;
            _1666 = RE_POSTPROCESS_Color.SampleLevel(BilinearClamp, float2((((_1655 * _1457) * _1659) + 0.5f), (((_1656 * _1457) * _1659) + 0.5f)), 0.0f);
            _1673 = _1571 + cbRadialScreenPos.x;
            _1674 = _1572 + cbRadialScreenPos.y;
            _1677 = (dot(float2(_1673, _1674), float2(_1673, _1674)) * _1452) + 1.0f;
            _1684 = RE_POSTPROCESS_Color.SampleLevel(BilinearClamp, float2((((_1673 * _1457) * _1677) + 0.5f), (((_1674 * _1457) * _1677) + 0.5f)), 0.0f);
            _1691 = _1582 + cbRadialScreenPos.x;
            _1692 = _1583 + cbRadialScreenPos.y;
            _1695 = (dot(float2(_1691, _1692), float2(_1691, _1692)) * _1452) + 1.0f;
            _1702 = RE_POSTPROCESS_Color.SampleLevel(BilinearClamp, float2((((_1691 * _1457) * _1695) + 0.5f), (((_1692 * _1457) * _1695) + 0.5f)), 0.0f);
            _1709 = _1593 + cbRadialScreenPos.x;
            _1710 = _1594 + cbRadialScreenPos.y;
            _1713 = (dot(float2(_1709, _1710), float2(_1709, _1710)) * _1452) + 1.0f;
            _1720 = RE_POSTPROCESS_Color.SampleLevel(BilinearClamp, float2((((_1709 * _1457) * _1713) + 0.5f), (((_1710 * _1457) * _1713) + 0.5f)), 0.0f);
            _1727 = _1604 + cbRadialScreenPos.x;
            _1728 = _1605 + cbRadialScreenPos.y;
            _1731 = (dot(float2(_1727, _1728), float2(_1727, _1728)) * _1452) + 1.0f;
            _1738 = RE_POSTPROCESS_Color.SampleLevel(BilinearClamp, float2((((_1727 * _1457) * _1731) + 0.5f), (((_1728 * _1457) * _1731) + 0.5f)), 0.0f);
            _1745 = _1615 + cbRadialScreenPos.x;
            _1746 = _1616 + cbRadialScreenPos.y;
            _1749 = (dot(float2(_1745, _1746), float2(_1745, _1746)) * _1452) + 1.0f;
            _1756 = RE_POSTPROCESS_Color.SampleLevel(BilinearClamp, float2((((_1745 * _1457) * _1749) + 0.5f), (((_1746 * _1457) * _1749) + 0.5f)), 0.0f);
            _1763 = _1626 + cbRadialScreenPos.x;
            _1764 = _1627 + cbRadialScreenPos.y;
            _1767 = (dot(float2(_1763, _1764), float2(_1763, _1764)) * _1452) + 1.0f;
            _1774 = RE_POSTPROCESS_Color.SampleLevel(BilinearClamp, float2((((_1763 * _1457) * _1767) + 0.5f), (((_1764 * _1457) * _1767) + 0.5f)), 0.0f);
            _1781 = _1637 + cbRadialScreenPos.x;
            _1782 = _1638 + cbRadialScreenPos.y;
            _1785 = (dot(float2(_1781, _1782), float2(_1781, _1782)) * _1452) + 1.0f;
            _1792 = RE_POSTPROCESS_Color.SampleLevel(BilinearClamp, float2((((_1781 * _1457) * _1785) + 0.5f), (((_1782 * _1457) * _1785) + 0.5f)), 0.0f);
            _2135 = ((((((((_1666.x + _1651.x) + _1684.x) + _1702.x) + _1720.x) + _1738.x) + _1756.x) + _1774.x) + _1792.x);
            _2136 = ((((((((_1666.y + _1651.y) + _1684.y) + _1702.y) + _1720.y) + _1738.y) + _1756.y) + _1774.y) + _1792.y);
            _2137 = ((((((((_1666.z + _1651.z) + _1684.z) + _1702.z) + _1720.z) + _1738.z) + _1756.z) + _1774.z) + _1792.z);
          } else {
            _1800 = cbRadialScreenPos.x + 0.5f;
            _1801 = _1800 + _1548;
            _1802 = cbRadialScreenPos.y + 0.5f;
            _1803 = _1802 + _1549;
            _1804 = _1800 + _1560;
            _1805 = _1802 + _1561;
            _1806 = _1800 + _1571;
            _1807 = _1802 + _1572;
            _1808 = _1800 + _1582;
            _1809 = _1802 + _1583;
            _1810 = _1800 + _1593;
            _1811 = _1802 + _1594;
            _1812 = _1800 + _1604;
            _1813 = _1802 + _1605;
            _1814 = _1800 + _1615;
            _1815 = _1802 + _1616;
            _1816 = _1800 + _1626;
            _1817 = _1802 + _1627;
            _1818 = _1800 + _1637;
            _1819 = _1802 + _1638;
            if (_56) {
              _1823 = (_1801 * 2.0f) + -1.0f;
              _1827 = sqrt((_1823 * _1823) + 1.0f);
              _1828 = 1.0f / _1827;
              _1831 = (_1827 * _1455) * (_1828 + _1453);
              _1835 = _1456 * 0.5f;
              _1844 = RE_POSTPROCESS_Color.SampleLevel(BilinearBorder, float2((((_1835 * _1831) * _1823) + 0.5f), ((((_1835 * (((_1828 + -1.0f) * _1454) + 1.0f)) * _1831) * ((_1803 * 2.0f) + -1.0f)) + 0.5f)), 0.0f);
              _1850 = (_1804 * 2.0f) + -1.0f;
              _1854 = sqrt((_1850 * _1850) + 1.0f);
              _1855 = 1.0f / _1854;
              _1858 = (_1854 * _1455) * (_1855 + _1453);
              _1869 = RE_POSTPROCESS_Color.SampleLevel(BilinearBorder, float2((((_1835 * _1850) * _1858) + 0.5f), ((((_1835 * ((_1805 * 2.0f) + -1.0f)) * (((_1855 + -1.0f) * _1454) + 1.0f)) * _1858) + 0.5f)), 0.0f);
              _1878 = (_1806 * 2.0f) + -1.0f;
              _1882 = sqrt((_1878 * _1878) + 1.0f);
              _1883 = 1.0f / _1882;
              _1886 = (_1882 * _1455) * (_1883 + _1453);
              _1897 = RE_POSTPROCESS_Color.SampleLevel(BilinearBorder, float2((((_1835 * _1878) * _1886) + 0.5f), ((((_1835 * ((_1807 * 2.0f) + -1.0f)) * (((_1883 + -1.0f) * _1454) + 1.0f)) * _1886) + 0.5f)), 0.0f);
              _1906 = (_1808 * 2.0f) + -1.0f;
              _1910 = sqrt((_1906 * _1906) + 1.0f);
              _1911 = 1.0f / _1910;
              _1914 = (_1910 * _1455) * (_1911 + _1453);
              _1925 = RE_POSTPROCESS_Color.SampleLevel(BilinearBorder, float2((((_1835 * _1906) * _1914) + 0.5f), ((((_1835 * ((_1809 * 2.0f) + -1.0f)) * (((_1911 + -1.0f) * _1454) + 1.0f)) * _1914) + 0.5f)), 0.0f);
              _1934 = (_1810 * 2.0f) + -1.0f;
              _1938 = sqrt((_1934 * _1934) + 1.0f);
              _1939 = 1.0f / _1938;
              _1942 = (_1938 * _1455) * (_1939 + _1453);
              _1953 = RE_POSTPROCESS_Color.SampleLevel(BilinearBorder, float2((((_1835 * _1934) * _1942) + 0.5f), ((((_1835 * ((_1811 * 2.0f) + -1.0f)) * (((_1939 + -1.0f) * _1454) + 1.0f)) * _1942) + 0.5f)), 0.0f);
              _1962 = (_1812 * 2.0f) + -1.0f;
              _1966 = sqrt((_1962 * _1962) + 1.0f);
              _1967 = 1.0f / _1966;
              _1970 = (_1966 * _1455) * (_1967 + _1453);
              _1981 = RE_POSTPROCESS_Color.SampleLevel(BilinearBorder, float2((((_1835 * _1962) * _1970) + 0.5f), ((((_1835 * ((_1813 * 2.0f) + -1.0f)) * (((_1967 + -1.0f) * _1454) + 1.0f)) * _1970) + 0.5f)), 0.0f);
              _1990 = (_1814 * 2.0f) + -1.0f;
              _1994 = sqrt((_1990 * _1990) + 1.0f);
              _1995 = 1.0f / _1994;
              _1998 = (_1994 * _1455) * (_1995 + _1453);
              _2009 = RE_POSTPROCESS_Color.SampleLevel(BilinearBorder, float2((((_1835 * _1990) * _1998) + 0.5f), ((((_1835 * ((_1815 * 2.0f) + -1.0f)) * (((_1995 + -1.0f) * _1454) + 1.0f)) * _1998) + 0.5f)), 0.0f);
              _2018 = (_1816 * 2.0f) + -1.0f;
              _2022 = sqrt((_2018 * _2018) + 1.0f);
              _2023 = 1.0f / _2022;
              _2026 = (_2022 * _1455) * (_2023 + _1453);
              _2037 = RE_POSTPROCESS_Color.SampleLevel(BilinearBorder, float2((((_1835 * _2018) * _2026) + 0.5f), ((((_1835 * ((_1817 * 2.0f) + -1.0f)) * (((_2023 + -1.0f) * _1454) + 1.0f)) * _2026) + 0.5f)), 0.0f);
              _2046 = (_1818 * 2.0f) + -1.0f;
              _2050 = sqrt((_2046 * _2046) + 1.0f);
              _2051 = 1.0f / _2050;
              _2054 = (_2050 * _1455) * (_2051 + _1453);
              _2065 = RE_POSTPROCESS_Color.SampleLevel(BilinearBorder, float2((((_1835 * _2046) * _2054) + 0.5f), ((((_1835 * ((_1819 * 2.0f) + -1.0f)) * (((_2051 + -1.0f) * _1454) + 1.0f)) * _2054) + 0.5f)), 0.0f);
              _2135 = ((((((((_1869.x + _1844.x) + _1897.x) + _1925.x) + _1953.x) + _1981.x) + _2009.x) + _2037.x) + _2065.x);
              _2136 = ((((((((_1869.y + _1844.y) + _1897.y) + _1925.y) + _1953.y) + _1981.y) + _2009.y) + _2037.y) + _2065.y);
              _2137 = ((((((((_1869.z + _1844.z) + _1897.z) + _1925.z) + _1953.z) + _1981.z) + _2009.z) + _2037.z) + _2065.z);
            } else {
              _2074 = RE_POSTPROCESS_Color.SampleLevel(BilinearClamp, float2(_1801, _1803), 0.0f);
              _2078 = RE_POSTPROCESS_Color.SampleLevel(BilinearClamp, float2(_1804, _1805), 0.0f);
              _2085 = RE_POSTPROCESS_Color.SampleLevel(BilinearClamp, float2(_1806, _1807), 0.0f);
              _2092 = RE_POSTPROCESS_Color.SampleLevel(BilinearClamp, float2(_1808, _1809), 0.0f);
              _2099 = RE_POSTPROCESS_Color.SampleLevel(BilinearClamp, float2(_1810, _1811), 0.0f);
              _2106 = RE_POSTPROCESS_Color.SampleLevel(BilinearClamp, float2(_1812, _1813), 0.0f);
              _2113 = RE_POSTPROCESS_Color.SampleLevel(BilinearClamp, float2(_1814, _1815), 0.0f);
              _2120 = RE_POSTPROCESS_Color.SampleLevel(BilinearClamp, float2(_1816, _1817), 0.0f);
              _2127 = RE_POSTPROCESS_Color.SampleLevel(BilinearClamp, float2(_1818, _1819), 0.0f);
              _2135 = ((((((((_2078.x + _2074.x) + _2085.x) + _2092.x) + _2099.x) + _2106.x) + _2113.x) + _2120.x) + _2127.x);
              _2136 = ((((((((_2078.y + _2074.y) + _2085.y) + _2092.y) + _2099.y) + _2106.y) + _2113.y) + _2120.y) + _2127.y);
              _2137 = ((((((((_2078.z + _2074.z) + _2085.z) + _2092.z) + _2099.z) + _2106.z) + _2113.z) + _2120.z) + _2127.z);
            }
          }
          _2147 = (((_2137 * _1478) + _1451) * 0.10000000149011612f) * cbRadialColor.z;
          _2148 = (((_2136 * _1478) + _1450) * 0.10000000149011612f) * cbRadialColor.y;
          _2149 = (((_2135 * _1478) + _1449) * 0.10000000149011612f) * cbRadialColor.x;
          do {
            _2175 = _2149;
            _2176 = _2148;
            _2177 = _2147;
            if (cbRadialMaskRate.x > 0.0f) {
              _2158 = saturate((sqrt((_1497 * _1497) + (_1499 * _1499)) * cbRadialMaskSmoothstep.x) + cbRadialMaskSmoothstep.y);
              _2164 = (((_2158 * _2158) * cbRadialMaskRate.x) * (3.0f - (_2158 * 2.0f))) + cbRadialMaskRate.y;
              _2175 = ((_2164 * (_2149 - _1449)) + _1449);
              _2176 = ((_2164 * (_2148 - _1450)) + _1450);
              _2177 = ((_2164 * (_2147 - _1451)) + _1451);
            }
            _2188 = (lerp(_1449, _2175, _1488));
            _2189 = (lerp(_1450, _2176, _1488));
            _2190 = (lerp(_1451, _2177, _1488));
          } while (false);
        } while (false);
      } while (false);
    } else {
      _2188 = _1449;
      _2189 = _1450;
      _2190 = _1451;
    }
  } else {
    _2188 = _1449;
    _2189 = _1450;
    _2190 = _1451;
  }
  _2205 = mad(_2190, (fOCIOTransformMatrix[2].x), mad(_2189, (fOCIOTransformMatrix[1].x), ((fOCIOTransformMatrix[0].x) * _2188)));
  _2208 = mad(_2190, (fOCIOTransformMatrix[2].y), mad(_2189, (fOCIOTransformMatrix[1].y), ((fOCIOTransformMatrix[0].y) * _2188)));
  _2211 = mad(_2190, (fOCIOTransformMatrix[2].z), mad(_2189, (fOCIOTransformMatrix[1].z), ((fOCIOTransformMatrix[0].z) * _2188)));
  if (!(cbControlRGCParam.EnableReferenceGamutCompress == 0)) {
    _2217 = max(max(_2205, _2208), _2211);
    if (_2217 != 0.0f) {
      _2223 = abs(_2217);
      _2224 = (_2217 - _2205) / _2223;
      _2225 = (_2217 - _2208) / _2223;
      _2226 = (_2217 - _2211) / _2223;
      do {
        _2248 = _2224;
        if (!(_2224 < cbControlRGCParam.CyanThreshold)) {
          _2236 = _2224 - cbControlRGCParam.CyanThreshold;
          _2248 = ((_2236 / exp2(log2(exp2(log2(_2236 * cbControlRGCParam.InvCyanSTerm) * cbControlRGCParam.RollOff) + 1.0f) * cbControlRGCParam.InvRollOff)) + cbControlRGCParam.CyanThreshold);
        }
        do {
          _2269 = _2225;
          if (!(_2225 < cbControlRGCParam.MagentaThreshold)) {
            _2257 = _2225 - cbControlRGCParam.MagentaThreshold;
            _2269 = ((_2257 / exp2(log2(exp2(log2(_2257 * cbControlRGCParam.InvMagentaSTerm) * cbControlRGCParam.RollOff) + 1.0f) * cbControlRGCParam.InvRollOff)) + cbControlRGCParam.MagentaThreshold);
          }
          do {
            _2289 = _2226;
            if (!(_2226 < cbControlRGCParam.YellowThreshold)) {
              _2277 = _2226 - cbControlRGCParam.YellowThreshold;
              _2289 = ((_2277 / exp2(log2(exp2(log2(_2277 * cbControlRGCParam.InvYellowSTerm) * cbControlRGCParam.RollOff) + 1.0f) * cbControlRGCParam.InvRollOff)) + cbControlRGCParam.YellowThreshold);
            }
            _2297 = (_2217 - (_2223 * _2248));
            _2298 = (_2217 - (_2223 * _2269));
            _2299 = (_2217 - (_2223 * _2289));
          } while (false);
        } while (false);
      } while (false);
    } else {
      _2297 = _2205;
      _2298 = _2208;
      _2299 = _2211;
    }
  } else {
    _2297 = _2205;
    _2298 = _2208;
    _2299 = _2211;
  }
  if (!((cPassEnabled & 2) == 0)) {
    _2316 = floor(fReverseNoiseSize * (fNoiseUVOffset.x + SV_Position.x));
    _2318 = floor(fReverseNoiseSize * (fNoiseUVOffset.y + SV_Position.y));
    _2322 = frac(frac(dot(float2(_2316, _2318), float2(0.0671105608344078f, 0.005837149918079376f))) * 52.98291778564453f);
    do {
      _2336 = 0.0f;
      if (_2322 < fNoiseDensity) {
        _2327 = (int)(uint(_2318 * _2316)) ^ 12345391;
        _2328 = _2327 * 3635641;
        _2336 = (float((uint)((uint)((((uint)(_2328) >> 26) | ((int)(_2327 * 232681024))) ^ _2328))) * 2.3283064365386963e-10f);
      }
      _2338 = frac(_2322 * 757.4846801757812f);
      do {
        _2352 = 0.0f;
        if (_2338 < fNoiseDensity) {
          _2342 = asint(_2338) ^ 12345391;
          _2343 = _2342 * 3635641;
          _2352 = ((float((uint)((uint)((((uint)(_2343) >> 26) | ((int)(_2342 * 232681024))) ^ _2343))) * 2.3283064365386963e-10f) + -0.5f);
        }
        _2354 = frac(_2338 * 757.4846801757812f);
        do {
          _2368 = 0.0f;
          if (_2354 < fNoiseDensity) {
            _2358 = asint(_2354) ^ 12345391;
            _2359 = _2358 * 3635641;
            _2368 = ((float((uint)((uint)((((uint)(_2359) >> 26) | ((int)(_2358 * 232681024))) ^ _2359))) * 2.3283064365386963e-10f) + -0.5f);
          }
          _2369 = _2336 * fNoisePower.x;
          _2370 = _2368 * fNoisePower.y;
          _2371 = _2352 * fNoisePower.y;
          _2385 = exp2(log2(1.0f - saturate(dot(float3(saturate(_2297), saturate(_2298), saturate(_2299)), float3(0.29899999499320984f, -0.16899999976158142f, 0.5f)))) * fNoiseContrast) * fBlendRate;
          _2396 = ((_2385 * (mad(_2371, 1.4019999504089355f, _2369) - _2297)) + _2297);
          _2397 = ((_2385 * (mad(_2371, -0.7139999866485596f, mad(_2370, -0.3440000116825104f, _2369)) - _2298)) + _2298);
          _2398 = ((_2385 * (mad(_2370, 1.7719999551773071f, _2369) - _2299)) + _2299);
        } while (false);
      } while (false);
    } while (false);
  } else {
    _2396 = _2297;
    _2397 = _2298;
    _2398 = _2299;
  }
  if (!((cPassEnabled & 4) == 0)) {
    float3 lut_output = SampleColorLUTs(
      float3(_2396, _2397, _2398),
      tTextureMap0,
      tTextureMap1,
      tTextureMap2,
      TrilinearClamp,
      fTextureBlendRate,
      fTextureBlendRate2,
      fColorMatrix);
    float3 new_color = CustomLUTColor(float3(_2396, _2397, _2398), lut_output);
    _2808 = new_color.r;
    _2809 = new_color.g;
    _2810 = new_color.b;
  #if 0  // Original LUT path.
    _2424 = (_2396 > 0.0078125f);
    do {
      if (!(_2424)) {
        _2433 = ((_2396 * 10.540237426757812f) + 0.072905533015728f);
      } else {
        _2433 = ((log2(_2396) + 9.720000267028809f) * 0.05707762390375137f);
      }
      _2434 = (_2397 > 0.0078125f);
      do {
        if (!(_2434)) {
          _2443 = ((_2397 * 10.540237426757812f) + 0.072905533015728f);
        } else {
          _2443 = ((log2(_2397) + 9.720000267028809f) * 0.05707762390375137f);
        }
        _2444 = (_2398 > 0.0078125f);
        do {
          if (!(_2444)) {
            _2453 = ((_2398 * 10.540237426757812f) + 0.072905533015728f);
          } else {
            _2453 = ((log2(_2398) + 9.720000267028809f) * 0.05707762390375137f);
          }
          _2462 = tTextureMap0.SampleLevel(TrilinearClamp, float3(((_2433 * fOneMinusTextureInverseSize) + fHalfTextureInverseSize), ((_2443 * fOneMinusTextureInverseSize) + fHalfTextureInverseSize), ((_2453 * fOneMinusTextureInverseSize) + fHalfTextureInverseSize)), 0.0f);
          do {
            if (_2462.x < 0.155251145362854f) {
              _2479 = ((_2462.x + -0.072905533015728f) * 0.09487452358007431f);
            } else {
              if ((_2462.x >= 0.155251145362854f) && (_2462.x < 1.4679962396621704f)) {
                _2479 = exp2((_2462.x * 17.520000457763672f) + -9.720000267028809f);
              } else {
                _2479 = 65504.0f;
              }
            }
            do {
              if (_2462.y < 0.155251145362854f) {
                _2493 = ((_2462.y + -0.072905533015728f) * 0.09487452358007431f);
              } else {
                if ((_2462.y >= 0.155251145362854f) && (_2462.y < 1.4679962396621704f)) {
                  _2493 = exp2((_2462.y * 17.520000457763672f) + -9.720000267028809f);
                } else {
                  _2493 = 65504.0f;
                }
              }
              do {
                if (_2462.z < 0.155251145362854f) {
                  _2507 = ((_2462.z + -0.072905533015728f) * 0.09487452358007431f);
                } else {
                  if ((_2462.z >= 0.155251145362854f) && (_2462.z < 1.4679962396621704f)) {
                    _2507 = exp2((_2462.z * 17.520000457763672f) + -9.720000267028809f);
                  } else {
                    _2507 = 65504.0f;
                  }
                }
                do {
                  [branch]
                  if (fTextureBlendRate > 0.0f) {
                    do {
                      if (!(_2424)) {
                        _2518 = ((_2396 * 10.540237426757812f) + 0.072905533015728f);
                      } else {
                        _2518 = ((log2(_2396) + 9.720000267028809f) * 0.05707762390375137f);
                      }
                      do {
                        if (!(_2434)) {
                          _2527 = ((_2397 * 10.540237426757812f) + 0.072905533015728f);
                        } else {
                          _2527 = ((log2(_2397) + 9.720000267028809f) * 0.05707762390375137f);
                        }
                        do {
                          if (!(_2444)) {
                            _2536 = ((_2398 * 10.540237426757812f) + 0.072905533015728f);
                          } else {
                            _2536 = ((log2(_2398) + 9.720000267028809f) * 0.05707762390375137f);
                          }
                          _2544 = tTextureMap1.SampleLevel(TrilinearClamp, float3(((_2518 * fOneMinusTextureInverseSize) + fHalfTextureInverseSize), ((_2527 * fOneMinusTextureInverseSize) + fHalfTextureInverseSize), ((_2536 * fOneMinusTextureInverseSize) + fHalfTextureInverseSize)), 0.0f);
                          do {
                            if (_2544.x < 0.155251145362854f) {
                              _2561 = ((_2544.x + -0.072905533015728f) * 0.09487452358007431f);
                            } else {
                              if ((_2544.x >= 0.155251145362854f) && (_2544.x < 1.4679962396621704f)) {
                                _2561 = exp2((_2544.x * 17.520000457763672f) + -9.720000267028809f);
                              } else {
                                _2561 = 65504.0f;
                              }
                            }
                            do {
                              if (_2544.y < 0.155251145362854f) {
                                _2575 = ((_2544.y + -0.072905533015728f) * 0.09487452358007431f);
                              } else {
                                if ((_2544.y >= 0.155251145362854f) && (_2544.y < 1.4679962396621704f)) {
                                  _2575 = exp2((_2544.y * 17.520000457763672f) + -9.720000267028809f);
                                } else {
                                  _2575 = 65504.0f;
                                }
                              }
                              do {
                                if (_2544.z < 0.155251145362854f) {
                                  _2589 = ((_2544.z + -0.072905533015728f) * 0.09487452358007431f);
                                } else {
                                  if ((_2544.z >= 0.155251145362854f) && (_2544.z < 1.4679962396621704f)) {
                                    _2589 = exp2((_2544.z * 17.520000457763672f) + -9.720000267028809f);
                                  } else {
                                    _2589 = 65504.0f;
                                  }
                                }
                                _2596 = ((_2561 - _2479) * fTextureBlendRate) + _2479;
                                _2597 = ((_2575 - _2493) * fTextureBlendRate) + _2493;
                                _2598 = ((_2589 - _2507) * fTextureBlendRate) + _2507;
                                if (fTextureBlendRate2 > 0.0f) {
                                  do {
                                    if (!(_2596 > 0.0078125f)) {
                                      _2610 = ((_2596 * 10.540237426757812f) + 0.072905533015728f);
                                    } else {
                                      _2610 = ((log2(_2596) + 9.720000267028809f) * 0.05707762390375137f);
                                    }
                                    do {
                                      if (!(_2597 > 0.0078125f)) {
                                        _2620 = ((_2597 * 10.540237426757812f) + 0.072905533015728f);
                                      } else {
                                        _2620 = ((log2(_2597) + 9.720000267028809f) * 0.05707762390375137f);
                                      }
                                      do {
                                        if (!(_2598 > 0.0078125f)) {
                                          _2630 = ((_2598 * 10.540237426757812f) + 0.072905533015728f);
                                        } else {
                                          _2630 = ((log2(_2598) + 9.720000267028809f) * 0.05707762390375137f);
                                        }
                                        _2638 = tTextureMap2.SampleLevel(TrilinearClamp, float3(((_2610 * fOneMinusTextureInverseSize) + fHalfTextureInverseSize), ((_2620 * fOneMinusTextureInverseSize) + fHalfTextureInverseSize), ((_2630 * fOneMinusTextureInverseSize) + fHalfTextureInverseSize)), 0.0f);
                                        do {
                                          if (_2638.x < 0.155251145362854f) {
                                            _2655 = ((_2638.x + -0.072905533015728f) * 0.09487452358007431f);
                                          } else {
                                            if ((_2638.x >= 0.155251145362854f) && (_2638.x < 1.4679962396621704f)) {
                                              _2655 = exp2((_2638.x * 17.520000457763672f) + -9.720000267028809f);
                                            } else {
                                              _2655 = 65504.0f;
                                            }
                                          }
                                          do {
                                            if (_2638.y < 0.155251145362854f) {
                                              _2669 = ((_2638.y + -0.072905533015728f) * 0.09487452358007431f);
                                            } else {
                                              if ((_2638.y >= 0.155251145362854f) && (_2638.y < 1.4679962396621704f)) {
                                                _2669 = exp2((_2638.y * 17.520000457763672f) + -9.720000267028809f);
                                              } else {
                                                _2669 = 65504.0f;
                                              }
                                            }
                                            do {
                                              if (_2638.z < 0.155251145362854f) {
                                                _2683 = ((_2638.z + -0.072905533015728f) * 0.09487452358007431f);
                                              } else {
                                                if ((_2638.z >= 0.155251145362854f) && (_2638.z < 1.4679962396621704f)) {
                                                  _2683 = exp2((_2638.z * 17.520000457763672f) + -9.720000267028809f);
                                                } else {
                                                  _2683 = 65504.0f;
                                                }
                                              }
                                              _2789 = (lerp(_2596, _2655, fTextureBlendRate2));
                                              _2790 = (lerp(_2597, _2669, fTextureBlendRate2));
                                              _2791 = (lerp(_2598, _2683, fTextureBlendRate2));
                                            } while (false);
                                          } while (false);
                                        } while (false);
                                      } while (false);
                                    } while (false);
                                  } while (false);
                                } else {
                                  _2789 = _2596;
                                  _2790 = _2597;
                                  _2791 = _2598;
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
                        if (!(_2479 > 0.0078125f)) {
                          _2705 = ((_2479 * 10.540237426757812f) + 0.072905533015728f);
                        } else {
                          _2705 = ((log2(_2479) + 9.720000267028809f) * 0.05707762390375137f);
                        }
                        do {
                          if (!(_2493 > 0.0078125f)) {
                            _2715 = ((_2493 * 10.540237426757812f) + 0.072905533015728f);
                          } else {
                            _2715 = ((log2(_2493) + 9.720000267028809f) * 0.05707762390375137f);
                          }
                          do {
                            if (!(_2507 > 0.0078125f)) {
                              _2725 = ((_2507 * 10.540237426757812f) + 0.072905533015728f);
                            } else {
                              _2725 = ((log2(_2507) + 9.720000267028809f) * 0.05707762390375137f);
                            }
                            _2733 = tTextureMap2.SampleLevel(TrilinearClamp, float3(((_2705 * fOneMinusTextureInverseSize) + fHalfTextureInverseSize), ((_2715 * fOneMinusTextureInverseSize) + fHalfTextureInverseSize), ((_2725 * fOneMinusTextureInverseSize) + fHalfTextureInverseSize)), 0.0f);
                            do {
                              if (_2733.x < 0.155251145362854f) {
                                _2750 = ((_2733.x + -0.072905533015728f) * 0.09487452358007431f);
                              } else {
                                if ((_2733.x >= 0.155251145362854f) && (_2733.x < 1.4679962396621704f)) {
                                  _2750 = exp2((_2733.x * 17.520000457763672f) + -9.720000267028809f);
                                } else {
                                  _2750 = 65504.0f;
                                }
                              }
                              do {
                                if (_2733.y < 0.155251145362854f) {
                                  _2764 = ((_2733.y + -0.072905533015728f) * 0.09487452358007431f);
                                } else {
                                  if ((_2733.y >= 0.155251145362854f) && (_2733.y < 1.4679962396621704f)) {
                                    _2764 = exp2((_2733.y * 17.520000457763672f) + -9.720000267028809f);
                                  } else {
                                    _2764 = 65504.0f;
                                  }
                                }
                                do {
                                  if (_2733.z < 0.155251145362854f) {
                                    _2778 = ((_2733.z + -0.072905533015728f) * 0.09487452358007431f);
                                  } else {
                                    if ((_2733.z >= 0.155251145362854f) && (_2733.z < 1.4679962396621704f)) {
                                      _2778 = exp2((_2733.z * 17.520000457763672f) + -9.720000267028809f);
                                    } else {
                                      _2778 = 65504.0f;
                                    }
                                  }
                                  _2789 = (lerp(_2479, _2750, fTextureBlendRate2));
                                  _2790 = (lerp(_2493, _2764, fTextureBlendRate2));
                                  _2791 = (lerp(_2507, _2778, fTextureBlendRate2));
                                } while (false);
                              } while (false);
                            } while (false);
                          } while (false);
                        } while (false);
                      } while (false);
                    } else {
                      _2789 = _2479;
                      _2790 = _2493;
                      _2791 = _2507;
                    }
                  }
                  _2808 = max((mad(_2791, (fColorMatrix[2].x), mad(_2790, (fColorMatrix[1].x), (_2789 * (fColorMatrix[0].x)))) + (fColorMatrix[3].x)), 0.0f);
                  _2809 = max((mad(_2791, (fColorMatrix[2].y), mad(_2790, (fColorMatrix[1].y), (_2789 * (fColorMatrix[0].y)))) + (fColorMatrix[3].y)), 0.0f);
                  _2810 = max((mad(_2791, (fColorMatrix[2].z), mad(_2790, (fColorMatrix[1].z), (_2789 * (fColorMatrix[0].z)))) + (fColorMatrix[3].z)), 0.0f);
                } while (false);
              } while (false);
            } while (false);
          } while (false);
        } while (false);
      } while (false);
    } while (false);
#endif
  } else {
    _2808 = _2396;
    _2809 = _2397;
    _2810 = _2398;
  }
  _2811 = min(_2808, 65000.0f);
  _2812 = min(_2809, 65000.0f);
  _2813 = min(_2810, 65000.0f);
  _2816 = isfinite(max(max(_2811, _2812), _2813));
  _2817 = select(_2816, _2811, 1.0f);
  _2818 = select(_2816, _2812, 1.0f);
  _2819 = select(_2816, _2813, 1.0f);
  if (!((cPassEnabled & 8) == 0)) {
    _2854 = saturate(((cvdR.x * _2817) + (cvdR.y * _2818)) + (cvdR.z * _2819));
    _2855 = saturate(((cvdG.x * _2817) + (cvdG.y * _2818)) + (cvdG.z * _2819));
    _2856 = saturate(((cvdB.x * _2817) + (cvdB.y * _2818)) + (cvdB.z * _2819));
  } else {
    _2854 = _2817;
    _2855 = _2818;
    _2856 = _2819;
  }
  if (!((cPassEnabled & 16) == 0)) {
    _2871 = screenInverseSize.x * SV_Position.x;
    _2872 = screenInverseSize.y * SV_Position.y;
    _2875 = ImagePlameBase.SampleLevel(BilinearClamp, float2(_2871, _2872), 0.0f);
    _2880 = _2875.x * ColorParam.x;
    _2881 = _2875.y * ColorParam.y;
    _2882 = _2875.z * ColorParam.z;
    _2890 = (_2875.w * ColorParam.w) * saturate((((ImagePlameAlpha.SampleLevel(BilinearClamp, float2(_2871, _2872), 0.0f)).x) * Levels_Rate) + Levels_Range);
    do {
      if (_2880 < 0.5f) {
        _2902 = ((_2854 * 2.0f) * _2880);
      } else {
        _2902 = (1.0f - (((1.0f - _2854) * 2.0f) * (1.0f - _2880)));
      }
      do {
        if (_2881 < 0.5f) {
          _2914 = ((_2855 * 2.0f) * _2881);
        } else {
          _2914 = (1.0f - (((1.0f - _2855) * 2.0f) * (1.0f - _2881)));
        }
        do {
          if (_2882 < 0.5f) {
            _2926 = ((_2856 * 2.0f) * _2882);
          } else {
            _2926 = (1.0f - (((1.0f - _2856) * 2.0f) * (1.0f - _2882)));
          }
          _2937 = (lerp(_2854, _2902, _2890));
          _2938 = (lerp(_2855, _2914, _2890));
          _2939 = (lerp(_2856, _2926, _2890));
        } while (false);
      } while (false);
    } while (false);
  } else {
    _2937 = _2854;
    _2938 = _2855;
    _2939 = _2856;
  }
#if 0  // Original tonemapping path.
  if (tonemapParam_isHDRMode == 0.0f) {
    _2947 = invLinearBegin * _2937;
    do {
      _2955 = 1.0f;
      if (_2937 < linearBegin) {
        _2955 = ((_2947 * _2947) * (3.0f - (_2947 * 2.0f)));
      }
      _2956 = invLinearBegin * _2938;
      do {
        _2964 = 1.0f;
        if (_2938 < linearBegin) {
          _2964 = ((_2956 * _2956) * (3.0f - (_2956 * 2.0f)));
        }
        _2965 = invLinearBegin * _2939;
        do {
          _2973 = 1.0f;
          if (_2939 < linearBegin) {
            _2973 = ((_2965 * _2965) * (3.0f - (_2965 * 2.0f)));
          }
          _2982 = select((_2937 < linearStart), 0.0f, 1.0f);
          _2983 = select((_2938 < linearStart), 0.0f, 1.0f);
          _2984 = select((_2939 < linearStart), 0.0f, 1.0f);
          _3044 = (((((contrast * _2937) + madLinearStartContrastFactor) * (_2955 - _2982)) + (((pow(_2947, toe)) * (1.0f - _2955)) * linearBegin)) + ((maxNit - (exp2((contrastFactor * _2937) + mulLinearStartContrastFactor) * displayMaxNitSubContrastFactor)) * _2982));
          _3045 = (((((contrast * _2938) + madLinearStartContrastFactor) * (_2964 - _2983)) + (((pow(_2956, toe)) * (1.0f - _2964)) * linearBegin)) + ((maxNit - (exp2((contrastFactor * _2938) + mulLinearStartContrastFactor) * displayMaxNitSubContrastFactor)) * _2983));
          _3046 = (((((contrast * _2939) + madLinearStartContrastFactor) * (_2973 - _2984)) + (((pow(_2965, toe)) * (1.0f - _2973)) * linearBegin)) + ((maxNit - (exp2((contrastFactor * _2939) + mulLinearStartContrastFactor) * displayMaxNitSubContrastFactor)) * _2984));
        } while (false);
      } while (false);
    } while (false);
  } else {
    _3044 = _2937;
    _3045 = _2938;
    _3046 = _2939;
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
      float3(_2937, _2938, _2939), params, tonemapParam_isHDRMode == 0.0f);
  SV_Target.w = 0.0f;
  return SV_Target;
}