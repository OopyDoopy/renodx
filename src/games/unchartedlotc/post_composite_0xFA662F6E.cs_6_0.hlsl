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

struct PostPostProcessingSharedData {
  PostProcessingConst m_consts;
};


Texture2D<float4> g_postPost_srcColor : register(t0);

Texture2D<float4> g_postPost_distortionVector : register(t2);

Texture2D<float3> g_postPost_filmGrainTexture : register(t3);

Texture2D<uint2> g_postPost_stencilTexture : register(t4);

Texture2D<float3> g_postPost_movieTexture : register(t5);

Texture2D<float3> g_postPost_highlightsColor : register(t6);

Texture2D<float> g_postPost_highlightsDepth : register(t7);

RWTexture2D<float4> g_postPost_dstColor : register(u0);

cbuffer g_postPostProcessingSharedData : register(b0) {
  PostPostProcessingSharedData g_postPostProcessingSharedData : packoffset(c000.x);
};

cbuffer PostPostProcessingSrt : register(b1) {
  int2 m_postPost_screenOffset : packoffset(c000.x);
};

SamplerState g_postPost_pointSampler : register(s1);

SamplerState g_postPost_linearClampSampler : register(s2);

SamplerState g_postPost_movieSampler : register(s4);

// DXIL FirstbitHi: returns bit position counting from MSB (leading zeros count)
uint firstbithigh_msb(int value) { return (value == 0) ? 0xFFFFFFFF : (31u - firstbithigh(value)); }
uint firstbithigh_msb(uint value) { return (value == 0) ? 0xFFFFFFFF : (31u - firstbithigh(value)); }

static const float _global_0[8] = { -0.7071067690849304f, -0.7071067690849304f, 0.7071067690849304f, 0.7071067690849304f, 1.0f, -1.0f, 0.0f, 0.0f };
static const float _global_1[8] = { -0.7071067690849304f, 0.7071067690849304f, -0.7071067690849304f, 0.7071067690849304f, 0.0f, 0.0f, 1.0f, -1.0f };

float3 MovieToSceneGamut(float3 encoded) {
  if (shader_injection.tone_map_type != 2.f || shader_injection.hdr_output == 0.f
      || PRISM_TARGET == renodx::tonemap::prism::GAMUT_TARGET_BT709) return encoded;
  float3 linear_bt709 = renodx::color::gamma::DecodeSafe(encoded, 2.2f);
  return renodx::color::gamma::EncodeSafe(renodx::tonemap::prism::BT709ToGamutTarget(linear_bt709, PRISM_TARGET), 2.2f);
}

