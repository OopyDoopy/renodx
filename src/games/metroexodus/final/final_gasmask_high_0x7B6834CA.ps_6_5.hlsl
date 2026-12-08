#define USE_GASMASK
#define OVERLAY_MASK t7
#define OVERLAY_MASK_NORMAL t8
#include "./tonemap.hlsli"

#if 0
Texture2D<float2> t0 : register(t0);

Texture2D<min16float4> t1 : register(t1);

Texture2D<min16float4> t2 : register(t2);

Texture3D<min16float4> t3 : register(t3);

Texture2D<float4> t4 : register(t4);

Texture2D<float> t5 : register(t5);

Texture2D<min16float4> t6 : register(t6);

Texture2D<float4> t7 : register(t7);

Texture2D<float4> t8 : register(t8);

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
  float _19;
  float _20;
  float4 _21;
  float4 _23;
  float _29;
  float _30;
  float _31;
  float _33;
  float _38;
  float _39;
  float _43;
  float _48;
  float _58;
  float _59;
  float _63;
  float _64;
  float2 _71;
  float _74;
  float _573;
  half _574;
  half _575;
  half _576;
  float _82;
  float _83;
  float _87;
  float _88;
  float _92;
  float _93;
  float _95;
  float _100;
  float _101;
  float _114;
  float _121;
  float _122;
  float _123;
  float _133;
  float _138;
  float _139;
  float _152;
  float _172;
  float _177;
  float _178;
  float _191;
  float _211;
  float _216;
  float _217;
  float _230;
  float _250;
  float _255;
  float _256;
  float _269;
  float _288;
  float _293;
  float _294;
  float _307;
  float _327;
  float _332;
  float _333;
  float _346;
  float _366;
  float _371;
  float _372;
  float _385;
  float _405;
  float _410;
  float _411;
  float _424;
  float _444;
  float _449;
  float _450;
  float _463;
  half _481;
  float _487;
  float _517;
  float _521;
  half _523;
  float _527;
  float _528;
  float _529;
  float _530;
  float _535;
  float _540;
  half _549;
  half _562;
  half _579;
  float _601;
  float _602;
  float _607;
  float _615;
  float _635;
  half _638;
  float _642;
  float _643;
  float _644;
  float _645;
  float _646;
  float _647;
  float _654;
  float _656;
  float _666;
  float _672;
  float _682;
  float _683;
  float _684;
  float _687;
  float _688;
  float _689;
  float _755;
  float _762;
  float _763;
  float _765;
  float _777;
  float _785;
  float _804;
  float _809;
  float _811;
  float _818;
  float _822;
  float _823;
  float _824;
  float _827;
  float _838;
  float _839;
  float _840;
  float _841;
  float _861;
  float _862;
  float _863;
  float _896;
  float _897;
  float _898;
  float _899;
  float _911;
  float _924;
  float _925;
  float _926;
  float _937;
  float _950;
  float _951;
  float _952;
  _19 = cb_misc_048.x * SV_Position.x;
  _20 = cb_misc_048.y * SV_Position.y;
  _21 = t7.Sample(s5, float2(_19, _20));
  _23 = t8.Sample(s5, float2(_19, _20));
  _29 = (_23.x * 0.2800000011920929f) + -0.14000000059604645f;
  _30 = _23.y * 0.2800000011920929f;
  _31 = _30 + -0.14000000059604645f;
  _33 = (_23.z * 6.720000267028809f) + -3.3600001335144043f;
  _38 = saturate(cb_instance_016.x * 40.0f);
  _39 = _38 * _21.w;
  _43 = saturate(((-0.0f - _29) - _31) + _39);
  _48 = saturate(-0.0f - ((_33 * cb_instance_016.y) * _38));
  _58 = (((_48 * (_33 - _29)) + _29) * _43) + _19;
  _59 = (((_48 * ((-3.2200000286102295f - _30) + (_23.w * 6.720000267028809f))) + _31) * _43) + _20;
  _63 = _58 * cb_misc_032.x;
  _64 = _59 * cb_misc_032.y;
  min16float4 _67 = t2.SampleLevel(s6, float2(_58, _59), 0.0f);
  _71 = t0.Sample(s6, float2(_63, _64));
  _74 = dot(float2(_71.x, _71.y), float2(_71.x, _71.y));
  [branch]
  if (_74 > 0.0002500000118743628f) {
    _82 = SV_Position.y * 0.00023148147738538682f;
    _83 = (SV_Position.x * 0.00023148147738538682f) + 0.25f;
    _87 = frac(dot(float2((_83 * _83), (_82 * _82)), float2(3571.0f, 3571.0f)));
    _88 = _87 * _87;
    _92 = cb_instance_016.w * (1.0f / ((sqrt(_74) * 4.0f) + 1.0f));
    _93 = frac(dot(float2(_88, _88), float2(3571.0f, 3571.0f))) * 0.4000000059604645f;
    _95 = _92 * (_93 + -1.2000000476837158f);
    _100 = saturate((_95 * _71.x) + _58);
    _101 = saturate((_95 * _71.y) + _59);
    min16float4 _106 = t2.SampleLevel(s6, float2(_100, _101), 0.0f);
    _114 = 1.0f / ((max((((t5.SampleLevel(s6, float2(_63, _64), 0.0f)).x) - ((t5.SampleLevel(s6, float2((cb_misc_032.x * _100), (cb_misc_032.y * _101)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _121 = float(_67.x);
    _122 = float(_67.y);
    _123 = float(_67.z);
    _133 = _92 * (_93 + -1.0f);
    _138 = saturate((_133 * _71.x) + _58);
    _139 = saturate((_133 * _71.y) + _59);
    min16float4 _144 = t2.SampleLevel(s6, float2(_138, _139), 0.0f);
    _152 = 1.0f / ((max((((t5.SampleLevel(s6, float2(_63, _64), 0.0f)).x) - ((t5.SampleLevel(s6, float2((cb_misc_032.x * _138), (cb_misc_032.y * _139)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _172 = _92 * (_93 + -0.800000011920929f);
    _177 = saturate((_172 * _71.x) + _58);
    _178 = saturate((_172 * _71.y) + _59);
    min16float4 _183 = t2.SampleLevel(s6, float2(_177, _178), 0.0f);
    _191 = 1.0f / ((max((((t5.SampleLevel(s6, float2(_63, _64), 0.0f)).x) - ((t5.SampleLevel(s6, float2((cb_misc_032.x * _177), (cb_misc_032.y * _178)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _211 = _92 * (_93 + -0.6000000238418579f);
    _216 = saturate((_211 * _71.x) + _58);
    _217 = saturate((_211 * _71.y) + _59);
    min16float4 _222 = t2.SampleLevel(s6, float2(_216, _217), 0.0f);
    _230 = 1.0f / ((max((((t5.SampleLevel(s6, float2(_63, _64), 0.0f)).x) - ((t5.SampleLevel(s6, float2((cb_misc_032.x * _216), (cb_misc_032.y * _217)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _250 = _92 * (_93 + -0.4000000059604645f);
    _255 = saturate((_250 * _71.x) + _58);
    _256 = saturate((_250 * _71.y) + _59);
    min16float4 _261 = t2.SampleLevel(s6, float2(_255, _256), 0.0f);
    _269 = 1.0f / ((max((((t5.SampleLevel(s6, float2(_63, _64), 0.0f)).x) - ((t5.SampleLevel(s6, float2((cb_misc_032.x * _255), (cb_misc_032.y * _256)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _288 = _93 * _92;
    _293 = saturate((_288 * _71.x) + _58);
    _294 = saturate((_288 * _71.y) + _59);
    min16float4 _299 = t2.SampleLevel(s6, float2(_293, _294), 0.0f);
    _307 = 1.0f / ((max((((t5.SampleLevel(s6, float2(_63, _64), 0.0f)).x) - ((t5.SampleLevel(s6, float2((cb_misc_032.x * _293), (cb_misc_032.y * _294)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _327 = _92 * (_93 + 0.20000000298023224f);
    _332 = saturate((_327 * _71.x) + _58);
    _333 = saturate((_327 * _71.y) + _59);
    min16float4 _338 = t2.SampleLevel(s6, float2(_332, _333), 0.0f);
    _346 = 1.0f / ((max((((t5.SampleLevel(s6, float2(_63, _64), 0.0f)).x) - ((t5.SampleLevel(s6, float2((cb_misc_032.x * _332), (cb_misc_032.y * _333)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _366 = _92 * (_93 + 0.4000000059604645f);
    _371 = saturate((_366 * _71.x) + _58);
    _372 = saturate((_366 * _71.y) + _59);
    min16float4 _377 = t2.SampleLevel(s6, float2(_371, _372), 0.0f);
    _385 = 1.0f / ((max((((t5.SampleLevel(s6, float2(_63, _64), 0.0f)).x) - ((t5.SampleLevel(s6, float2((cb_misc_032.x * _371), (cb_misc_032.y * _372)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _405 = _92 * (_93 + 0.6000000238418579f);
    _410 = saturate((_405 * _71.x) + _58);
    _411 = saturate((_405 * _71.y) + _59);
    min16float4 _416 = t2.SampleLevel(s6, float2(_410, _411), 0.0f);
    _424 = 1.0f / ((max((((t5.SampleLevel(s6, float2(_63, _64), 0.0f)).x) - ((t5.SampleLevel(s6, float2((cb_misc_032.x * _410), (cb_misc_032.y * _411)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _444 = _92 * (_93 + 0.800000011920929f);
    _449 = saturate((_444 * _71.x) + _58);
    _450 = saturate((_444 * _71.y) + _59);
    min16float4 _455 = t2.SampleLevel(s6, float2(_449, _450), 0.0f);
    _463 = 1.0f / ((max((((t5.SampleLevel(s6, float2(_63, _64), 0.0f)).x) - ((t5.SampleLevel(s6, float2((cb_misc_032.x * _449), (cb_misc_032.y * _450)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _481 = half(_463 + float(half(_424 + float(half(_385 + float(half(_346 + float(half(_307 + float(half(_269 + float(half(_230 + float(half(_191 + float(half(_152 + float(half(_114 + 1.0f)))))))))))))))))));
    _487 = saturate((_74 + -0.0002500000118743628f) * 3999.999755859375f);
    _573 = 0.0f;
    _574 = (half)(half((_487 * (float((half)(half((float(_455.x) * _463) + float(half((float(_416.x) * _424) + float(half((float(_377.x) * _385) + float(half((float(_338.x) * _346) + float(half((float(_299.x) * _307) + float(half((float(_261.x) * _269) + float(half((float(_222.x) * _230) + float(half((float(_183.x) * _191) + float(half((float(_144.x) * _152) + float(half((float(_106.x) * _114) + _121)))))))))))))))))))) / _481) - _121)) + _121));
    _575 = (half)(half((_487 * (float((half)(half((float(_455.y) * _463) + float(half((float(_416.y) * _424) + float(half((float(_377.y) * _385) + float(half((float(_338.y) * _346) + float(half((float(_299.y) * _307) + float(half((float(_261.y) * _269) + float(half((float(_222.y) * _230) + float(half((float(_183.y) * _191) + float(half((float(_144.y) * _152) + float(half((float(_106.y) * _114) + _122)))))))))))))))))))) / _481) - _122)) + _122));
    _576 = (half)(half(((float((half)(half((float(_455.z) * _463) + float(half((float(_416.z) * _424) + float(half((float(_377.z) * _385) + float(half((float(_338.z) * _346) + float(half((float(_299.z) * _307) + float(half((float(_261.z) * _269) + float(half((float(_222.z) * _230) + float(half((float(_183.z) * _191) + float(half((float(_144.z) * _152) + float(half((float(_106.z) * _114) + _123)))))))))))))))))))) / _481) - _123) * _487) + _123));
  } else {
    _517 = abs((1.0f - saturate((cb_misc_256.z * ((t5.SampleLevel(s6, float2(_63, _64), 0.0f)).x)) - cb_misc_256.y)) - saturate((cb_misc_256.w * ((t5.SampleLevel(s6, float2(_63, _64), 0.0f)).x)) - cb_misc_256.x));
    _521 = 0.5f - (saturate(_74 * 3999.999755859375f) * 0.5f);
    _523 = half(_517 + -0.5f);
    _527 = _521 * cb_misc_000.x;
    _528 = _521 * cb_misc_000.y;
    _529 = _58 - _527;
    _530 = _59 - _528;
    min16float4 _531 = t2.SampleLevel(s6, float2(_529, _530), 0.0f);
    _535 = _527 + _58;
    min16float4 _536 = t2.SampleLevel(s6, float2(_535, _530), 0.0f);
    _540 = _528 + _59;
    min16float4 _541 = t2.SampleLevel(s6, float2(_529, _540), 0.0f);
    min16float4 _545 = t2.SampleLevel(s6, float2(_535, _540), 0.0f);
    _549 = 1.0h - _523;
    _562 = _523 * 0.25h;
    _573 = _517;
    _574 = (half)(max(((half)(((half)(((half)(((half)(((half)((half)(_536.x) + (half)(_531.x))) + (half)(_541.x))) + (half)(_545.x))) * _562)) + ((half)(_549 * (half)(_67.x))))), 0.0h));
    _575 = (half)(max(((half)(((half)(((half)(((half)(((half)((half)(_536.y) + (half)(_531.y))) + (half)(_541.y))) + (half)(_545.y))) * _562)) + ((half)(_549 * (half)(_67.y))))), 0.0h));
    _576 = (half)(max(((half)(((half)(((half)(((half)(((half)((half)(_536.z) + (half)(_531.z))) + (half)(_541.z))) + (half)(_545.z))) * _562)) + ((half)(_549 * (half)(_67.z))))), 0.0h));
  }

  if (RENODX_TONE_MAP_TYPE != 0) {
    float3 input_color = float3(_574, _575, _576);
    SV_Target = RenoDX(input_color, float2(_19, _20), _573);
    return SV_Target;
  }

  _579 = 1.0h / ((half)(1.0h - (half)(dot(half3(_574, _575, _576), half3(0.29907227h, 0.58691406h, 0.11401367h)))));
  _601 = _58 - cb_misc_000.x;
  _602 = _59 - cb_misc_000.y;
  min16float4 _603 = t6.Sample(s6, float2(_601, _602));
  _607 = cb_misc_000.y + _59;
  min16float4 _608 = t6.Sample(s6, float2(_601, _607));
  _615 = cb_misc_000.x + _58;
  min16float4 _616 = t6.Sample(s6, float2(_615, _607));
  min16float4 _623 = t6.Sample(s6, float2(_615, _602));
  _635 = exp2(cb_misc_336.y);
  _638 = half((_635 * 0.0416666679084301f) * ((((((float4)(t4.Sample(s5, float2(_58, (((cb_misc_016.x / cb_misc_016.y) * (_59 + -0.5f)) + 0.5f))))).w) * 20.0f) * cb_instance_016.x) + 1.0f));
  _642 = float(_638 * ((half)(((half)(((half)((half)(_608.x) + (half)(_603.x))) + (half)(_616.x))) + (half)(_623.x))));
  _643 = float(_638 * ((half)(((half)(((half)((half)(_608.y) + (half)(_603.y))) + (half)(_616.y))) + (half)(_623.y))));
  _644 = float(_638 * ((half)(((half)(((half)((half)(_608.z) + (half)(_603.z))) + (half)(_616.z))) + (half)(_623.z))));
  _645 = _642 + float(min(((half)(_579 * _574)), 16384.0h));
  _646 = _643 + float(min(((half)(_579 * _575)), 16384.0h));
  _647 = _644 + float(min(((half)(_579 * _576)), 16384.0h));
  _654 = cb_misc_320.x - _19;
  _656 = (cb_misc_000.w / cb_misc_000.z) * (cb_misc_320.y - _20);
  _666 = saturate((sqrt((_656 * _656) + (_654 * _654)) - (cb_misc_320.z * 0.949999988079071f)) / (cb_misc_320.z * 0.09999996423721313f));
  _672 = ((_666 * _666) * (3.0f - (_666 * 2.0f))) * cb_misc_320.w;
  _682 = (((_642 / _635) - _645) * _672) + _645;
  _683 = (((_643 / _635) - _646) * _672) + _646;
  _684 = (((_644 / _635) - _647) * _672) + _647;

  _687 = _682 * 1.4142135381698608f;
  _688 = _683 * 1.4142135381698608f;
  _689 = _684 * 1.4142135381698608f;
  _755 = saturate((cb_instance_016.y * _23.w) * _38);
  _762 = (_23.x * 0.14000000059604645f) + -0.5699999928474426f;
  _763 = (_23.y * 0.14000000059604645f) + -0.5699999928474426f;
  _765 = rsqrt(dot(float3(_762, _763, 1.0f), float3(_762, _763, 1.0f)));
  _777 = (dot(float3((-0.0f - cb_misc_272.x), (-0.0f - cb_misc_272.y), (-0.0f - cb_misc_272.z)), float3((_765 * _762), (_765 * _763), _765)) * 0.5f) + 1.0f;
  _785 = saturate(cb_misc_288.x);
  _804 = (saturate((_39 * 2.0f) + (_755 * (_23.w - _39))) * _39) * (min(_785, (dot(float3(_785, saturate(cb_misc_288.y), saturate(cb_misc_288.z)), float3(0.5f, 0.5f, 0.5f)) * 0.30000001192092896f)) + 0.10000000149011612f);
  _809 = ((_21.w * _21.w) * _39) * _804;
  _811 = 1.0f - (_39 * _39);
  _818 = _804 * ((saturate(max((_777 * _777), 0.25f)) * 0.4999999701976776f) + 0.4000000059604645f);
  _822 = (_818 * ((((((_23.z * 0.14000000059604645f) + -0.07000000029802322f) * _23.w) * _755) + (_39 * _21.x)) + _809)) + (_811 * max((((((((((_682 * 3830.7001953125f) + 6801.15234375f) * _687) + 1079.54736328125f) * _687) + 1.1614649295806885f) * _687) + -4.139374868827872e-05f) / ((((((((_682 * 1390.7225341796875f) + 4132.06640625f) * _687) + 2881.652099609375f) * _687) + 128.35911560058594f) * _687) + 1.0f)), 0.0f));
  _823 = (_818 * ((((((_23.w * 0.14000000059604645f) + -0.07000000029802322f) * _23.w) * _755) + (_39 * _21.y)) + _809)) + (_811 * max((((((((((_683 * 3830.7001953125f) + 6801.15234375f) * _688) + 1079.54736328125f) * _688) + 1.1614649295806885f) * _688) + -4.139374868827872e-05f) / ((((((((_683 * 1390.7225341796875f) + 4132.06640625f) * _688) + 2881.652099609375f) * _688) + 128.35911560058594f) * _688) + 1.0f)), 0.0f));
  _824 = (_818 * ((((_23.z * _23.w) * _755) + (_39 * _21.z)) + _809)) + (_811 * max((((((((((_684 * 3830.7001953125f) + 6801.15234375f) * _689) + 1079.54736328125f) * _689) + 1.1614649295806885f) * _689) + -4.139374868827872e-05f) / ((((((((_684 * 1390.7225341796875f) + 4132.06640625f) * _689) + 2881.652099609375f) * _689) + 128.35911560058594f) * _689) + 1.0f)), 0.0f));
  _827 = max(max(max(_822, _823), _824), 9.999999974752427e-07f);
  _838 = select((abs(1.0f - _827) < 0.5249999761581421f), ((((5.809524059295654f - (_827 * 1.9047620296478271f)) * _827) + -0.42976200580596924f) * 0.25f), saturate(_827)) / _827;
  _839 = _822 * _838;
  _840 = _823 * _838;
  _841 = _824 * _838;
  min16float4 _842 = t3.Sample(s6, float3(_841, _840, _839));
  _861 = saturate((_839 + -1.0f) + (float(_842.z) * 2.0f)) / _838;
  _862 = saturate((_840 + -1.0f) + (float(_842.y) * 2.0f)) / _838;
  _863 = saturate((_841 + -1.0f) + (float(_842.x) * 2.0f)) / _838;
  //UI Blending
  _896 = (((((((_672 * 2.0f) + _573) * 0.5f) + 0.5f) + cb_misc_704.x) * 0.008331298828125f) + 0.008331298828125f) * (frac(sin(dot(float2((cb_misc_576.w + _19), (cb_misc_576.w + _20)), float2(12.989800453186035f, 78.23300170898438f))) * 43758.546875f) + -0.5f);
  _897 = _896 + sqrt(max(0.0f, ((cb_misc_272.w * (2.700000047683716f - _861)) + _861)));
  _898 = sqrt(max(0.0f, ((cb_misc_272.w * (2.700000047683716f - _862)) + _862))) + _896;
  _899 = sqrt(max(0.0f, ((cb_misc_272.w * (2.700000047683716f - _863)) + _863))) + _896;
  min16float4 _903 = t1.SampleLevel(s6, float2(_19, _20), 0.0f);
  _911 = float(_903.w);
  _924 = exp2(log2(((_897 * _897) * _911) + float(_903.x)) * 2.200000047683716f);
  _925 = exp2(log2(((_898 * _898) * _911) + float(_903.y)) * 2.200000047683716f);
  _926 = exp2(log2(((_899 * _899) * _911) + float(_903.z)) * 2.200000047683716f);
  _937 = cb_misc_704.y * 9.999999747378752e-05f;
  _950 = exp2(log2(abs(_937 * mad(0.04331360012292862f, _926, mad(0.3292819857597351f, _925, (_924 * 0.627403974533081f))))) * 0.1593017578125f);
  _951 = exp2(log2(abs(_937 * mad(0.011361200362443924f, _926, mad(0.9195399880409241f, _925, (_924 * 0.06909699738025665f))))) * 0.1593017578125f);
  _952 = exp2(log2(abs(_937 * mad(0.8955950140953064f, _926, mad(0.08801320195198059f, _925, (_924 * 0.01639159955084324f))))) * 0.1593017578125f);
  SV_Target.x = exp2(log2(((_950 * 18.8515625f) + 0.8359375f) / ((_950 * 18.6875f) + 1.0f)) * 78.84375f);
  SV_Target.y = exp2(log2(((_951 * 18.8515625f) + 0.8359375f) / ((_951 * 18.6875f) + 1.0f)) * 78.84375f);
  SV_Target.z = exp2(log2(((_952 * 18.8515625f) + 0.8359375f) / ((_952 * 18.6875f) + 1.0f)) * 78.84375f);
  SV_Target.w = 1.0f;
  return SV_Target;
}