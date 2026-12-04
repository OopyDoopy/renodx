#define USE_NVG_DUAL
#define USE_SHIFTED_LUT
#define OVERLAY_MASK t6
#define OVERLAY_MASK_NORMAL t7
#include "./tonemap.hlsli"

#if 0
Texture2D<float2> t0 : register(t0);

Texture2D<min16float4> t1 : register(t1);

Texture2D<min16float4> t2 : register(t2);

Texture3D<min16float4> t3 : register(t3);

Texture2D<float4> t4 : register(t4);

Texture2D<min16float4> t5 : register(t5);

Texture2D<float4> t6 : register(t6);

Texture2D<float4> t7 : register(t7);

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


#endif
// DXIL FirstbitHi: returns bit position counting from MSB (leading zeros count)
uint firstbithigh_msb(int value) { return (value == 0) ? 0xFFFFFFFF : (31u - firstbithigh(value)); }
uint firstbithigh_msb(uint value) { return (value == 0) ? 0xFFFFFFFF : (31u - firstbithigh(value)); }

float4 main(
  noperspective float4 SV_Position : SV_Position,
  linear float3 TEXCOORD : TEXCOORD
) : SV_Target {
  float4 SV_Target;
  float _18;
  float _19;
  float4 _22;
  float _28;
  float _29;
  float _30;
  float _32;
  float _37;
  float _42;
  float _47;
  float _57;
  float _58;
  float _64;
  float2 _70;
  float _73;
  float _700;
  half _701;
  half _702;
  half _703;
  float _81;
  float _82;
  float _86;
  float _87;
  float _91;
  float _92;
  float _94;
  float _111;
  float _118;
  float _119;
  float _120;
  float _130;
  float _147;
  float _167;
  float _184;
  float _204;
  float _221;
  float _241;
  float _258;
  float _278;
  float _295;
  float _315;
  float _332;
  float _351;
  float _368;
  float _388;
  float _405;
  float _425;
  float _442;
  float _462;
  float _479;
  float _499;
  float _516;
  float _536;
  float _553;
  float _573;
  float _590;
  half _608;
  float _614;
  float _644;
  float _648;
  half _650;
  float _654;
  float _655;
  float _656;
  float _657;
  float _662;
  float _667;
  half _676;
  half _689;
  float _722;
  float _723;
  float _728;
  float _736;
  float _758;
  half _761;
  float _765;
  float _766;
  float _767;
  float _768;
  float _769;
  float _770;
  float _777;
  float _779;
  float _789;
  float _795;
  float _805;
  float _806;
  float _807;
  float _810;
  float _811;
  float _812;
  float4 _867;
  float4 _872;
  float _884;
  float _885;
  float _889;
  float _896;
  float _897;
  float _899;
  float _911;
  float _919;
  float _938;
  float _943;
  float _945;
  float _952;
  float _956;
  float _957;
  float _958;
  float _961;
  float _972;
  float _973;
  float _974;
  float _975;
  float _995;
  float _996;
  float _997;
  float _1030;
  float _1031;
  float _1032;
  float _1033;
  float _1045;
  float _1052;
  float _1053;
  float _1054;
  float _1076;
  float _1077;
  float _1078;
  float _1089;
  float _1102;
  float _1103;
  float _1104;
  _18 = cb_misc_048.x * SV_Position.x;
  _19 = cb_misc_048.y * SV_Position.y;
  _22 = t7.Sample(s5, float2(_18, _19));
  _28 = (_22.x * 0.2800000011920929f) + -0.14000000059604645f;
  _29 = _22.y * 0.2800000011920929f;
  _30 = _29 + -0.14000000059604645f;
  _32 = (_22.z * 6.720000267028809f) + -3.3600001335144043f;
  _37 = saturate(cb_instance_016.x * 40.0f);
  _42 = saturate(((-0.0f - _28) - _30) + (_37 * (((float4)(t6.Sample(s5, float2(_18, _19)))).w)));
  _47 = saturate(-0.0f - ((_32 * cb_instance_016.y) * _37));
  _57 = (((_47 * (_32 - _28)) + _28) * _42) + _18;
  _58 = (((_47 * ((-3.2200000286102295f - _29) + (_22.w * 6.720000267028809f))) + _30) * _42) + _19;
  min16float4 _59 = t2.Sample(s6, float2(_57, _58));
  _64 = float(_59.w);
  _70 = t0.Sample(s6, float2((cb_misc_032.x * _57), (cb_misc_032.y * _58)));
  _73 = dot(float2(_70.x, _70.y), float2(_70.x, _70.y));
  [branch]
  if (_73 > 0.0002500000118743628f) {
    _81 = SV_Position.y * 0.00023148147738538682f;
    _82 = (SV_Position.x * 0.00023148147738538682f) + 0.25f;
    _86 = frac(dot(float2((_82 * _82), (_81 * _81)), float2(3571.0f, 3571.0f)));
    _87 = _86 * _86;
    _91 = cb_instance_016.w * (1.0f / ((sqrt(_73) * 4.0f) + 1.0f));
    _92 = frac(dot(float2(_87, _87), float2(3571.0f, 3571.0f))) * 0.2857142984867096f;
    _94 = _91 * (_92 + -1.1428571939468384f);
    min16float4 _101 = t2.SampleLevel(s6, float2(saturate((_94 * _70.x) + _57), saturate((_94 * _70.y) + _58)), 0.0f);
    _111 = 1.0f / ((max((_64 - float(_101.w)), 0.0f) * 3.0f) + 1.0f);
    _118 = float(_59.x);
    _119 = float(_59.y);
    _120 = float(_59.z);
    _130 = _91 * (_92 + -1.0f);
    min16float4 _137 = t2.SampleLevel(s6, float2(saturate((_130 * _70.x) + _57), saturate((_130 * _70.y) + _58)), 0.0f);
    _147 = 1.0f / ((max((_64 - float(_137.w)), 0.0f) * 3.0f) + 1.0f);
    _167 = _91 * (_92 + -0.8571429252624512f);
    min16float4 _174 = t2.SampleLevel(s6, float2(saturate((_167 * _70.x) + _57), saturate((_167 * _70.y) + _58)), 0.0f);
    _184 = 1.0f / ((max((_64 - float(_174.w)), 0.0f) * 3.0f) + 1.0f);
    _204 = _91 * (_92 + -0.7142857313156128f);
    min16float4 _211 = t2.SampleLevel(s6, float2(saturate((_204 * _70.x) + _57), saturate((_204 * _70.y) + _58)), 0.0f);
    _221 = 1.0f / ((max((_64 - float(_211.w)), 0.0f) * 3.0f) + 1.0f);
    _241 = _91 * (_92 + -0.5714285969734192f);
    min16float4 _248 = t2.SampleLevel(s6, float2(saturate((_241 * _70.x) + _57), saturate((_241 * _70.y) + _58)), 0.0f);
    _258 = 1.0f / ((max((_64 - float(_248.w)), 0.0f) * 3.0f) + 1.0f);
    _278 = _91 * (_92 + -0.4285714626312256f);
    min16float4 _285 = t2.SampleLevel(s6, float2(saturate((_278 * _70.x) + _57), saturate((_278 * _70.y) + _58)), 0.0f);
    _295 = 1.0f / ((max((_64 - float(_285.w)), 0.0f) * 3.0f) + 1.0f);
    _315 = _91 * (_92 + -0.2857142984867096f);
    min16float4 _322 = t2.SampleLevel(s6, float2(saturate((_315 * _70.x) + _57), saturate((_315 * _70.y) + _58)), 0.0f);
    _332 = 1.0f / ((max((_64 - float(_322.w)), 0.0f) * 3.0f) + 1.0f);
    _351 = _92 * _91;
    min16float4 _358 = t2.SampleLevel(s6, float2(saturate((_351 * _70.x) + _57), saturate((_351 * _70.y) + _58)), 0.0f);
    _368 = 1.0f / ((max((_64 - float(_358.w)), 0.0f) * 3.0f) + 1.0f);
    _388 = _91 * (_92 + 0.1428571492433548f);
    min16float4 _395 = t2.SampleLevel(s6, float2(saturate((_388 * _70.x) + _57), saturate((_388 * _70.y) + _58)), 0.0f);
    _405 = 1.0f / ((max((_64 - float(_395.w)), 0.0f) * 3.0f) + 1.0f);
    _425 = _91 * (_92 + 0.2857142984867096f);
    min16float4 _432 = t2.SampleLevel(s6, float2(saturate((_425 * _70.x) + _57), saturate((_425 * _70.y) + _58)), 0.0f);
    _442 = 1.0f / ((max((_64 - float(_432.w)), 0.0f) * 3.0f) + 1.0f);
    _462 = _91 * (_92 + 0.4285714626312256f);
    min16float4 _469 = t2.SampleLevel(s6, float2(saturate((_462 * _70.x) + _57), saturate((_462 * _70.y) + _58)), 0.0f);
    _479 = 1.0f / ((max((_64 - float(_469.w)), 0.0f) * 3.0f) + 1.0f);
    _499 = _91 * (_92 + 0.5714285969734192f);
    min16float4 _506 = t2.SampleLevel(s6, float2(saturate((_499 * _70.x) + _57), saturate((_499 * _70.y) + _58)), 0.0f);
    _516 = 1.0f / ((max((_64 - float(_506.w)), 0.0f) * 3.0f) + 1.0f);
    _536 = _91 * (_92 + 0.7142857313156128f);
    min16float4 _543 = t2.SampleLevel(s6, float2(saturate((_536 * _70.x) + _57), saturate((_536 * _70.y) + _58)), 0.0f);
    _553 = 1.0f / ((max((_64 - float(_543.w)), 0.0f) * 3.0f) + 1.0f);
    _573 = _91 * (_92 + 0.8571429252624512f);
    min16float4 _580 = t2.SampleLevel(s6, float2(saturate((_573 * _70.x) + _57), saturate((_573 * _70.y) + _58)), 0.0f);
    _590 = 1.0f / ((max((_64 - float(_580.w)), 0.0f) * 3.0f) + 1.0f);
    _608 = half(_590 + float(half(_553 + float(half(_516 + float(half(_479 + float(half(_442 + float(half(_405 + float(half(_368 + float(half(_332 + float(half(_295 + float(half(_258 + float(half(_221 + float(half(_184 + float(half(_147 + float(half(_111 + 1.0f)))))))))))))))))))))))))));
    _614 = saturate((_73 + -0.0002500000118743628f) * 3999.999755859375f);
    _700 = 0.0f;
    _701 = (half)(half((_614 * (float((half)(half((float(_580.x) * _590) + float(half((float(_543.x) * _553) + float(half((float(_506.x) * _516) + float(half((float(_469.x) * _479) + float(half((float(_432.x) * _442) + float(half((float(_395.x) * _405) + float(half((float(_358.x) * _368) + float(half((float(_322.x) * _332) + float(half((float(_285.x) * _295) + float(half((float(_248.x) * _258) + float(half((float(_211.x) * _221) + float(half((float(_174.x) * _184) + float(half((float(_137.x) * _147) + float(half((float(_101.x) * _111) + _118)))))))))))))))))))))))))))) / _608) - _118)) + _118));
    _702 = (half)(half((_614 * (float((half)(half((float(_580.y) * _590) + float(half((float(_543.y) * _553) + float(half((float(_506.y) * _516) + float(half((float(_469.y) * _479) + float(half((float(_432.y) * _442) + float(half((float(_395.y) * _405) + float(half((float(_358.y) * _368) + float(half((float(_322.y) * _332) + float(half((float(_285.y) * _295) + float(half((float(_248.y) * _258) + float(half((float(_211.y) * _221) + float(half((float(_174.y) * _184) + float(half((float(_137.y) * _147) + float(half((float(_101.y) * _111) + _119)))))))))))))))))))))))))))) / _608) - _119)) + _119));
    _703 = (half)(half(((float((half)(half((float(_580.z) * _590) + float(half((float(_543.z) * _553) + float(half((float(_506.z) * _516) + float(half((float(_469.z) * _479) + float(half((float(_432.z) * _442) + float(half((float(_395.z) * _405) + float(half((float(_358.z) * _368) + float(half((float(_322.z) * _332) + float(half((float(_285.z) * _295) + float(half((float(_248.z) * _258) + float(half((float(_211.z) * _221) + float(half((float(_174.z) * _184) + float(half((float(_137.z) * _147) + float(half((float(_101.z) * _111) + _120)))))))))))))))))))))))))))) / _608) - _120) * _614) + _120));
  } else {
    _644 = abs((1.0f - saturate((cb_misc_256.z * _64) - cb_misc_256.y)) - saturate((cb_misc_256.w * _64) - cb_misc_256.x));
    _648 = 0.5f - (saturate(_73 * 3999.999755859375f) * 0.5f);
    _650 = half(_644 + -0.5f);
    _654 = _648 * cb_misc_000.x;
    _655 = _648 * cb_misc_000.y;
    _656 = _57 - _654;
    _657 = _58 - _655;
    min16float4 _658 = t2.SampleLevel(s6, float2(_656, _657), 0.0f);
    _662 = _654 + _57;
    min16float4 _663 = t2.SampleLevel(s6, float2(_662, _657), 0.0f);
    _667 = _655 + _58;
    min16float4 _668 = t2.SampleLevel(s6, float2(_656, _667), 0.0f);
    min16float4 _672 = t2.SampleLevel(s6, float2(_662, _667), 0.0f);
    _676 = 1.0h - _650;
    _689 = _650 * 0.25h;
    _700 = _644;
    _701 = (half)(max(((half)(((half)(((half)(((half)(((half)((half)(_663.x) + (half)(_658.x))) + (half)(_668.x))) + (half)(_672.x))) * _689)) + ((half)(_676 * (half)(_59.x))))), 0.0h));
    _702 = (half)(max(((half)(((half)(((half)(((half)(((half)((half)(_663.y) + (half)(_658.y))) + (half)(_668.y))) + (half)(_672.y))) * _689)) + ((half)(_676 * (half)(_59.y))))), 0.0h));
    _703 = (half)(max(((half)(((half)(((half)(((half)(((half)((half)(_663.z) + (half)(_658.z))) + (half)(_668.z))) + (half)(_672.z))) * _689)) + ((half)(_676 * (half)(_59.z))))), 0.0h));
  }
  if (RENODX_TONE_MAP_TYPE != 0) {
    float3 input_color = float3(_701, _702, _703);
    SV_Target = RenoDX(input_color, float2(_18, _19), _700);
    return SV_Target;
  }

  _722 = _57 - cb_misc_000.x;
  _723 = _58 - cb_misc_000.y;
  min16float4 _724 = t5.Sample(s6, float2(_722, _723));
  _728 = cb_misc_000.y + _58;
  min16float4 _729 = t5.Sample(s6, float2(_722, _728));
  _736 = cb_misc_000.x + _57;
  min16float4 _737 = t5.Sample(s6, float2(_736, _728));
  min16float4 _744 = t5.Sample(s6, float2(_736, _723));
  _758 = exp2(cb_misc_336.y);
  _761 = half((_758 * 0.0416666679084301f) * ((((((float4)(t4.Sample(s5, float2(_57, (((cb_misc_016.x / cb_misc_016.y) * (_58 + -0.5f)) + 0.5f))))).w) * 20.0f) * cb_instance_016.x) + 1.0f));
  _765 = float(_761 * ((half)(((half)(((half)((half)(_729.x) + (half)(_724.x))) + (half)(_737.x))) + (half)(_744.x))));
  _766 = float(_761 * ((half)(((half)(((half)((half)(_729.y) + (half)(_724.y))) + (half)(_737.y))) + (half)(_744.y))));
  _767 = float(_761 * ((half)(((half)(((half)((half)(_729.z) + (half)(_724.z))) + (half)(_737.z))) + (half)(_744.z))));
  _768 = _765 + float(min(_701, 16384.0h));
  _769 = _766 + float(min(_702, 16384.0h));
  _770 = _767 + float(min(_703, 16384.0h));
  _777 = cb_misc_320.x - _18;
  _779 = (cb_misc_000.w / cb_misc_000.z) * (cb_misc_320.y - _19);
  _789 = saturate((sqrt((_779 * _779) + (_777 * _777)) - (cb_misc_320.z * 0.949999988079071f)) / (cb_misc_320.z * 0.09999996423721313f));
  _795 = ((_789 * _789) * (3.0f - (_789 * 2.0f))) * cb_misc_320.w;
  _805 = (((_765 / _758) - _768) * _795) + _768;
  _806 = (((_766 / _758) - _769) * _795) + _769;
  _807 = (((_767 / _758) - _770) * _795) + _770;
  _810 = _805 * 1.4142135381698608f;
  _811 = _806 * 1.4142135381698608f;
  _812 = _807 * 1.4142135381698608f;
  _867 = t6.Sample(s5, float2(_18, _19));
  _872 = t7.Sample(s5, float2(_18, _19));
  _884 = saturate(cb_instance_016.x * 40.0f);
  _885 = _884 * _867.w;
  _889 = saturate((cb_instance_016.y * _872.w) * _884);
  _896 = (_872.x * 0.14000000059604645f) + -0.5699999928474426f;
  _897 = (_872.y * 0.14000000059604645f) + -0.5699999928474426f;
  _899 = rsqrt(dot(float3(_896, _897, 1.0f), float3(_896, _897, 1.0f)));
  _911 = (dot(float3((-0.0f - cb_misc_272.x), (-0.0f - cb_misc_272.y), (-0.0f - cb_misc_272.z)), float3((_899 * _896), (_899 * _897), _899)) * 0.5f) + 1.0f;
  _919 = saturate(cb_misc_288.x);
  _938 = (saturate((_885 * 2.0f) + (_889 * (_872.w - _885))) * _885) * (min(_919, (dot(float3(_919, saturate(cb_misc_288.y), saturate(cb_misc_288.z)), float3(0.5f, 0.5f, 0.5f)) * 0.30000001192092896f)) + 0.10000000149011612f);
  _943 = ((_867.w * _867.w) * _885) * _938;
  _945 = 1.0f - (_885 * _885);
  _952 = _938 * ((saturate(max((_911 * _911), 0.25f)) * 0.4999999701976776f) + 0.4000000059604645f);
  _956 = (_952 * ((((((_872.z * 0.14000000059604645f) + -0.07000000029802322f) * _872.w) * _889) + (_885 * _867.x)) + _943)) + (_945 * max((((((((((_805 * 3830.7001953125f) + 6801.15234375f) * _810) + 1079.54736328125f) * _810) + 1.1614649295806885f) * _810) + -4.139374868827872e-05f) / ((((((((_805 * 1390.7225341796875f) + 4132.06640625f) * _810) + 2881.652099609375f) * _810) + 128.35911560058594f) * _810) + 1.0f)), 0.0f));
  _957 = (_952 * ((((((_872.w * 0.14000000059604645f) + -0.07000000029802322f) * _872.w) * _889) + (_885 * _867.y)) + _943)) + (_945 * max((((((((((_806 * 3830.7001953125f) + 6801.15234375f) * _811) + 1079.54736328125f) * _811) + 1.1614649295806885f) * _811) + -4.139374868827872e-05f) / ((((((((_806 * 1390.7225341796875f) + 4132.06640625f) * _811) + 2881.652099609375f) * _811) + 128.35911560058594f) * _811) + 1.0f)), 0.0f));
  _958 = (_952 * ((((_872.z * _872.w) * _889) + (_885 * _867.z)) + _943)) + (_945 * max((((((((((_807 * 3830.7001953125f) + 6801.15234375f) * _812) + 1079.54736328125f) * _812) + 1.1614649295806885f) * _812) + -4.139374868827872e-05f) / ((((((((_807 * 1390.7225341796875f) + 4132.06640625f) * _812) + 2881.652099609375f) * _812) + 128.35911560058594f) * _812) + 1.0f)), 0.0f));
  _961 = max(max(max(_956, _957), _958), 9.999999974752427e-07f);
  _972 = select((abs(1.0f - _961) < 0.5249999761581421f), ((((5.809524059295654f - (_961 * 1.9047620296478271f)) * _961) + -0.42976200580596924f) * 0.25f), saturate(_961)) / _961;
  _973 = _956 * _972;
  _974 = _957 * _972;
  _975 = _958 * _972;
  min16float4 _976 = t3.Sample(s6, float3(_975, _974, _973));
  _995 = saturate((_973 + -1.0f) + (float(_976.z) * 2.0f)) / _972;
  _996 = saturate((_974 + -1.0f) + (float(_976.y) * 2.0f)) / _972;
  _997 = saturate((_975 + -1.0f) + (float(_976.x) * 2.0f)) / _972;
  _1030 = (((((((_795 * 2.0f) + _700) * 0.5f) + 0.5f) + cb_misc_704.x) * 0.008331298828125f) + 0.008331298828125f) * (frac(sin(dot(float2((cb_misc_576.w + _18), (cb_misc_576.w + _19)), float2(12.989800453186035f, 78.23300170898438f))) * 43758.546875f) + -0.5f);
  _1031 = _1030 + sqrt(max(0.0f, ((cb_misc_272.w * (2.700000047683716f - _995)) + _995)));
  _1032 = sqrt(max(0.0f, ((cb_misc_272.w * (2.700000047683716f - _996)) + _996))) + _1030;
  _1033 = sqrt(max(0.0f, ((cb_misc_272.w * (2.700000047683716f - _997)) + _997))) + _1030;
  min16float4 _1037 = t1.SampleLevel(s6, float2(_18, _19), 0.0f);
  _1045 = float(_1037.w);
  _1052 = max(6.103519990574569e-05f, (((_1031 * _1031) * _1045) + float(_1037.x)));
  _1053 = max(6.103519990574569e-05f, (((_1032 * _1032) * _1045) + float(_1037.y)));
  _1054 = max(6.103519990574569e-05f, (((_1033 * _1033) * _1045) + float(_1037.z)));
  _1076 = select((_1052 > 0.040449999272823334f), exp2(log2((_1052 * 0.9478672742843628f) + 0.05213269963860512f) * 2.4000000953674316f), (_1052 * 0.07739938050508499f));
  _1077 = select((_1053 > 0.040449999272823334f), exp2(log2((_1053 * 0.9478672742843628f) + 0.05213269963860512f) * 2.4000000953674316f), (_1053 * 0.07739938050508499f));
  _1078 = select((_1054 > 0.040449999272823334f), exp2(log2((_1054 * 0.9478672742843628f) + 0.05213269963860512f) * 2.4000000953674316f), (_1054 * 0.07739938050508499f));
  _1089 = cb_misc_704.y * 9.999999747378752e-05f;
  _1102 = exp2(log2(abs(_1089 * mad(0.04331360012292862f, _1078, mad(0.3292819857597351f, _1077, (_1076 * 0.627403974533081f))))) * 0.1593017578125f);
  _1103 = exp2(log2(abs(_1089 * mad(0.011361200362443924f, _1078, mad(0.9195399880409241f, _1077, (_1076 * 0.06909699738025665f))))) * 0.1593017578125f);
  _1104 = exp2(log2(abs(_1089 * mad(0.8955950140953064f, _1078, mad(0.08801320195198059f, _1077, (_1076 * 0.01639159955084324f))))) * 0.1593017578125f);
  SV_Target.x = exp2(log2(((_1102 * 18.8515625f) + 0.8359375f) / ((_1102 * 18.6875f) + 1.0f)) * 78.84375f);
  SV_Target.y = exp2(log2(((_1103 * 18.8515625f) + 0.8359375f) / ((_1103 * 18.6875f) + 1.0f)) * 78.84375f);
  SV_Target.z = exp2(log2(((_1104 * 18.8515625f) + 0.8359375f) / ((_1104 * 18.6875f) + 1.0f)) * 78.84375f);
  SV_Target.w = 1.0f;
  return SV_Target;
}