[numthreads(8, 8, 1)]
void main(
  uint3 SV_DispatchThreadID : SV_DispatchThreadID,
  uint3 SV_GroupID : SV_GroupID,
  uint3 SV_GroupThreadID : SV_GroupThreadID,
  uint SV_GroupIndex : SV_GroupIndex
) {
  uint _22;
  uint _23;
  bool _26;
  int _34;
  float _124;
  float _125;
  float _177;
  float _178;
  float _179;
  float _200;
  float _201;
  float _202;
  int _203;
  float _239;
  float _240;
  float _241;
  float _267;
  float _268;
  float _269;
  float _309;
  float _310;
  float _311;
  float _377;
  float _378;
  float _379;
  float _461;
  float _462;
  float _463;
  float _29;
  float _30;
  float _31;
  int _32;
  float _35;
  float _36;
  float _37;
  float _38;
  float _39;
  float _40;
  int _43;
  bool _44;
  int _46;
  bool _47;
  bool _50;
  bool _53;
  bool _55;
  bool _57;
  bool _60;
  float4 _61;
  float _64;
  float _65;
  float _66;
  float _67;
  float _68;
  float _69;
  float _72;
  float _73;
  float _74;
  float _75;
  float _76;
  float _77;
  float _78;
  float _79;
  float _80;
  float _81;
  float _82;
  float _83;
  float4 _84;
  uint2 _88;
  float _90;
  float _92;
  float _93;
  float _94;
  int _95;
  int _96;
  uint2 _97;
  int _99;
  float _101;
  float _102;
  float _103;
  float _104;
  float _105;
  float _106;
  float _107;
  float _108;
  float _109;
  float _110;
  float _111;
  float _112;
  float _113;
  float _114;
  float _115;
  float _116;
  float _117;
  float _118;
  float4 _119;
  float4 _121;
  float _128;
  float _129;
  float _130;
  float _131;
  float _132;
  float _133;
  float _134;
  float _135;
  bool _136;
  bool _137;
  bool _138;
  float _139;
  float _140;
  float _141;
  float _142;
  float _143;
  float _144;
  float _145;
  float _146;
  float _147;
  float _148;
  float _149;
  float _150;
  float _151;
  float _152;
  float _153;
  float _154;
  float _155;
  float _156;
  float _157;
  float _158;
  float _159;
  float _160;
  float _161;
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
  float _172;
  float _173;
  float _174;
  float _175;
  float _186;
  bool _188;
  bool _189;
  bool _190;
  float3 _192;
  float _194;
  float _195;
  float _196;
  float _197;
  float _198;
  float _204;
  float _205;
  float _206;
  float _207;
  float _208;
  float _209;
  float _210;
  float _212;
  float _213;
  float _214;
  float _215;
  int _216;
  bool _217;
  float _220;
  float _222;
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
  float _246;
  float _247;
  float _251;
  float _252;
  float3 _253;
  float _257;
  float _258;
  float _259;
  float _260;
  float _261;
  float _262;
  float _263;
  float _264;
  float _265;
  float _279;
  float _280;
  float _281;
  float _282;
  float3 _283;
  float _287;
  float _288;
  bool _289;
  float _290;
  float _291;
  float _292;
  bool _293;
  bool _295;
  float _297;
  float _298;
  float _299;
  float _300;
  float _301;
  float _302;
  float _303;
  float _304;
  float _305;
  float _306;
  float _307;
  float _319;
  float _320;
  float _321;
  float _322;
  int _323;
  int _324;
  float _325;
  float _326;
  float _327;
  float _328;
  int _329;
  int _330;
  uint2 _331;
  bool _332;
  int _333;
  bool _334;
  bool _335;
  bool _336;
  bool _337;
  int _338;
  bool _339;
  bool _340;
  uint _344;
  uint _345;
  float _346;
  float _347;
  float _348;
  float _349;
  float _350;
  float _351;
  float _352;
  float _353;
  float3 _354;
  float _358;
  float _359;
  float3 _360;
  float _364;
  float _365;
  float _366;
  float _367;
  float _368;
  float _369;
  float _370;
  float _371;
  float _372;
  float _373;
  float _374;
  float _375;
  bool _386;
  float _392;
  float _393;
  float _394;
  float _395;
  float3 _396;
  float _400;
  float _401;
  float _402;
  float _403;
  float _404;
  float _405;
  float _406;
  float _407;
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
  bool _418;
  bool _419;
  bool _420;
  float _421;
  float _422;
  float _423;
  float _424;
  float _425;
  float _426;
  float _427;
  float _428;
  float _429;
  float _430;
  float _431;
  float _432;
  float _433;
  float _434;
  float _435;
  float _436;
  float _437;
  float _438;
  float _439;
  float _440;
  float _441;
  float _442;
  float _443;
  float _444;
  float _445;
  float _446;
  float _447;
  float _448;
  float _449;
  float _450;
  float _451;
  float _452;
  float _453;
  float _454;
  float _455;
  float _456;
  float _457;
  float _458;
  float _459;
  bool _465;
  float _470;
  float _471;
  float _472;
  float _477;
  float _478;
  float _479;
  float _480;
  float _481;
  float _482;
  float _483;
  float _484;
  float _485;
  _22 = (uint)(m_postPost_screenOffset.x) + SV_DispatchThreadID.x;
  _23 = (uint)(m_postPost_screenOffset.y) + SV_DispatchThreadID.y;
  _26 = (g_postPostProcessingSharedData.m_consts.m_flipScreen == 0);
  if (!(_26)) {
    _29 = float((int)(_22));
    _30 = -1.0f - _29;
    _31 = _30 + g_postPostProcessingSharedData.m_consts.m_displayBufferSize.x;
    _32 = int(_31);
    _34 = _32;
  } else {
    _34 = _22;
  }
  _35 = float((int)(_34));
  _36 = float((int)(_23));
  _37 = _35 + 0.5f;
  _38 = _36 + 0.5f;
  _39 = _37 * g_postPostProcessingSharedData.m_consts.m_displayPixelSize.x;
  _40 = _38 * g_postPostProcessingSharedData.m_consts.m_displayPixelSize.y;
  _43 = g_postPostProcessingSharedData.m_consts.m_postMode & 7;
  _44 = (_43 == 7);
  _46 = g_postPostProcessingSharedData.m_consts.m_flags & 1;
  _47 = (_46 == 0);
  _50 = (g_postPostProcessingSharedData.m_consts.m_healthParam > 0.0f);
  _53 = (g_postPostProcessingSharedData.m_consts.m_chromaticAberrationAmount != 0.0f);
  _55 = (g_postPostProcessingSharedData.m_consts.m_movieCrossFadeBlend > 0.0f);
  _57 = (g_postPostProcessingSharedData.m_consts.m_movieWipeBlend > 0.0f);
  _60 = (g_postPostProcessingSharedData.m_consts.m_chapterTitleMovieWidth == 0);
  _61 = g_postPost_distortionVector.SampleLevel(g_postPost_linearClampSampler, float2(_39, _40), 0.0f);
  _64 = g_postPostProcessingSharedData.m_consts.m_displayPixelSize.x * 1.5f;
  _65 = _64 * _61.x;
  _66 = g_postPostProcessingSharedData.m_consts.m_displayPixelSize.y * 1.5f;
  _67 = _66 * _61.y;
  _68 = _65 + _39;
  _69 = _67 + _40;
  _72 = _68 + -0.5f;
  _73 = _69 + -0.5f;
  _74 = dot(float2(_72, _73), float2(_72, _73));
  _75 = g_postPostProcessingSharedData.m_consts.m_fishEyeDistortionStrength * _74;
  _76 = _75 * _72;
  _77 = _75 * _73;
  _78 = _72 + _76;
  _79 = _73 + _77;
  _80 = _78 * g_postPostProcessingSharedData.m_consts.m_fishEyeDistortionZoom;
  _81 = _79 * g_postPostProcessingSharedData.m_consts.m_fishEyeDistortionZoom;
  _82 = _80 + 0.5f;
  _83 = _81 + 0.5f;
  _84 = g_postPost_srcColor.SampleLevel(g_postPost_linearClampSampler, float2(_82, _83), 0.0f);
  g_postPost_stencilTexture.GetDimensions(_88.x, _88.y);
  _90 = float((int)((int)(_88.x)));
  _92 = float((int)((int)(_88.y)));
  _93 = _90 * _82;
  _94 = _92 * _83;
  _95 = int(_93);
  _96 = int(_94);
  _97 = g_postPost_stencilTexture.Load(int3(_95, _96, 0));
  _99 = _97.y & 64;
  if (_53) {
    _101 = g_postPostProcessingSharedData.m_consts.m_chromaticAberrationAmount * 0.6000000238418579f;
    _102 = g_postPostProcessingSharedData.m_consts.m_fishEyeDistortionZoom - _101;
    _103 = _74 * _72;
    _104 = _74 * _73;
    _105 = _103 * g_postPostProcessingSharedData.m_consts.m_fishEyeDistortionStrength;
    _106 = _104 * g_postPostProcessingSharedData.m_consts.m_fishEyeDistortionStrength;
    _107 = _72 + _105;
    _108 = _73 + _106;
    _109 = _107 * _102;
    _110 = _108 * _102;
    _111 = _109 + 0.5f;
    _112 = _110 + 0.5f;
    _113 = g_postPostProcessingSharedData.m_consts.m_chromaticAberrationAmount * 2.0f;
    _114 = g_postPostProcessingSharedData.m_consts.m_fishEyeDistortionZoom - _113;
    _115 = _107 * _114;
    _116 = _108 * _114;
    _117 = _115 + 0.5f;
    _118 = _116 + 0.5f;
    _119 = g_postPost_srcColor.SampleLevel(g_postPost_linearClampSampler, float2(_111, _112), 0.0f);
    _121 = g_postPost_srcColor.SampleLevel(g_postPost_linearClampSampler, float2(_117, _118), 0.0f);
    _124 = _119.y;
    _125 = _121.z;
  } else {
    _124 = _84.y;
    _125 = _84.z;
  }
  if (_44) {
    do {
      _177 = _84.x;
      _178 = _124;
      _179 = _125;
      if (_50) {
        _128 = _84.x * _84.x;
        _129 = _124 * _124;
        _130 = _125 * _125;
        _131 = dot(float3(_128, _129, _130), float3(0.3340340852737427f, 0.45426028966903687f, 0.21170561015605927f));
        _132 = saturate(_131);
        _133 = _132 + -0.5f;
        _134 = _133 * 0.5f;
        _135 = _134 + 0.5f;
        _136 = (_128 > 0.5f);
        _137 = (_129 > 0.5f);
        _138 = (_130 > 0.5f);
        _139 = _128 + -0.5f;
        _140 = _129 + -0.5f;
        _141 = _130 + -0.5f;
        _142 = _139 * 2.0f;
        _143 = _140 * 2.0f;
        _144 = _141 * 2.0f;
        _145 = 1.0f - _142;
        _146 = 1.0f - _143;
        _147 = 1.0f - _144;
        _148 = 0.5f - _134;
        _149 = _148 * _145;
        _150 = _148 * _146;
        _151 = _148 * _147;
        _152 = 1.0f - _149;
        _153 = 1.0f - _150;
        _154 = 1.0f - _151;
        _155 = _128 * 2.0f;
        _156 = _129 * 2.0f;
        _157 = _130 * 2.0f;
        _158 = _155 * _135;
        _159 = _156 * _135;
        _160 = _157 * _135;
        _161 = select(_136, _152, _158);
        _162 = select(_137, _153, _159);
        _163 = select(_138, _154, _160);
        _164 = _161 - _128;
        _165 = _162 - _129;
        _166 = _163 - _130;
        _167 = _164 * g_postPostProcessingSharedData.m_consts.m_healthParam;
        _168 = _165 * g_postPostProcessingSharedData.m_consts.m_healthParam;
        _169 = _166 * g_postPostProcessingSharedData.m_consts.m_healthParam;
        _170 = _167 + _128;
        _171 = _168 + _129;
        _172 = _169 + _130;
        const bool prism_hdr = shader_injection.hdr_output != 0.f && shader_injection.tone_map_type == 2.f;
        _173 = prism_hdr ? sign(_84.x) * sqrt(max(_170, 0.f)) : sqrt(_170);
        _174 = prism_hdr ? sign(_124) * sqrt(max(_171, 0.f)) : sqrt(_171);
        _175 = prism_hdr ? sign(_125) * sqrt(max(_172, 0.f)) : sqrt(_172);
        _177 = _173;
        _178 = _174;
        _179 = _175;
      }
      if (!(_47)) {
        _186 = g_postPost_highlightsDepth.SampleLevel(g_postPost_linearClampSampler, float2(_82, _83), 0.0f);
        _188 = (_186.x != 1.0f);
        _189 = (_99 == 0);
        _190 = _189 && _188;
        if (_190) {
          _192 = g_postPost_highlightsColor.SampleLevel(g_postPost_linearClampSampler, float2(_82, _83), 0.0f);
          _194 = _186.x - g_postPostProcessingSharedData.m_consts.m_depthParams.x;
          _195 = g_postPostProcessingSharedData.m_consts.m_depthParams.y / _194;
          _196 = sqrt(_195);
          _197 = 0.004166666883975267f / _196;
          _198 = 0.007407407276332378f / _196;
          _200 = -0.7071067690849304f;
          _201 = -0.7071067690849304f;
          _202 = 0.0f;
          _203 = 0;
          while (true) {
            _204 = _201 * _197;
            _205 = _200 * _198;
            _206 = _204 + _82;
            _207 = _205 + _83;
            _208 = saturate(_206);
            _209 = saturate(_207);
            _210 = g_postPost_highlightsDepth.SampleLevel(g_postPost_linearClampSampler, float2(_208, _209), 0.0f);
            _212 = _210.x - g_postPostProcessingSharedData.m_consts.m_depthParams.x;
            _213 = g_postPostProcessingSharedData.m_consts.m_depthParams.y / _212;
            _214 = _213 - _195;
            _215 = max(_214, _202);
            _216 = _203 + 1;
            _217 = (_216 == 8);
            if (!(_217)) {
              _220 = _global_0[min((uint)(_216), 7u)];
              _222 = _global_1[min((uint)(_216), 7u)];
              _200 = _222;
              _201 = _220;
              _202 = _215;
              _203 = _216;
              continue;
            } else {
              _226 = max(_215, 0.0f);
              _227 = min(_226, 0.10000000149011612f);
              _228 = _227 * _227;
              _229 = _192.x * g_postPostProcessingSharedData.m_consts.m_highlightsAmount;
              _230 = _229 * _228;
              _231 = _192.y * g_postPostProcessingSharedData.m_consts.m_highlightsAmount;
              _232 = _231 * _228;
              _233 = _192.z * g_postPostProcessingSharedData.m_consts.m_highlightsAmount;
              _234 = _233 * _228;
              _235 = _230 + _177;
              _236 = _232 + _178;
              _237 = _234 + _179;
              _239 = _235;
              _240 = _236;
              _241 = _237;
            }
            break;
          }
        } else {
          _239 = _177;
          _240 = _178;
          _241 = _179;
        }
      } else {
        _239 = _177;
        _240 = _178;
        _241 = _179;
      }
    } while (false);
  } else {
    _239 = _84.x;
    _240 = _124;
    _241 = _125;
  }
  if (_55) {
    _246 = _39 - g_postPostProcessingSharedData.m_consts.m_movieOffset.x;
    _247 = _40 - g_postPostProcessingSharedData.m_consts.m_movieOffset.y;
    _251 = _246 * g_postPostProcessingSharedData.m_consts.m_movieSizeScale.x;
    _252 = _247 * g_postPostProcessingSharedData.m_consts.m_movieSizeScale.y;
    _253 = g_postPost_movieTexture.SampleLevel(g_postPost_movieSampler, float2(_251, _252), 0.0f);
    _253 = MovieToSceneGamut(_253);
    _257 = _253.x - _239;
    _258 = _253.y - _240;
    _259 = _253.z - _241;
    _260 = _257 * g_postPostProcessingSharedData.m_consts.m_movieCrossFadeBlend;
    _261 = _258 * g_postPostProcessingSharedData.m_consts.m_movieCrossFadeBlend;
    _262 = _259 * g_postPostProcessingSharedData.m_consts.m_movieCrossFadeBlend;
    _263 = _260 + _239;
    _264 = _261 + _240;
    _265 = _262 + _241;
    _267 = _263;
    _268 = _264;
    _269 = _265;
  } else {
    _267 = _239;
    _268 = _240;
    _269 = _241;
  }
  if (_57) {
    _279 = _39 - g_postPostProcessingSharedData.m_consts.m_movieOffset.x;
    _280 = _40 - g_postPostProcessingSharedData.m_consts.m_movieOffset.y;
    _281 = _279 * g_postPostProcessingSharedData.m_consts.m_movieSizeScale.x;
    _282 = _280 * g_postPostProcessingSharedData.m_consts.m_movieSizeScale.y;
    _283 = g_postPost_movieTexture.SampleLevel(g_postPost_movieSampler, float2(_281, _282), 0.0f);
    _283 = MovieToSceneGamut(_283);
    _287 = 1.0f - g_postPostProcessingSharedData.m_consts.m_movieWipeBlend;
    _288 = _287 * 1.0999999046325684f;
    _289 = (g_postPostProcessingSharedData.m_consts.m_movieWipeDirection == 0);
    _290 = 1.0f - _279;
    _291 = select(_289, _279, _290);
    _292 = _288 + -0.10000000149011612f;
    _293 = (_291 < _292);
    if (!(_293)) {
      _295 = (_291 > _288);
      if (!(_295)) {
        _297 = _291 - _292;
        _298 = _297 * 10.0f;
        _299 = _283.x - _267;
        _300 = _283.y - _268;
        _301 = _283.z - _269;
        _302 = _299 * _298;
        _303 = _300 * _298;
        _304 = _301 * _298;
        _305 = _302 + _267;
        _306 = _303 + _268;
        _307 = _304 + _269;
        _309 = _305;
        _310 = _306;
        _311 = _307;
      } else {
        _309 = _283.x;
        _310 = _283.y;
        _311 = _283.z;
      }
    } else {
      _309 = _267;
      _310 = _268;
      _311 = _269;
    }
  } else {
    _309 = _267;
    _310 = _268;
    _311 = _269;
  }
  if (!(_60)) {
    _319 = float((int)(g_postPostProcessingSharedData.m_consts.m_chapterTitleMovieOffsetX));
    _320 = float((int)(g_postPostProcessingSharedData.m_consts.m_chapterTitleMovieOffsetY));
    _321 = _319 / g_postPostProcessingSharedData.m_consts.m_movieSizeScale.x;
    _322 = _320 / g_postPostProcessingSharedData.m_consts.m_movieSizeScale.y;
    _323 = int(_321);
    _324 = int(_322);
    _325 = float((int)(g_postPostProcessingSharedData.m_consts.m_chapterTitleMovieWidth));
    _326 = float((int)(g_postPostProcessingSharedData.m_consts.m_chapterTitleMovieHeight));
    _327 = _325 / g_postPostProcessingSharedData.m_consts.m_movieSizeScale.x;
    _328 = _326 / g_postPostProcessingSharedData.m_consts.m_movieSizeScale.y;
    _329 = int(_327);
    _330 = int(_328);
    uint2 _331; g_postPost_movieTexture.GetDimensions(_331.x, _331.y);
    _332 = ((int)_22 >= (int)_323);
    _333 = _329 + _323;
    _334 = ((int)_22 < (int)_333);
    _335 = _332 && _334;
    _336 = ((int)_23 >= (int)_324);
    _337 = _336 && _335;
    _338 = _330 + _324;
    _339 = ((int)_23 < (int)_338);
    _340 = _339 && _337;
    if (_340) {
      _344 = _22 - _323;
      _345 = _23 - _324;
      _346 = float((int)(_344));
      _347 = float((int)(_345));
      _348 = _346 * g_postPostProcessingSharedData.m_consts.m_movieSizeScale.x;
      _349 = _347 * g_postPostProcessingSharedData.m_consts.m_movieSizeScale.y;
      _350 = float((uint)_331.x);
      _351 = float((uint)_331.y);
      _352 = _348 / _350;
      _353 = _349 / _351;
      _354 = g_postPost_movieTexture.SampleLevel(g_postPost_linearClampSampler, float2(_352, _353), 0.0f);
      _354 = MovieToSceneGamut(_354);
      _358 = _349 + _326;
      _359 = _358 / _351;
      _360 = g_postPost_movieTexture.SampleLevel(g_postPost_linearClampSampler, float2(_352, _359), 0.0f);
      _364 = _360.x + _360.y;
      _365 = _364 + _360.z;
      _366 = _365 * 0.3333333432674408f;
      _367 = _354.x - _309;
      _368 = _354.y - _310;
      _369 = _354.z - _311;
      _370 = _366 * _367;
      _371 = _366 * _368;
      _372 = _366 * _369;
      _373 = _370 + _309;
      _374 = _371 + _310;
      _375 = _372 + _311;
      _377 = _373;
      _378 = _374;
      _379 = _375;
    } else {
      _377 = _309;
      _378 = _310;
      _379 = _311;
    }
  } else {
    _377 = _309;
    _378 = _310;
    _379 = _311;
  }
  _386 = (g_postPostProcessingSharedData.m_consts.m_filmGrainIntensity.x == 0.0f);
  if (shader_injection.film_grain_mode == 1.f && shader_injection.film_grain_strength > 0.f) {
    float3 color = renodx::color::gamma::DecodeSafe(float3(_377, _378, _379), 2.2f);
    float3x3 xyz_matrix = renodx::color::BT709_TO_XYZ_MAT;
    if (shader_injection.hdr_output != 0.f && shader_injection.tone_map_type == 2.f) {
      if (shader_injection.target_gamut == 1.f) xyz_matrix = renodx::color::DISPLAYP3_TO_XYZ_MAT;
      if (shader_injection.target_gamut == 2.f) xyz_matrix = renodx::color::BT2020_TO_XYZ_MAT;
    }
    color = renodx::effects::ApplyFilmGrain(color, float2(_22, _23), shader_injection.film_grain_seed,
                        0.03f * shader_injection.film_grain_strength,
                                            1.f, false, xyz_matrix);
    color = renodx::color::gamma::EncodeSafe(color, 2.2f);
    _461 = color.r;
    _462 = color.g;
    _463 = color.b;
  } else if (shader_injection.film_grain_mode == 0.f && !_386) {
    _392 = g_postPostProcessingSharedData.m_consts.m_filmGrainOffsetScale.x * _39;
    _393 = g_postPostProcessingSharedData.m_consts.m_filmGrainOffsetScale.y * _40;
    _394 = _392 + g_postPostProcessingSharedData.m_consts.m_filmGrainOffsetScale.z;
    _395 = _393 + g_postPostProcessingSharedData.m_consts.m_filmGrainOffsetScale.w;
    _396 = g_postPost_filmGrainTexture.SampleLevel(g_postPost_pointSampler, float2(_394, _395), 0.0f);
    _400 = _396.x + -0.5f;
    _401 = _396.y + -0.5f;
    _402 = _396.z + -0.5f;
    _403 = _400 * g_postPostProcessingSharedData.m_consts.m_filmGrainIntensity.x;
    _404 = _401 * g_postPostProcessingSharedData.m_consts.m_filmGrainIntensity.x;
    _405 = _402 * g_postPostProcessingSharedData.m_consts.m_filmGrainIntensity.x;
    _406 = _403 + 0.5f;
    _407 = _404 + 0.5f;
    _408 = _405 + 0.5f;
    _409 = _377 * _377;
    _410 = _378 * _378;
    _411 = _379 * _379;
    _412 = _409 * g_postPostProcessingSharedData.m_consts.m_filmGrainIntensity.z;
    _413 = _410 * g_postPostProcessingSharedData.m_consts.m_filmGrainIntensity.z;
    _414 = _411 * g_postPostProcessingSharedData.m_consts.m_filmGrainIntensity.z;
    _415 = _412 + g_postPostProcessingSharedData.m_consts.m_filmGrainIntensity.y;
    _416 = _413 + g_postPostProcessingSharedData.m_consts.m_filmGrainIntensity.y;
    _417 = _414 + g_postPostProcessingSharedData.m_consts.m_filmGrainIntensity.y;
    _418 = (_415 > 0.5f);
    _419 = (_416 > 0.5f);
    _420 = (_417 > 0.5f);
    _421 = _415 + -0.5f;
    _422 = _416 + -0.5f;
    _423 = _417 + -0.5f;
    _424 = _421 * 2.0f;
    _425 = _422 * 2.0f;
    _426 = _423 * 2.0f;
    _427 = 1.0f - _424;
    _428 = 1.0f - _425;
    _429 = 1.0f - _426;
    _430 = 0.5f - _403;
    _431 = 0.5f - _404;
    _432 = 0.5f - _405;
    _433 = _430 * _427;
    _434 = _431 * _428;
    _435 = _432 * _429;
    _436 = 1.0f - _433;
    _437 = 1.0f - _434;
    _438 = 1.0f - _435;
    _439 = _415 * 2.0f;
    _440 = _416 * 2.0f;
    _441 = _417 * 2.0f;
    _442 = _439 * _406;
    _443 = _440 * _407;
    _444 = _441 * _408;
    _445 = select(_418, _436, _442);
    _446 = select(_419, _437, _443);
    _447 = select(_420, _438, _444);
    _448 = _445 - g_postPostProcessingSharedData.m_consts.m_filmGrainIntensity.y;
    _449 = _446 - g_postPostProcessingSharedData.m_consts.m_filmGrainIntensity.y;
    _450 = _447 - g_postPostProcessingSharedData.m_consts.m_filmGrainIntensity.y;
    _451 = _448 * g_postPostProcessingSharedData.m_consts.m_filmGrainIntensity.w;
    _452 = _449 * g_postPostProcessingSharedData.m_consts.m_filmGrainIntensity.w;
    _453 = _450 * g_postPostProcessingSharedData.m_consts.m_filmGrainIntensity.w;
    _454 = max(_451, 0.0f);
    _455 = max(_452, 0.0f);
    _456 = max(_453, 0.0f);
    const bool prism_hdr = shader_injection.hdr_output != 0.f && shader_injection.tone_map_type == 2.f;
    _457 = (prism_hdr ? sign(_377) : 1.f) * sqrt(_454);
    _458 = (prism_hdr ? sign(_378) : 1.f) * sqrt(_455);
    _459 = (prism_hdr ? sign(_379) : 1.f) * sqrt(_456);
    _461 = _457;
    _462 = _458;
    _463 = _459;
  } else {
    _461 = _377;
    _462 = _378;
    _463 = _379;
  }
  _465 = (g_postPostProcessingSharedData.m_consts.m_blackScreen != 0);
  _470 = g_postPostProcessingSharedData.m_consts.m_tintColorScaleVector.x * _461;
  _471 = g_postPostProcessingSharedData.m_consts.m_tintColorScaleVector.y * _462;
  _472 = g_postPostProcessingSharedData.m_consts.m_tintColorScaleVector.z * _463;
  _477 = _470 + g_postPostProcessingSharedData.m_consts.m_tintColorOffsetVector.x;
  _478 = _471 + g_postPostProcessingSharedData.m_consts.m_tintColorOffsetVector.y;
  _479 = _472 + g_postPostProcessingSharedData.m_consts.m_tintColorOffsetVector.z;
  _480 = select(_465, 0.0f, _477);
  _481 = select(_465, 0.0f, _478);
  _482 = select(_465, 0.0f, _479);
  const bool prism_hdr = shader_injection.hdr_output != 0.f && shader_injection.tone_map_type == 2.f;
  _483 = prism_hdr ? _480 : max(_480, 0.0f);
  _484 = prism_hdr ? _481 : max(_481, 0.0f);
  _485 = prism_hdr ? _482 : max(_482, 0.0f);
  float3 output_color = float3(_483, _484, _485);
  if (shader_injection.hdr_output != 0.f && shader_injection.tone_map_type != 0.f) {
    const float peak = shader_injection.peak_white_nits / shader_injection.diffuse_white_nits;
    output_color = renodx::color::gamma::DecodeSafe(output_color, 2.2f);
    if (shader_injection.tone_map_type == 1.f) {
      // Reach display white four shoulder ranges above the anchor.
      output_color = VanillaPlusShoulder(output_color, peak, 0.4f, 1.f, 0.25f);
    } else {
      // Prism already applied its shoulder. Bound only excursions from grain and tint.
      output_color = min(output_color, peak);
    }
    output_color *= shader_injection.diffuse_white_nits / shader_injection.graphics_white_nits;
    output_color = renodx::color::gamma::EncodeSafe(output_color, 2.2f);
  }
  g_postPost_dstColor[int2(_22, _23)] = float4(output_color, 0.f);
}