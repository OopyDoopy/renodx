#define USE_NO_FADE
#define USE_NVG_DUAL
#define USE_NO_LUT
#define OVERLAY_MASK t6
#define OVERLAY_MASK_NORMAL t7
#include "./tonemap.hlsli"

#if 0
Texture2D<float2> t0 : register(t0);

Texture2D<min16float4> t1 : register(t1);

Texture2D<min16float4> t2 : register(t2);

Texture2D<float4> t3 : register(t3);

Texture2D<float> t4 : register(t4);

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
  float _62;
  float _63;
  float2 _70;
  float _73;
  float _650;
  half _651;
  half _652;
  half _653;
  float _81;
  float _82;
  float _86;
  float _87;
  float _91;
  float _92;
  float _94;
  float _99;
  float _100;
  float _113;
  float _120;
  float _121;
  float _122;
  float _132;
  float _137;
  float _138;
  float _151;
  float _171;
  float _176;
  float _177;
  float _190;
  float _210;
  float _215;
  float _216;
  float _229;
  float _249;
  float _254;
  float _255;
  float _268;
  float _288;
  float _293;
  float _294;
  float _307;
  float _326;
  float _331;
  float _332;
  float _345;
  float _365;
  float _370;
  float _371;
  float _384;
  float _404;
  float _409;
  float _410;
  float _423;
  float _443;
  float _448;
  float _449;
  float _462;
  float _482;
  float _487;
  float _488;
  float _501;
  float _521;
  float _526;
  float _527;
  float _540;
  half _558;
  float _564;
  float _594;
  float _598;
  half _600;
  float _604;
  float _605;
  float _606;
  float _607;
  float _612;
  float _617;
  half _626;
  half _639;
  half _656;
  float _678;
  float _679;
  float _684;
  float _692;
  float _714;
  half _717;
  float _721;
  float _722;
  float _723;
  float _724;
  float _725;
  float _726;
  float _733;
  float _735;
  float _745;
  float _751;
  float _761;
  float _762;
  float _763;
  float4 _820;
  float4 _825;
  float _837;
  float _838;
  float _842;
  float _849;
  float _850;
  float _852;
  float _864;
  float _872;
  float _891;
  float _896;
  float _898;
  float _905;
  float _934;
  float _935;
  float _936;
  float _937;
  float _949;
  float _956;
  float _957;
  float _958;
  float _980;
  float _981;
  float _982;
  float _993;
  float _1006;
  float _1007;
  float _1008;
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
  _62 = _57 * cb_misc_032.x;
  _63 = _58 * cb_misc_032.y;
  min16float4 _66 = t2.SampleLevel(s6, float2(_57, _58), 0.0f);
  _70 = t0.Sample(s6, float2(_62, _63));
  _73 = dot(float2(_70.x, _70.y), float2(_70.x, _70.y));
  [branch]
  if (_73 > 0.0002500000118743628f) {
    _81 = SV_Position.y * 0.00023148147738538682f;
    _82 = (SV_Position.x * 0.00023148147738538682f) + 0.25f;
    _86 = frac(dot(float2((_82 * _82), (_81 * _81)), float2(3571.0f, 3571.0f)));
    _87 = _86 * _86;
    _91 = cb_instance_016.w * (1.0f / ((sqrt(_73) * 4.0f) + 1.0f));
    _92 = frac(dot(float2(_87, _87), float2(3571.0f, 3571.0f))) * 0.3333333432674408f;
    _94 = _91 * (_92 + -1.1666667461395264f);
    _99 = saturate((_94 * _70.x) + _57);
    _100 = saturate((_94 * _70.y) + _58);
    min16float4 _105 = t2.SampleLevel(s6, float2(_99, _100), 0.0f);
    _113 = 1.0f / ((max((((t4.SampleLevel(s6, float2(_62, _63), 0.0f)).x) - ((t4.SampleLevel(s6, float2((cb_misc_032.x * _99), (cb_misc_032.y * _100)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _120 = float(_66.x);
    _121 = float(_66.y);
    _122 = float(_66.z);
    _132 = _91 * (_92 + -1.0f);
    _137 = saturate((_132 * _70.x) + _57);
    _138 = saturate((_132 * _70.y) + _58);
    min16float4 _143 = t2.SampleLevel(s6, float2(_137, _138), 0.0f);
    _151 = 1.0f / ((max((((t4.SampleLevel(s6, float2(_62, _63), 0.0f)).x) - ((t4.SampleLevel(s6, float2((cb_misc_032.x * _137), (cb_misc_032.y * _138)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _171 = _91 * (_92 + -0.8333333730697632f);
    _176 = saturate((_171 * _70.x) + _57);
    _177 = saturate((_171 * _70.y) + _58);
    min16float4 _182 = t2.SampleLevel(s6, float2(_176, _177), 0.0f);
    _190 = 1.0f / ((max((((t4.SampleLevel(s6, float2(_62, _63), 0.0f)).x) - ((t4.SampleLevel(s6, float2((cb_misc_032.x * _176), (cb_misc_032.y * _177)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _210 = _91 * (_92 + -0.6666666865348816f);
    _215 = saturate((_210 * _70.x) + _57);
    _216 = saturate((_210 * _70.y) + _58);
    min16float4 _221 = t2.SampleLevel(s6, float2(_215, _216), 0.0f);
    _229 = 1.0f / ((max((((t4.SampleLevel(s6, float2(_62, _63), 0.0f)).x) - ((t4.SampleLevel(s6, float2((cb_misc_032.x * _215), (cb_misc_032.y * _216)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _249 = _91 * (_92 + -0.5f);
    _254 = saturate((_249 * _70.x) + _57);
    _255 = saturate((_249 * _70.y) + _58);
    min16float4 _260 = t2.SampleLevel(s6, float2(_254, _255), 0.0f);
    _268 = 1.0f / ((max((((t4.SampleLevel(s6, float2(_62, _63), 0.0f)).x) - ((t4.SampleLevel(s6, float2((cb_misc_032.x * _254), (cb_misc_032.y * _255)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _288 = _91 * (_92 + -0.3333333432674408f);
    _293 = saturate((_288 * _70.x) + _57);
    _294 = saturate((_288 * _70.y) + _58);
    min16float4 _299 = t2.SampleLevel(s6, float2(_293, _294), 0.0f);
    _307 = 1.0f / ((max((((t4.SampleLevel(s6, float2(_62, _63), 0.0f)).x) - ((t4.SampleLevel(s6, float2((cb_misc_032.x * _293), (cb_misc_032.y * _294)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _326 = _92 * _91;
    _331 = saturate((_326 * _70.x) + _57);
    _332 = saturate((_326 * _70.y) + _58);
    min16float4 _337 = t2.SampleLevel(s6, float2(_331, _332), 0.0f);
    _345 = 1.0f / ((max((((t4.SampleLevel(s6, float2(_62, _63), 0.0f)).x) - ((t4.SampleLevel(s6, float2((cb_misc_032.x * _331), (cb_misc_032.y * _332)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _365 = _91 * (_92 + 0.1666666716337204f);
    _370 = saturate((_365 * _70.x) + _57);
    _371 = saturate((_365 * _70.y) + _58);
    min16float4 _376 = t2.SampleLevel(s6, float2(_370, _371), 0.0f);
    _384 = 1.0f / ((max((((t4.SampleLevel(s6, float2(_62, _63), 0.0f)).x) - ((t4.SampleLevel(s6, float2((cb_misc_032.x * _370), (cb_misc_032.y * _371)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _404 = _91 * (_92 + 0.3333333432674408f);
    _409 = saturate((_404 * _70.x) + _57);
    _410 = saturate((_404 * _70.y) + _58);
    min16float4 _415 = t2.SampleLevel(s6, float2(_409, _410), 0.0f);
    _423 = 1.0f / ((max((((t4.SampleLevel(s6, float2(_62, _63), 0.0f)).x) - ((t4.SampleLevel(s6, float2((cb_misc_032.x * _409), (cb_misc_032.y * _410)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _443 = _91 * (_92 + 0.5f);
    _448 = saturate((_443 * _70.x) + _57);
    _449 = saturate((_443 * _70.y) + _58);
    min16float4 _454 = t2.SampleLevel(s6, float2(_448, _449), 0.0f);
    _462 = 1.0f / ((max((((t4.SampleLevel(s6, float2(_62, _63), 0.0f)).x) - ((t4.SampleLevel(s6, float2((cb_misc_032.x * _448), (cb_misc_032.y * _449)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _482 = _91 * (_92 + 0.6666666865348816f);
    _487 = saturate((_482 * _70.x) + _57);
    _488 = saturate((_482 * _70.y) + _58);
    min16float4 _493 = t2.SampleLevel(s6, float2(_487, _488), 0.0f);
    _501 = 1.0f / ((max((((t4.SampleLevel(s6, float2(_62, _63), 0.0f)).x) - ((t4.SampleLevel(s6, float2((cb_misc_032.x * _487), (cb_misc_032.y * _488)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _521 = _91 * (_92 + 0.8333333730697632f);
    _526 = saturate((_521 * _70.x) + _57);
    _527 = saturate((_521 * _70.y) + _58);
    min16float4 _532 = t2.SampleLevel(s6, float2(_526, _527), 0.0f);
    _540 = 1.0f / ((max((((t4.SampleLevel(s6, float2(_62, _63), 0.0f)).x) - ((t4.SampleLevel(s6, float2((cb_misc_032.x * _526), (cb_misc_032.y * _527)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _558 = half(_540 + float(half(_501 + float(half(_462 + float(half(_423 + float(half(_384 + float(half(_345 + float(half(_307 + float(half(_268 + float(half(_229 + float(half(_190 + float(half(_151 + float(half(_113 + 1.0f)))))))))))))))))))))));
    _564 = saturate((_73 + -0.0002500000118743628f) * 3999.999755859375f);
    _650 = 0.0f;
    _651 = (half)(half((_564 * (float((half)(half((float(_532.x) * _540) + float(half((float(_493.x) * _501) + float(half((float(_454.x) * _462) + float(half((float(_415.x) * _423) + float(half((float(_376.x) * _384) + float(half((float(_337.x) * _345) + float(half((float(_299.x) * _307) + float(half((float(_260.x) * _268) + float(half((float(_221.x) * _229) + float(half((float(_182.x) * _190) + float(half((float(_143.x) * _151) + float(half((float(_105.x) * _113) + _120)))))))))))))))))))))))) / _558) - _120)) + _120));
    _652 = (half)(half((_564 * (float((half)(half((float(_532.y) * _540) + float(half((float(_493.y) * _501) + float(half((float(_454.y) * _462) + float(half((float(_415.y) * _423) + float(half((float(_376.y) * _384) + float(half((float(_337.y) * _345) + float(half((float(_299.y) * _307) + float(half((float(_260.y) * _268) + float(half((float(_221.y) * _229) + float(half((float(_182.y) * _190) + float(half((float(_143.y) * _151) + float(half((float(_105.y) * _113) + _121)))))))))))))))))))))))) / _558) - _121)) + _121));
    _653 = (half)(half(((float((half)(half((float(_532.z) * _540) + float(half((float(_493.z) * _501) + float(half((float(_454.z) * _462) + float(half((float(_415.z) * _423) + float(half((float(_376.z) * _384) + float(half((float(_337.z) * _345) + float(half((float(_299.z) * _307) + float(half((float(_260.z) * _268) + float(half((float(_221.z) * _229) + float(half((float(_182.z) * _190) + float(half((float(_143.z) * _151) + float(half((float(_105.z) * _113) + _122)))))))))))))))))))))))) / _558) - _122) * _564) + _122));
  } else {
    _594 = abs((1.0f - saturate((cb_misc_256.z * ((t4.SampleLevel(s6, float2(_62, _63), 0.0f)).x)) - cb_misc_256.y)) - saturate((cb_misc_256.w * ((t4.SampleLevel(s6, float2(_62, _63), 0.0f)).x)) - cb_misc_256.x));
    _598 = 0.5f - (saturate(_73 * 3999.999755859375f) * 0.5f);
    _600 = half(_594 + -0.5f);
    _604 = _598 * cb_misc_000.x;
    _605 = _598 * cb_misc_000.y;
    _606 = _57 - _604;
    _607 = _58 - _605;
    min16float4 _608 = t2.SampleLevel(s6, float2(_606, _607), 0.0f);
    _612 = _604 + _57;
    min16float4 _613 = t2.SampleLevel(s6, float2(_612, _607), 0.0f);
    _617 = _605 + _58;
    min16float4 _618 = t2.SampleLevel(s6, float2(_606, _617), 0.0f);
    min16float4 _622 = t2.SampleLevel(s6, float2(_612, _617), 0.0f);
    _626 = 1.0h - _600;
    _639 = _600 * 0.25h;
    _650 = _594;
    _651 = (half)(max(((half)(((half)(((half)(((half)(((half)((half)(_613.x) + (half)(_608.x))) + (half)(_618.x))) + (half)(_622.x))) * _639)) + ((half)(_626 * (half)(_66.x))))), 0.0h));
    _652 = (half)(max(((half)(((half)(((half)(((half)(((half)((half)(_613.y) + (half)(_608.y))) + (half)(_618.y))) + (half)(_622.y))) * _639)) + ((half)(_626 * (half)(_66.y))))), 0.0h));
    _653 = (half)(max(((half)(((half)(((half)(((half)(((half)((half)(_613.z) + (half)(_608.z))) + (half)(_618.z))) + (half)(_622.z))) * _639)) + ((half)(_626 * (half)(_66.z))))), 0.0h));
  }
  if (RENODX_TONE_MAP_TYPE != 0) {
    float3 input_color = float3(_651, _652, _653);
    SV_Target = RenoDX(input_color, float2(_18, _19), 0.f);
    return SV_Target;
  }

  _656 = 1.0h / ((half)(1.0h - (half)(dot(half3(_651, _652, _653), half3(0.29907227h, 0.58691406h, 0.11401367h)))));
  _678 = _57 - cb_misc_000.x;
  _679 = _58 - cb_misc_000.y;
  min16float4 _680 = t5.Sample(s6, float2(_678, _679));
  _684 = cb_misc_000.y + _58;
  min16float4 _685 = t5.Sample(s6, float2(_678, _684));
  _692 = cb_misc_000.x + _57;
  min16float4 _693 = t5.Sample(s6, float2(_692, _684));
  min16float4 _700 = t5.Sample(s6, float2(_692, _679));
  _714 = exp2(cb_misc_336.y);
  _717 = half((_714 * 0.0416666679084301f) * ((((((float4)(t3.Sample(s5, float2(_57, (((cb_misc_016.x / cb_misc_016.y) * (_58 + -0.5f)) + 0.5f))))).w) * 20.0f) * cb_instance_016.x) + 1.0f));
  _721 = float(_717 * ((half)(((half)(((half)((half)(_685.x) + (half)(_680.x))) + (half)(_693.x))) + (half)(_700.x))));
  _722 = float(_717 * ((half)(((half)(((half)((half)(_685.y) + (half)(_680.y))) + (half)(_693.y))) + (half)(_700.y))));
  _723 = float(_717 * ((half)(((half)(((half)((half)(_685.z) + (half)(_680.z))) + (half)(_693.z))) + (half)(_700.z))));
  _724 = _721 + float(min(((half)(_656 * _651)), 16384.0h));
  _725 = _722 + float(min(((half)(_656 * _652)), 16384.0h));
  _726 = _723 + float(min(((half)(_656 * _653)), 16384.0h));
  _733 = cb_misc_320.x - _18;
  _735 = (cb_misc_000.w / cb_misc_000.z) * (cb_misc_320.y - _19);
  _745 = saturate((sqrt((_735 * _735) + (_733 * _733)) - (cb_misc_320.z * 0.949999988079071f)) / (cb_misc_320.z * 0.09999996423721313f));
  _751 = ((_745 * _745) * (3.0f - (_745 * 2.0f))) * cb_misc_320.w;
  _761 = (((_721 / _714) - _724) * _751) + _724;
  _762 = (((_722 / _714) - _725) * _751) + _725;
  _763 = (((_723 / _714) - _726) * _751) + _726;
  _820 = t6.Sample(s5, float2(_18, _19));
  _825 = t7.Sample(s5, float2(_18, _19));
  _837 = saturate(cb_instance_016.x * 40.0f);
  _838 = _837 * _820.w;
  _842 = saturate((cb_instance_016.y * _825.w) * _837);
  _849 = (_825.x * 0.14000000059604645f) + -0.5699999928474426f;
  _850 = (_825.y * 0.14000000059604645f) + -0.5699999928474426f;
  _852 = rsqrt(dot(float3(_849, _850, 1.0f), float3(_849, _850, 1.0f)));
  _864 = (dot(float3((-0.0f - cb_misc_272.x), (-0.0f - cb_misc_272.y), (-0.0f - cb_misc_272.z)), float3((_852 * _849), (_852 * _850), _852)) * 0.5f) + 1.0f;
  _872 = saturate(cb_misc_288.x);
  _891 = (saturate((_838 * 2.0f) + (_842 * (_825.w - _838))) * _838) * (min(_872, (dot(float3(_872, saturate(cb_misc_288.y), saturate(cb_misc_288.z)), float3(0.5f, 0.5f, 0.5f)) * 0.30000001192092896f)) + 0.10000000149011612f);
  _896 = ((_820.w * _820.w) * _838) * _891;
  _898 = 1.0f - (_838 * _838);
  _905 = _891 * ((saturate(max((_864 * _864), 0.25f)) * 0.4999999701976776f) + 0.4000000059604645f);
  _934 = (((((((_751 * 2.0f) + _650) * 0.5f) + 0.5f) + cb_misc_704.x) * 0.008331298828125f) + 0.008331298828125f) * (frac(sin(dot(float2((cb_misc_576.w + _18), (cb_misc_576.w + _19)), float2(12.989800453186035f, 78.23300170898438f))) * 43758.546875f) + -0.5f);
  _935 = _934 + sqrt(max(0.0f, ((_905 * ((((((_825.z * 0.14000000059604645f) + -0.07000000029802322f) * _825.w) * _842) + (_838 * _820.x)) + _896)) + (_898 * saturate(((((((((_761 * 8.468000411987305f) + 1.0f) * _761) + -0.002956999931484461f) * _761) + 0.00010040000051958486f) * _761) + -1.2739999988298223e-07f) / ((((((((_761 * 8.360400199890137f) + 1.822700023651123f) * _761) + 0.21889999508857727f) * _761) + -0.0021170000545680523f) * _761) + 3.673000173876062e-05f))))));
  _936 = sqrt(max(0.0f, ((_905 * ((((((_825.w * 0.14000000059604645f) + -0.07000000029802322f) * _825.w) * _842) + (_838 * _820.y)) + _896)) + (_898 * saturate(((((((((_762 * 8.468000411987305f) + 1.0f) * _762) + -0.002956999931484461f) * _762) + 0.00010040000051958486f) * _762) + -1.2739999988298223e-07f) / ((((((((_762 * 8.360400199890137f) + 1.822700023651123f) * _762) + 0.21889999508857727f) * _762) + -0.0021170000545680523f) * _762) + 3.673000173876062e-05f)))))) + _934;
  _937 = sqrt(max(0.0f, ((_905 * ((((_825.z * _825.w) * _842) + (_838 * _820.z)) + _896)) + (_898 * saturate(((((((((_763 * 8.468000411987305f) + 1.0f) * _763) + -0.002956999931484461f) * _763) + 0.00010040000051958486f) * _763) + -1.2739999988298223e-07f) / ((((((((_763 * 8.360400199890137f) + 1.822700023651123f) * _763) + 0.21889999508857727f) * _763) + -0.0021170000545680523f) * _763) + 3.673000173876062e-05f)))))) + _934;
  min16float4 _941 = t1.SampleLevel(s6, float2(_18, _19), 0.0f);
  _949 = float(_941.w);
  _956 = max(6.103519990574569e-05f, (((_935 * _935) * _949) + float(_941.x)));
  _957 = max(6.103519990574569e-05f, (((_936 * _936) * _949) + float(_941.y)));
  _958 = max(6.103519990574569e-05f, (((_937 * _937) * _949) + float(_941.z)));
  _980 = select((_956 > 0.040449999272823334f), exp2(log2((_956 * 0.9478672742843628f) + 0.05213269963860512f) * 2.4000000953674316f), (_956 * 0.07739938050508499f));
  _981 = select((_957 > 0.040449999272823334f), exp2(log2((_957 * 0.9478672742843628f) + 0.05213269963860512f) * 2.4000000953674316f), (_957 * 0.07739938050508499f));
  _982 = select((_958 > 0.040449999272823334f), exp2(log2((_958 * 0.9478672742843628f) + 0.05213269963860512f) * 2.4000000953674316f), (_958 * 0.07739938050508499f));
  _993 = cb_misc_704.y * 9.999999747378752e-05f;
  _1006 = exp2(log2(abs(_993 * mad(0.04331360012292862f, _982, mad(0.3292819857597351f, _981, (_980 * 0.627403974533081f))))) * 0.1593017578125f);
  _1007 = exp2(log2(abs(_993 * mad(0.011361200362443924f, _982, mad(0.9195399880409241f, _981, (_980 * 0.06909699738025665f))))) * 0.1593017578125f);
  _1008 = exp2(log2(abs(_993 * mad(0.8955950140953064f, _982, mad(0.08801320195198059f, _981, (_980 * 0.01639159955084324f))))) * 0.1593017578125f);
  SV_Target.x = exp2(log2(((_1006 * 18.8515625f) + 0.8359375f) / ((_1006 * 18.6875f) + 1.0f)) * 78.84375f);
  SV_Target.y = exp2(log2(((_1007 * 18.8515625f) + 0.8359375f) / ((_1007 * 18.6875f) + 1.0f)) * 78.84375f);
  SV_Target.z = exp2(log2(((_1008 * 18.8515625f) + 0.8359375f) / ((_1008 * 18.6875f) + 1.0f)) * 78.84375f);
  SV_Target.w = 1.0f;
  return SV_Target;
}