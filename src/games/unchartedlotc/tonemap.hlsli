#include "./shared.h"

struct BonusShaderConst {
  uint m_index;
  float m_time;
  float m_paramA;
  float m_paramB;
  float m_paramC;
};

struct PostProcessingConst {
  float4 m_filmicTonemapParameterCmp0;
  float4 m_filmicTonemapParameterCmp1;
  float4 m_filmicTonemapParameter0;
  float4 m_filmicTonemapParameter1;
  float4 m_filmicTonemapParameter2;
  float4 m_bloomLendParams;
  float4 m_postMinScaleBiasExp;
  float4 m_contrastGamma;
  float4 m_tonemapControlParameter;
  float4 m_tintColorScaleVector;
  float4 m_tintColorOffsetVector;
  float4 m_vignetteParams0;
  float4 m_vignetteParams1;
  float4 m_lutParams;
  float4 m_filmGrainOffsetScale;
  float4 m_filmGrainIntensity;
  uint m_postMode;
  uint m_flags;
  float2 m_depthParams;
  float2 m_pixelSize;
  float2 m_bufferSize;
  float2 m_displayPixelSize;
  float2 m_displayBufferSize;
  float m_healthParam;
  float m_healthParamDesat;
  float m_fishEyeDistortionStrength;
  float m_fishEyeDistortionZoom;
  float m_chromaticAberrationAmount;
  float m_movieCrossFadeBlend;
  float m_movieWipeBlend;
  uint m_movieWipeDirection;
  uint m_chapterTitleMovieWidth;
  uint m_chapterTitleMovieHeight;
  uint m_chapterTitleMovieOffsetX;
  uint m_chapterTitleMovieOffsetY;
  float m_highlightsAmount;
  float m_bonusLutBlend;
  uint m_hdrMode;
  float m_hdrLdrBlendPower;
  float m_hdrExposureBias;
  int m_hdrSplitCoord;
  float2 m_movieSizeScale;
  float m_weightScale;
  float m_threshold;
  uint m_isHdrMode;
  uint m_usePresortDof;
  uint m_flipScreen;
  uint m_blackScreen;
  float2 m_movieOffset;
  BonusShaderConst m_bonus;
};

struct PrePostProcessingSharedData {
  PostProcessingConst m_consts;
};


Texture2D<float4> g_prePost_srcColor : register(t0);

Texture2D<float3> g_prePost_motionBlurColorInfo : register(t1);

Texture2D<float> g_prePost_motionBlurAlphaInfo : register(t2);

Texture2D<float4> g_prePost_bloomBuffer : register(t5);

Texture3D<float4> g_prePost_lutTexture : register(t6);

Texture3D<float4> g_prePost_bonusLutTexture : register(t7);

Texture2D<float3> g_prePost_dofPresort : register(t8);


RWTexture2D<float4> g_prePost_dstColor : register(u0);

cbuffer g_prePostProcessingConst : register(b0) {
  PrePostProcessingSharedData g_prePostProcessingConst : packoffset(c000.x);
};

SamplerState g_prePost_pointClampSampler : register(s0);

SamplerState g_prePost_linearClampSampler : register(s1);

// DXIL FirstbitHi: returns bit position counting from MSB (leading zeros count)
uint firstbithigh_msb(int value) { return (value == 0) ? 0xFFFFFFFF : (31u - firstbithigh(value)); }
uint firstbithigh_msb(uint value) { return (value == 0) ? 0xFFFFFFFF : (31u - firstbithigh(value)); }

// Both guard paths must include the authored LUT grade. The LUT itself is not a tonal slider.
// Compress the linear RGB min and max channels hue-linearly, desaturating highlights toward white,
// before addressing the LUT; then invert the per-channel scale.
float3 ApplySceneLuts(float3 scene, PostProcessingConst params, float anchor) {
  if (shader_injection.lut_strength <= 0.f || (params.m_lutParams.x <= 0.5f && params.m_bonusLutBlend <= 0.f)) return scene;

  const float3 ungraded = scene;
  const float domain = (params.m_lutParams.w > 0.5f && params.m_lutParams.x > 0.5f) ? 2.f : 1.f;
  float gamut_scale = 1.f;
  if (shader_injection.tone_map_type == 2.f) {
    const float gray = renodx::color::y::from::BT709(scene);
    // Nonpositive luminance cannot be mapped into nonnegative RGB while preserving luminance.
    if (gray > 0.f) {
      gamut_scale = max(renodx::color::correct::ComputeGamutCompressionScale(scene, gray), 1e-6f);
      scene = renodx::color::correct::GamutCompress(scene, gray, gamut_scale);
    }
  }
  const float3 pos_scene = max(scene, 0.f);
  const float low = renodx::math::Min(pos_scene);
  const float high = renodx::math::Max(pos_scene);
  const float range = high - low;
  const float3 normalized = range > 0.f ? (pos_scene - low) / range : 0.f;
  const float clamped_anchor = clamp(anchor, 1e-5f, 0.99f);
  const float mapped_low = renodx::tonemap::prism::ApplyAnchoredCInfinityShoulder(
      low, 1.f, clamped_anchor, 1.5f, 100.f);
  const float mapped_high = renodx::tonemap::prism::ApplyAnchoredCInfinityShoulder(
      high, 1.f, clamped_anchor, 1.5f, 100.f);
  const float3 mapped = mapped_low + normalized * (mapped_high - mapped_low);
  const float3 scale = float3(
      renodx::math::DivideSafe(mapped.r, pos_scene.r, 1.f),
      renodx::math::DivideSafe(mapped.g, pos_scene.g, 1.f),
      renodx::math::DivideSafe(mapped.b, pos_scene.b, 1.f));

  float3 encoded = renodx::color::srgb::Encode(mapped);
  if (params.m_lutParams.x > 0.5f) {
    encoded = renodx::lut::SampleTetrahedral(g_prePost_lutTexture, encoded / domain);
  }
  if (params.m_bonusLutBlend > 0.f) {
    const float3 bonus = renodx::lut::SampleTetrahedral(g_prePost_bonusLutTexture, saturate(encoded));
    encoded = lerp(encoded, bonus, params.m_bonusLutBlend);
  }
  float3 graded = renodx::color::srgb::DecodeSafe(encoded) / max(scale, 1e-6f) + min(scene, 0.f);
  if (shader_injection.tone_map_type == 2.f && gamut_scale < 1.f) {
    graded = renodx::color::correct::GamutDecompress(graded, gamut_scale);
  }
  return lerp(ungraded, graded, saturate(shader_injection.lut_strength));
}

// Evaluates the native rational SDR curve T(x) = (A*x + B)/(x^2 + C*x + D) + E up to pivot,
// then C1-smoothly transitions to the 1:1 linear ray slope (y_pivot / pivot) above pivot.
float4 EvaluateFilmicExtended(
    float4 x, float A, float B, float C, float D, float E,
    float pivot, float y_pivot, float m_pivot, float m_linear) {
  const float4 x_pos = max(x, 0.f);
  const float4 toe = (A * x_pos + B) / (x_pos * (x_pos + C) + D) + E;

  // C1 linear extension below 0 avoids rational poles for wide-gamut negative channels.
  const float y0 = B / D + E;
  const float m0 = max((A - (B / D) * C) / D, 0.f);
  float4 result = select(x < 0.f, y0 + m0 * x, toe);

  if (pivot > 1e-5f) {
    const float scale = pivot;  // 1-stop transition width from m_pivot to m_linear
    const float4 t = max(x - pivot, 0.f);
    const float4 hdr_ext = y_pivot + m_linear * t + (m_pivot - m_linear) * ((scale * t) / (scale + t));
    result = select(x > pivot, hdr_ext, result);
  }
  return result;
}

// Converts the native HDR gamma-2.4 exposure bias into a linear highlight boost weighted by m_hdrLdrBlendPower.
float ComputeVanillaHdrBoost(float3 scene, PostProcessingConst params) {
  if (shader_injection.vanilla_exposure_boost == 0.f) return 1.f;
  if (params.m_hdrMode != 2 && params.m_hdrMode != 3 && params.m_hdrMode != 4) return 1.f;
  const float linear_boost = exp2(params.m_hdrExposureBias * 2.4f);
  if (params.m_hdrMode == 2) return linear_boost;
  const float max_srgb = renodx::math::Max(renodx::color::srgb::Encode(saturate(scene)));
  const float weight = saturate(pow(max(max_srgb, 1e-6f), params.m_hdrLdrBlendPower));
  return lerp(1.f, linear_boost, weight);
}

void RunPrePostProcessing(uint3 SV_DispatchThreadID, float exposure) {
  float _15;
  float _16;
  float _17;
  float _18;
  float _22;
  float _23;
  int _26;
  bool _27;
  int _28;
  bool _29;
  int _30;
  bool _31;
  bool _34;
  bool _36;
  bool _39;
  int _40;
  bool _41;
  float4 _44;
  bool _58;
  float _59;
  bool _60;
  int _61;
  int _68;
  float _80;
  float _146;
  float _147;
  float _148;
  float _159;
  float _160;
  float _161;
  float _173;
  float _174;
  float _175;
  float _200;
  float _201;
  float _202;
  float _241;
  float _242;
  float _243;
  float _257;
  float _258;
  float _259;
  float _307;
  float _308;
  float _309;
  float _310;
  float _311;
  float _312;
  float _359;
  float _360;
  float _361;
  float _373;
  float _374;
  float _375;
  float _401;
  float _402;
  float _403;
  float _422;
  float _423;
  float _424;
  float _446;
  float _457;
  float _458;
  float _459;
  float3 _63;
  bool _65;
  int _66;
  bool _69;
  float _71;
  float _72;
  float _73;
  bool _74;
  float _76;
  float _77;
  float _78;
  float4 _81;
  float _85;
  float _86;
  float _87;
  float4 _88;
  float _92;
  float _93;
  float _94;
  float4 _95;
  float _99;
  float _100;
  float _101;
  float4 _102;
  float _106;
  float _107;
  float _108;
  float _109;
  float _110;
  float _111;
  float _112;
  float _113;
  float _114;
  bool _115;
  bool _116;
  bool _117;
  bool _118;
  bool _119;
  bool _120;
  int _121;
  int _122;
  int _123;
  int _124;
  int _125;
  int _126;
  int _127;
  int _128;
  int _129;
  float _130;
  float _131;
  float _132;
  float _133;
  float _134;
  float _135;
  float _136;
  float _137;
  float _138;
  float _139;
  float _140;
  float _141;
  float _142;
  float _143;
  float _144;
  float _150;
  bool _152;
  float3 _154;
  float _162;
  float _163;
  float _164;
  float _165;
  float _166;
  float _167;
  float _168;
  float _169;
  float _170;
  float _171;
  float _213;
  float _214;
  float _215;
  float _216;
  float _217;
  float _218;
  float _219;
  float _220;
  float _221;
  float _222;
  float _223;
  float _224;
  float _225;
  float _226;
  float _227;
  float _228;
  float _229;
  float _230;
  float _231;
  float _232;
  float _233;
  float _234;
  float _235;
  float _236;
  float _237;
  float _238;
  float _239;
  float _246;
  float _247;
  float _248;
  float _249;
  float _250;
  float _251;
  float _252;
  float _253;
  float _254;
  float _255;
  float _261;
  float _262;
  float _263;
  float _264;
  float _265;
  float _266;
  float _267;
  float _268;
  float _269;
  bool _270;
  bool _271;
  bool _272;
  bool _283;
  float _285;
  float _286;
  float _287;
  float _288;
  float _289;
  float _290;
  float _291;
  float _292;
  float _293;
  float _294;
  float _295;
  float _296;
  float _297;
  float _298;
  float _299;
  float _300;
  float _301;
  float _302;
  float _303;
  float _304;
  float _305;
  float _317;
  bool _324;
  bool _326;
  bool _327;
  bool _328;
  float _329;
  float _330;
  float _331;
  float _332;
  float _333;
  float _334;
  float _335;
  float _336;
  float _337;
  float _338;
  float _339;
  float _340;
  float _341;
  float _342;
  float _343;
  float _344;
  float _345;
  float _346;
  float _347;
  float _348;
  float _349;
  float _352;
  float _353;
  float _354;
  float _355;
  float _356;
  float _357;
  float _362;
  float _363;
  float _364;
  float _365;
  float _366;
  float _367;
  float4 _368;
  bool _376;
  float _378;
  float _379;
  float _380;
  float _381;
  float _382;
  float _383;
  float _384;
  float _385;
  float _386;
  float4 _387;
  float _391;
  float _392;
  float _393;
  float _394;
  float _395;
  float _396;
  float _397;
  float _398;
  float _399;
  uint _404;
  bool _405;
  bool _406;
  float _408;
  float _409;
  float _410;
  float _411;
  float _412;
  float _413;
  float _414;
  float _415;
  float _416;
  float _417;
  float _418;
  float _419;
  float _420;
  bool _425;
  bool _426;
  float _427;
  float _428;
  float _429;
  float _431;
  float _432;
  float _433;
  float _434;
  float _435;
  float _436;
  bool _437;
  float _439;
  float _440;
  float _441;
  float _442;
  float _443;
  float _444;
  float _447;
  float _448;
  float _449;
  float _450;
  float _451;
  float _452;
  float _453;
  float _454;
  float _455;
  float _460;
  float _461;
  float _462;
  _15 = float((int)((int)(SV_DispatchThreadID.x)));
  _16 = float((int)((int)(SV_DispatchThreadID.y)));
  _17 = _15 + 0.5f;
  _18 = _16 + 0.5f;
  _22 = g_prePostProcessingConst.m_consts.m_pixelSize.x * _17;
  _23 = _18 * g_prePostProcessingConst.m_consts.m_pixelSize.y;
  _26 = g_prePostProcessingConst.m_consts.m_postMode & 7;
  _27 = (_26 == 7);
  _28 = g_prePostProcessingConst.m_consts.m_postMode & 1;
  _29 = (_28 == 0);
  _30 = g_prePostProcessingConst.m_consts.m_postMode & 4;
  _31 = (_30 == 0);
  _34 = (g_prePostProcessingConst.m_consts.m_lutParams.x > 0.5f);
  _36 = (g_prePostProcessingConst.m_consts.m_lutParams.w > 0.5f);
  _39 = (g_prePostProcessingConst.m_consts.m_vignetteParams0.x > 0.5f);
  _40 = g_prePostProcessingConst.m_consts.m_postMode & 8;
  _41 = (_40 == 0);
  _44 = g_prePost_srcColor.SampleLevel(g_prePost_linearClampSampler, float2(_22, _23), 0.0f);
  _58 = (g_prePostProcessingConst.m_consts.m_usePresortDof == 0);
  _59 = abs(g_prePostProcessingConst.m_consts.m_weightScale);
  _60 = (_59 > 0.0010000000474974513f);
  _61 = (int)(uint)(_60);
  if (!(_58)) {
    _63 = g_prePost_dofPresort.SampleLevel(g_prePost_pointClampSampler, float2(_22, _23), 0.0f);
    _65 = (_63.x < 0.800000011920929f);
    _66 = (int)(uint)(_65);
    _68 = _66;
  } else {
    _68 = _61;
  }
  _69 = (_68 == 0);
  if (!(_69)) {
    _71 = _44.x * 4.0f;
    _72 = _44.y * 4.0f;
    _73 = _44.z * 4.0f;
    _74 = (exposure > 0.0f);
    do {
      _80 = g_prePostProcessingConst.m_consts.m_threshold;
      if (_74) {
        _76 = g_prePostProcessingConst.m_consts.m_threshold - g_prePostProcessingConst.m_consts.m_tonemapControlParameter.z;
        _77 = _76 / exposure;
        _78 = max(_77, 0.0f);
        _80 = _78;
      }
      _81 = g_prePost_srcColor.SampleLevel(g_prePost_linearClampSampler, float2(_22, _23), 0.0f, int2(0, -1));
      _85 = _71 - _81.x;
      _86 = _72 - _81.y;
      _87 = _73 - _81.z;
      _88 = g_prePost_srcColor.SampleLevel(g_prePost_linearClampSampler, float2(_22, _23), 0.0f, int2(-1, 0));
      _92 = _85 - _88.x;
      _93 = _86 - _88.y;
      _94 = _87 - _88.z;
      _95 = g_prePost_srcColor.SampleLevel(g_prePost_linearClampSampler, float2(_22, _23), 0.0f, int2(1, 0));
      _99 = _92 - _95.x;
      _100 = _93 - _95.y;
      _101 = _94 - _95.z;
      _102 = g_prePost_srcColor.SampleLevel(g_prePost_linearClampSampler, float2(_22, _23), 0.0f, int2(0, 1));
      _106 = _99 - _102.x;
      _107 = _100 - _102.y;
      _108 = _101 - _102.z;
      _109 = abs(_106);
      _110 = abs(_107);
      _111 = abs(_108);
      _112 = min(_109, _80);
      _113 = min(_110, _80);
      _114 = min(_111, _80);
      _115 = (_106 > 0.0f);
      _116 = (_107 > 0.0f);
      _117 = (_108 > 0.0f);
      _118 = (_106 < 0.0f);
      _119 = (_107 < 0.0f);
      _120 = (_108 < 0.0f);
      _121 = (int)(uint)(_115);
      _122 = (int)(uint)(_116);
      _123 = (int)(uint)(_117);
      _124 = (int)(uint)(_118);
      _125 = (int)(uint)(_119);
      _126 = (int)(uint)(_120);
      _127 = _121 - _124;
      _128 = _122 - _125;
      _129 = _123 - _126;
      _130 = float((int)(_127));
      _131 = float((int)(_128));
      _132 = float((int)(_129));
      _133 = _112 * g_prePostProcessingConst.m_consts.m_weightScale;
      _134 = _133 * _130;
      _135 = _113 * g_prePostProcessingConst.m_consts.m_weightScale;
      _136 = _135 * _131;
      _137 = _132 * g_prePostProcessingConst.m_consts.m_weightScale;
      _138 = _137 * _114;
      _139 = _134 + _44.x;
      _140 = _136 + _44.y;
      _141 = _138 + _44.z;
      _142 = max(_139, 0.0f);
      _143 = max(_140, 0.0f);
      _144 = max(_141, 0.0f);
      _146 = _142;
      _147 = _143;
      _148 = _144;
    } while (false);
  } else {
    _146 = _44.x;
    _147 = _44.y;
    _148 = _44.z;
  }
  if (!(_41)) {
    _150 = g_prePost_motionBlurAlphaInfo.SampleLevel(g_prePost_linearClampSampler, float2(_22, _23), 0.0f);
    _152 = (_150.x > 0.0f);
    do {
      _159 = 0.0f;
      _160 = 0.0f;
      _161 = 0.0f;
      if (_152) {
        _154 = g_prePost_motionBlurColorInfo.SampleLevel(g_prePost_linearClampSampler, float2(_22, _23), 0.0f);
        _159 = _154.x;
        _160 = _154.y;
        _161 = _154.z;
      }
      _162 = _159 * _150.x;
      _163 = _160 * _150.x;
      _164 = _161 * _150.x;
      _165 = 1.0f - _150.x;
      _166 = _165 * _146;
      _167 = _165 * _147;
      _168 = _165 * _148;
      _169 = _162 + _166;
      _170 = _163 + _167;
      _171 = _164 + _168;
      _173 = _169;
      _174 = _170;
      _175 = _171;
    } while (false);
  } else {
    _173 = _146;
    _174 = _147;
    _175 = _148;
  }
  float3 scene_with_bloom = float3(_173, _174, _175);
  if (!_29 && shader_injection.bloom_strength > 0.f) {
    float3 bloom = g_prePost_bloomBuffer.SampleLevel(g_prePost_linearClampSampler, float2(_22, _23), 0.f).rgb;
    if (shader_injection.bloom_mode == 1.f) {
      scene_with_bloom = lerp(scene_with_bloom, bloom, saturate(0.1f * shader_injection.bloom_strength));
    } else {
      float limit = max(g_prePostProcessingConst.m_consts.m_bloomLendParams.x, 1.f);
      scene_with_bloom += bloom * (1.f - saturate(scene_with_bloom / limit)) * shader_injection.bloom_strength;
    }
  }
  _200 = scene_with_bloom.r;
  _201 = scene_with_bloom.g;
  _202 = scene_with_bloom.b;
  if (_27) {
    do {
      _241 = _200;
      _242 = _201;
      _243 = _202;
      if (_39) {
        _213 = _22 + -0.5f;
        _214 = _23 + -0.5f;
        _215 = g_prePostProcessingConst.m_consts.m_vignetteParams0.z * _213;
        _216 = g_prePostProcessingConst.m_consts.m_vignetteParams0.w * _214;
        _217 = dot(float2(_215, _216), float2(_215, _216));
        _218 = sqrt(_217);
        _219 = _218 * 2.0f;
        _220 = 1.0f - _219;
        _221 = _220 * g_prePostProcessingConst.m_consts.m_vignetteParams0.y;
        _222 = saturate(_221);
        _223 = saturate(_222);
        _224 = _223 * 2.0f;
        _225 = 3.0f - _224;
        _226 = _223 * _223;
        _227 = _226 * _225;
        _228 = 1.0f - g_prePostProcessingConst.m_consts.m_vignetteParams1.x;
        _229 = 1.0f - g_prePostProcessingConst.m_consts.m_vignetteParams1.y;
        _230 = 1.0f - g_prePostProcessingConst.m_consts.m_vignetteParams1.z;
        _231 = _227 * _228;
        _232 = _227 * _229;
        _233 = _227 * _230;
        _234 = _231 + g_prePostProcessingConst.m_consts.m_vignetteParams1.x;
        _235 = _232 + g_prePostProcessingConst.m_consts.m_vignetteParams1.y;
        _236 = _233 + g_prePostProcessingConst.m_consts.m_vignetteParams1.z;
        _237 = _234 * _200;
        _238 = _235 * _201;
        _239 = _236 * _202;
        _241 = _237;
        _242 = _238;
        _243 = _239;
      }
      _246 = dot(float3(_241, _242, _243), float3(0.21250000596046448f, 0.715399980545044f, 0.07209999859333038f));
      _247 = _246 - _241;
      _248 = _246 - _242;
      _249 = _246 - _243;
      _250 = _247 * g_prePostProcessingConst.m_consts.m_tonemapControlParameter.w;
      _251 = _248 * g_prePostProcessingConst.m_consts.m_tonemapControlParameter.w;
      _252 = _249 * g_prePostProcessingConst.m_consts.m_tonemapControlParameter.w;
      _253 = _250 + _241;
      _254 = _251 + _242;
      _255 = _252 + _243;
      _257 = _253;
      _258 = _254;
      _259 = _255;
    } while (false);
  } else {
    _257 = _200;
    _258 = _201;
    _259 = _202;
  }
  const PostProcessingConst params = g_prePostProcessingConst.m_consts;
  const bool vanilla_plus = shader_injection.tone_map_type == 1.f;
  if ((vanilla_plus || shader_injection.tone_map_type == 2.f) && shader_injection.hdr_output != 0.f) {
    float3 scene = float3(_257, _258, _259);
    if (!_31) {
      scene = scene * exposure + params.m_tonemapControlParameter.z;
      if (vanilla_plus) scene = max(scene, 0.f);
    }

    const float peak = shader_injection.peak_white_nits / shader_injection.diffuse_white_nits;
    renodx::tonemap::prism::Config config = renodx::tonemap::prism::config::CreateResolved(
        peak, 0.18f, 0.18f, PRISM_DEFAULT_INSET_LOW, PRISM_DEFAULT_INSET_MID, PRISM_DEFAULT_INSET_HIGH,
        1.5f, renodx::tonemap::prism::CONTRAST_FUNCTION_POW,
        shader_injection.highlights, shader_injection.shadows, shader_injection.contrast,
        shader_injection.saturation, shader_injection.highlight_saturation, shader_injection.attenuation,
        shader_injection.deep_shadow, shader_injection.highlight_definition, shader_injection.shadow_softness);
    config.shoulder_mode = renodx::tonemap::prism::SHOUDER_CINFINITY_ROLLOFF;
    config.input_gamut_mode = renodx::tonemap::prism::INPUT_GAMUT_BT709 + int(shader_injection.input_gamut);
    config.output_gamut_mode = PRISM_TARGET;

    // Match the native rational-curve guard (!postMode&4, !extendedLUT, hdrMode != 2, param0.x != 0).
    const float A = params.m_filmicTonemapParameterCmp1.y;
    const float D = params.m_filmicTonemapParameterCmp0.y;
    const bool extend_curve = !_31 && !_36 && (params.m_hdrMode != 2)
        && params.m_filmicTonemapParameter0.x != 0.f && abs(A) > 1e-7f && abs(D) > 1e-7f;

    float3 reference = scene;
    float midgray_pre_lut = 0.18f;
    if (extend_curve) {
      const float B = params.m_filmicTonemapParameterCmp1.z;
      const float C = params.m_filmicTonemapParameterCmp0.x;
      const float E = params.m_filmicTonemapParameterCmp1.x;

      // Invert T(x_p) = y_pivot at linear mid-grey (clamped below E/2).
      const float y_pivot = min(0.18f, E * 0.5f);
      const float delta = y_pivot - E;
      const float qa = delta;
      const float qb = delta * C - A;
      const float qc = delta * D - B;
      const float disc = qb * qb - 4.f * qa * qc;

      float pivot = 0.f;
      if (disc >= 0.f && abs(qa) > 1e-7f && (B / D + E) < y_pivot) {
        const float s = sqrt(disc);
        pivot = (qb >= 0.f) ? ((-qb - s) / (2.f * qa)) : ((2.f * qc) / (-qb + s));
      }

      float m_pivot = 1.f;
      float m_linear = 1.f;
      if (pivot > 1e-5f) {
        const float denom = pivot * (pivot + C) + D;
        const float y_rel = (A * pivot + B) / denom;
        m_pivot = max((A - y_rel * (2.f * pivot + C)) / denom, 0.f);
        m_linear = y_pivot / pivot;
      }

      midgray_pre_lut = clamp(
          EvaluateFilmicExtended(0.18f.xxxx, A, B, C, D, E, pivot, y_pivot, m_pivot, m_linear).x,
          1e-5f, 0.99f);
      float4 x = float4(scene, 0.f);
      if (!vanilla_plus) {
        // Condition before the toe so gamut excursions are measured against the conditioned input.
        scene = renodx::tonemap::prism::ConditionInputGamut(scene, config);
        config.input_gamut_mode = renodx::tonemap::prism::INPUT_GAMUT_OFF;
        x.rgb = mul(config.inset_matrix, scene);
        x.w = renodx::tonemap::prism::XYZY(x.rgb, config);
      }

      const float4 extended = EvaluateFilmicExtended(x, A, B, C, D, E, pivot, y_pivot, m_pivot, m_linear);
      if (vanilla_plus) {
        scene = extended.rgb;
      } else {
        reference = x.w > 1e-9f ? scene * (extended.w / x.w) : 0.f;
        scene = mul(config.outset_matrix, extended.rgb);
      }
    }

    const float midgray_post_lut = clamp(
        renodx::color::y::from::BT709(ApplySceneLuts(midgray_pre_lut.xxx, params, midgray_pre_lut)),
        1e-5f, peak * 0.99f);
    if (vanilla_plus) {
      scene = ApplySceneLuts(scene, params, midgray_pre_lut);
      scene *= ComputeVanillaHdrBoost(scene, params);
      scene = renodx::tonemap::prism::ApplyAnchoredCInfinityShoulder(scene, peak, midgray_post_lut, 1.5f, 100.f);
      g_prePost_dstColor[SV_DispatchThreadID.xy] = float4(renodx::color::srgb::EncodeSafe(scene), 0.f);
      return;
    }

    config.anchor_in = config.anchor_out = midgray_post_lut;
    scene = ApplySceneLuts(scene, params, midgray_pre_lut) * shader_injection.exposure;
    if (extend_curve && config.gamut_expansion_guard) {
      reference = ApplySceneLuts(reference, params, midgray_pre_lut) * shader_injection.exposure;
    } else {
      reference = scene;
    }

    const float vanilla_boost = ComputeVanillaHdrBoost(scene, params);
    scene *= vanilla_boost;
    reference *= vanilla_boost;
    const float3 mapped = renodx::tonemap::prism::BT709(scene, reference, config);
    // Carry target primaries through the game's encoded intermediate.
    const float3 target = renodx::tonemap::prism::BT709ToGamutTarget(mapped, PRISM_TARGET);
    g_prePost_dstColor[SV_DispatchThreadID.xy] = float4(renodx::color::gamma::EncodeSafe(target, 2.2f), 0.f);
    return;
  }
  if (!(_31)) {
    _261 = _257 * exposure;
    _262 = _258 * exposure;
    _263 = _259 * exposure;
    _264 = _261 + g_prePostProcessingConst.m_consts.m_tonemapControlParameter.z;
    _265 = _262 + g_prePostProcessingConst.m_consts.m_tonemapControlParameter.z;
    _266 = _263 + g_prePostProcessingConst.m_consts.m_tonemapControlParameter.z;
    _267 = max(_264, 0.0f);
    _268 = max(_265, 0.0f);
    _269 = max(_266, 0.0f);
    _270 = !_36;
    _271 = (g_prePostProcessingConst.m_consts.m_hdrMode != 2);
    _272 = _271 && _270;
    if (_272) {
      _283 = (g_prePostProcessingConst.m_consts.m_filmicTonemapParameter0.x == 0.0f);
      if (!(_283)) {
        _285 = g_prePostProcessingConst.m_consts.m_filmicTonemapParameterCmp1.y * _267;
        _286 = g_prePostProcessingConst.m_consts.m_filmicTonemapParameterCmp1.y * _268;
        _287 = g_prePostProcessingConst.m_consts.m_filmicTonemapParameterCmp1.y * _269;
        _288 = _285 + g_prePostProcessingConst.m_consts.m_filmicTonemapParameterCmp1.z;
        _289 = _286 + g_prePostProcessingConst.m_consts.m_filmicTonemapParameterCmp1.z;
        _290 = _287 + g_prePostProcessingConst.m_consts.m_filmicTonemapParameterCmp1.z;
        _291 = g_prePostProcessingConst.m_consts.m_filmicTonemapParameterCmp0.x + _267;
        _292 = g_prePostProcessingConst.m_consts.m_filmicTonemapParameterCmp0.x + _268;
        _293 = g_prePostProcessingConst.m_consts.m_filmicTonemapParameterCmp0.x + _269;
        _294 = _291 * _267;
        _295 = _292 * _268;
        _296 = _293 * _269;
        _297 = _294 + g_prePostProcessingConst.m_consts.m_filmicTonemapParameterCmp0.y;
        _298 = _295 + g_prePostProcessingConst.m_consts.m_filmicTonemapParameterCmp0.y;
        _299 = _296 + g_prePostProcessingConst.m_consts.m_filmicTonemapParameterCmp0.y;
        _300 = _288 / _297;
        _301 = _289 / _298;
        _302 = _290 / _299;
        _303 = _300 + g_prePostProcessingConst.m_consts.m_filmicTonemapParameterCmp1.x;
        _304 = _301 + g_prePostProcessingConst.m_consts.m_filmicTonemapParameterCmp1.x;
        _305 = _302 + g_prePostProcessingConst.m_consts.m_filmicTonemapParameterCmp1.x;
        _307 = _303;
        _308 = _304;
        _309 = _305;
        _310 = _267;
        _311 = _268;
        _312 = _269;
      } else {
        _307 = _267;
        _308 = _268;
        _309 = _269;
        _310 = _267;
        _311 = _268;
        _312 = _269;
      }
    } else {
      _307 = _267;
      _308 = _268;
      _309 = _269;
      _310 = _267;
      _311 = _268;
      _312 = _269;
    }
  } else {
    _307 = _257;
    _308 = _258;
    _309 = _259;
    _310 = _257;
    _311 = _258;
    _312 = _259;
  }
  _317 = float((int)(g_prePostProcessingConst.m_consts.m_hdrSplitCoord));
  _324 = (g_prePostProcessingConst.m_consts.m_hdrMode == 2);
  if (!(_324)) {
    _326 = (_307 < 0.0031308000907301903f);
    _327 = (_308 < 0.0031308000907301903f);
    _328 = (_309 < 0.0031308000907301903f);
    _329 = _307 * 12.920000076293945f;
    _330 = _308 * 12.920000076293945f;
    _331 = _309 * 12.920000076293945f;
    _332 = log2(_307);
    _333 = log2(_308);
    _334 = log2(_309);
    _335 = _332 * 0.4166666567325592f;
    _336 = _333 * 0.4166666567325592f;
    _337 = _334 * 0.4166666567325592f;
    _338 = exp2(_335);
    _339 = exp2(_336);
    _340 = exp2(_337);
    _341 = _338 * 1.0549999475479126f;
    _342 = _339 * 1.0549999475479126f;
    _343 = _340 * 1.0549999475479126f;
    _344 = _341 + -0.054999999701976776f;
    _345 = _342 + -0.054999999701976776f;
    _346 = _343 + -0.054999999701976776f;
    _347 = select(_326, _329, _344);
    _348 = select(_327, _330, _345);
    _349 = select(_328, _331, _346);
    if (_34) {
      do {
        _359 = _347;
        _360 = _348;
        _361 = _349;
        if (_36) {
          _352 = _347 * 0.5f;
          _353 = _348 * 0.5f;
          _354 = _349 * 0.5f;
          _355 = saturate(_352);
          _356 = saturate(_353);
          _357 = saturate(_354);
          _359 = _355;
          _360 = _356;
          _361 = _357;
        }
        _362 = _359 * g_prePostProcessingConst.m_consts.m_lutParams.y;
        _363 = _360 * g_prePostProcessingConst.m_consts.m_lutParams.y;
        _364 = _361 * g_prePostProcessingConst.m_consts.m_lutParams.y;
        _365 = _362 + g_prePostProcessingConst.m_consts.m_lutParams.z;
        _366 = _363 + g_prePostProcessingConst.m_consts.m_lutParams.z;
        _367 = _364 + g_prePostProcessingConst.m_consts.m_lutParams.z;
        _368 = g_prePost_lutTexture.SampleLevel(g_prePost_linearClampSampler, float3(_365, _366, _367), 0.0f);
        _373 = _368.x;
        _374 = _368.y;
        _375 = _368.z;
      } while (false);
    } else {
      _373 = _347;
      _374 = _348;
      _375 = _349;
    }
  } else {
    _373 = _307;
    _374 = _308;
    _375 = _309;
  }
  _376 = (g_prePostProcessingConst.m_consts.m_bonusLutBlend > 0.0f);
  if (_376) {
    _378 = saturate(_373);
    _379 = saturate(_374);
    _380 = saturate(_375);
    _381 = _378 * g_prePostProcessingConst.m_consts.m_lutParams.y;
    _382 = _379 * g_prePostProcessingConst.m_consts.m_lutParams.y;
    _383 = _380 * g_prePostProcessingConst.m_consts.m_lutParams.y;
    _384 = _381 + g_prePostProcessingConst.m_consts.m_lutParams.z;
    _385 = _382 + g_prePostProcessingConst.m_consts.m_lutParams.z;
    _386 = _383 + g_prePostProcessingConst.m_consts.m_lutParams.z;
    _387 = g_prePost_bonusLutTexture.SampleLevel(g_prePost_linearClampSampler, float3(_384, _385, _386), 0.0f);
    _391 = _387.x - _373;
    _392 = _387.y - _374;
    _393 = _387.z - _375;
    _394 = _391 * g_prePostProcessingConst.m_consts.m_bonusLutBlend;
    _395 = _392 * g_prePostProcessingConst.m_consts.m_bonusLutBlend;
    _396 = _393 * g_prePostProcessingConst.m_consts.m_bonusLutBlend;
    _397 = _394 + _373;
    _398 = _395 + _374;
    _399 = _396 + _375;
    _401 = _397;
    _402 = _398;
    _403 = _399;
  } else {
    _401 = _373;
    _402 = _374;
    _403 = _375;
  }
  _404 = (uint)(g_prePostProcessingConst.m_consts.m_hdrMode) + (uint)(-3);
  _405 = ((uint)_404 < (uint)2);
  _406 = _324 || _405;
  if (_406) {
    _408 = log2(_310);
    _409 = log2(_311);
    _410 = log2(_312);
    _411 = _408 * 0.4166666567325592f;
    _412 = _409 * 0.4166666567325592f;
    _413 = _410 * 0.4166666567325592f;
    _414 = exp2(_411);
    _415 = exp2(_412);
    _416 = exp2(_413);
    _417 = exp2(g_prePostProcessingConst.m_consts.m_hdrExposureBias);
    _418 = _417 * _414;
    _419 = _417 * _415;
    _420 = _417 * _416;
    _422 = _418;
    _423 = _419;
    _424 = _420;
  } else {
    _422 = _310;
    _423 = _311;
    _424 = _312;
  }
  _425 = !_405;
  _426 = _324 || _425;
  _427 = select(_324, _422, _401);
  _428 = select(_324, _423, _402);
  _429 = select(_324, _424, _403);
  if (!(_426)) {
    _431 = max(_402, _403);
    _432 = max(_401, _431);
    _433 = max(_432, 9.999999974752427e-07f);
    _434 = log2(_433);
    _435 = _434 * g_prePostProcessingConst.m_consts.m_hdrLdrBlendPower;
    _436 = exp2(_435);
    _437 = (g_prePostProcessingConst.m_consts.m_hdrMode == 4);
    do {
      _446 = _436;
      if (_437) {
        _439 = _16 * 0.25f;
        _440 = _439 + _15;
        _441 = _440 - _317;
        _442 = _441 * 0.03999999910593033f;
        _443 = saturate(_442);
        _444 = _443 * _436;
        _446 = _444;
      }
      _447 = _422 - _401;
      _448 = _423 - _402;
      _449 = _424 - _403;
      _450 = _446 * _447;
      _451 = _446 * _448;
      _452 = _446 * _449;
      _453 = _450 + _401;
      _454 = _451 + _402;
      _455 = _452 + _403;
      _457 = _453;
      _458 = _454;
      _459 = _455;
    } while (false);
  } else {
    _457 = _427;
    _458 = _428;
    _459 = _429;
  }
  _460 = min(_457, 100.0f);
  _461 = min(_458, 100.0f);
  _462 = min(_459, 100.0f);
  g_prePost_dstColor[int2((int)(SV_DispatchThreadID.x), (int)(SV_DispatchThreadID.y))] = float4(_460, _461, _462, 0.0f);
}
