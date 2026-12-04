#define USE_NO_FADE
#define USE_NVG
#define USE_NO_LUT
#define OVERLAY_GOGGLE_OUTER t6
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
  float4 _20;
  float _26;
  float _28;
  float _32;
  float _33;
  float2 _40;
  float _43;
  float _621;
  half _622;
  half _623;
  half _624;
  float _51;
  float _52;
  float _56;
  float _57;
  float _62;
  float _63;
  float _65;
  float _70;
  float _71;
  float _84;
  float _91;
  float _92;
  float _93;
  float _103;
  float _108;
  float _109;
  float _122;
  float _142;
  float _147;
  float _148;
  float _161;
  float _181;
  float _186;
  float _187;
  float _200;
  float _220;
  float _225;
  float _226;
  float _239;
  float _259;
  float _264;
  float _265;
  float _278;
  float _297;
  float _302;
  float _303;
  float _316;
  float _336;
  float _341;
  float _342;
  float _355;
  float _375;
  float _380;
  float _381;
  float _394;
  float _414;
  float _419;
  float _420;
  float _433;
  float _453;
  float _458;
  float _459;
  float _472;
  float _492;
  float _497;
  float _498;
  float _511;
  half _529;
  float _535;
  float _565;
  float _569;
  half _571;
  float _575;
  float _576;
  float _577;
  float _578;
  float _583;
  float _588;
  half _597;
  half _610;
  half _627;
  float _649;
  float _650;
  float _655;
  float _663;
  float _685;
  half _688;
  float _692;
  float _693;
  float _694;
  float _695;
  float _696;
  float _697;
  float _704;
  float _706;
  float _716;
  float _722;
  float _732;
  float _733;
  float _734;
  float _737;
  float _738;
  float _739;
  float4 _794;
  float _799;
  float _800;
  float _802;
  float _814;
  float _817;
  float _819;
  float _824;
  float _825;
  float _826;
  float _834;
  float _838;
  float _870;
  float _871;
  float _872;
  float _873;
  float _885;
  float _892;
  float _893;
  float _894;
  float _916;
  float _917;
  float _918;
  float _929;
  float _942;
  float _943;
  float _944;
  _18 = cb_misc_048.x * SV_Position.x;
  _19 = cb_misc_048.y * SV_Position.y;
  _20 = t7.Sample(s5, float2(_18, _19));
  _26 = (_18 + -0.03500000014901161f) + (_20.x * 0.07000000029802322f);
  _28 = (_19 + -0.03500000014901161f) + (_20.y * 0.07000000029802322f);
  _32 = _26 * cb_misc_032.x;
  _33 = _28 * cb_misc_032.y;
  min16float4 _36 = t2.SampleLevel(s6, float2(_26, _28), 0.0f);
  _40 = t0.Sample(s6, float2(_32, _33));
  _43 = dot(float2(_40.x, _40.y), float2(_40.x, _40.y));
  [branch]
  if (_43 > 0.0002500000118743628f) {
    _51 = SV_Position.y * 0.00023148147738538682f;
    _52 = (SV_Position.x * 0.00023148147738538682f) + 0.25f;
    _56 = frac(dot(float2((_52 * _52), (_51 * _51)), float2(3571.0f, 3571.0f)));
    _57 = _56 * _56;
    _62 = cb_instance_016.w * (1.0f / ((sqrt(_43) * 4.0f) + 1.0f));
    _63 = frac(dot(float2(_57, _57), float2(3571.0f, 3571.0f))) * 0.3333333432674408f;
    _65 = _62 * (_63 + -1.1666667461395264f);
    _70 = saturate((_65 * _40.x) + _26);
    _71 = saturate((_65 * _40.y) + _28);
    min16float4 _76 = t2.SampleLevel(s6, float2(_70, _71), 0.0f);
    _84 = 1.0f / ((max((((t4.SampleLevel(s6, float2(_32, _33), 0.0f)).x) - ((t4.SampleLevel(s6, float2((cb_misc_032.x * _70), (cb_misc_032.y * _71)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _91 = float(_36.x);
    _92 = float(_36.y);
    _93 = float(_36.z);
    _103 = _62 * (_63 + -1.0f);
    _108 = saturate((_103 * _40.x) + _26);
    _109 = saturate((_103 * _40.y) + _28);
    min16float4 _114 = t2.SampleLevel(s6, float2(_108, _109), 0.0f);
    _122 = 1.0f / ((max((((t4.SampleLevel(s6, float2(_32, _33), 0.0f)).x) - ((t4.SampleLevel(s6, float2((cb_misc_032.x * _108), (cb_misc_032.y * _109)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _142 = _62 * (_63 + -0.8333333730697632f);
    _147 = saturate((_142 * _40.x) + _26);
    _148 = saturate((_142 * _40.y) + _28);
    min16float4 _153 = t2.SampleLevel(s6, float2(_147, _148), 0.0f);
    _161 = 1.0f / ((max((((t4.SampleLevel(s6, float2(_32, _33), 0.0f)).x) - ((t4.SampleLevel(s6, float2((cb_misc_032.x * _147), (cb_misc_032.y * _148)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _181 = _62 * (_63 + -0.6666666865348816f);
    _186 = saturate((_181 * _40.x) + _26);
    _187 = saturate((_181 * _40.y) + _28);
    min16float4 _192 = t2.SampleLevel(s6, float2(_186, _187), 0.0f);
    _200 = 1.0f / ((max((((t4.SampleLevel(s6, float2(_32, _33), 0.0f)).x) - ((t4.SampleLevel(s6, float2((cb_misc_032.x * _186), (cb_misc_032.y * _187)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _220 = _62 * (_63 + -0.5f);
    _225 = saturate((_220 * _40.x) + _26);
    _226 = saturate((_220 * _40.y) + _28);
    min16float4 _231 = t2.SampleLevel(s6, float2(_225, _226), 0.0f);
    _239 = 1.0f / ((max((((t4.SampleLevel(s6, float2(_32, _33), 0.0f)).x) - ((t4.SampleLevel(s6, float2((cb_misc_032.x * _225), (cb_misc_032.y * _226)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _259 = _62 * (_63 + -0.3333333432674408f);
    _264 = saturate((_259 * _40.x) + _26);
    _265 = saturate((_259 * _40.y) + _28);
    min16float4 _270 = t2.SampleLevel(s6, float2(_264, _265), 0.0f);
    _278 = 1.0f / ((max((((t4.SampleLevel(s6, float2(_32, _33), 0.0f)).x) - ((t4.SampleLevel(s6, float2((cb_misc_032.x * _264), (cb_misc_032.y * _265)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _297 = _63 * _62;
    _302 = saturate((_297 * _40.x) + _26);
    _303 = saturate((_297 * _40.y) + _28);
    min16float4 _308 = t2.SampleLevel(s6, float2(_302, _303), 0.0f);
    _316 = 1.0f / ((max((((t4.SampleLevel(s6, float2(_32, _33), 0.0f)).x) - ((t4.SampleLevel(s6, float2((cb_misc_032.x * _302), (cb_misc_032.y * _303)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _336 = _62 * (_63 + 0.1666666716337204f);
    _341 = saturate((_336 * _40.x) + _26);
    _342 = saturate((_336 * _40.y) + _28);
    min16float4 _347 = t2.SampleLevel(s6, float2(_341, _342), 0.0f);
    _355 = 1.0f / ((max((((t4.SampleLevel(s6, float2(_32, _33), 0.0f)).x) - ((t4.SampleLevel(s6, float2((cb_misc_032.x * _341), (cb_misc_032.y * _342)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _375 = _62 * (_63 + 0.3333333432674408f);
    _380 = saturate((_375 * _40.x) + _26);
    _381 = saturate((_375 * _40.y) + _28);
    min16float4 _386 = t2.SampleLevel(s6, float2(_380, _381), 0.0f);
    _394 = 1.0f / ((max((((t4.SampleLevel(s6, float2(_32, _33), 0.0f)).x) - ((t4.SampleLevel(s6, float2((cb_misc_032.x * _380), (cb_misc_032.y * _381)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _414 = _62 * (_63 + 0.5f);
    _419 = saturate((_414 * _40.x) + _26);
    _420 = saturate((_414 * _40.y) + _28);
    min16float4 _425 = t2.SampleLevel(s6, float2(_419, _420), 0.0f);
    _433 = 1.0f / ((max((((t4.SampleLevel(s6, float2(_32, _33), 0.0f)).x) - ((t4.SampleLevel(s6, float2((cb_misc_032.x * _419), (cb_misc_032.y * _420)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _453 = _62 * (_63 + 0.6666666865348816f);
    _458 = saturate((_453 * _40.x) + _26);
    _459 = saturate((_453 * _40.y) + _28);
    min16float4 _464 = t2.SampleLevel(s6, float2(_458, _459), 0.0f);
    _472 = 1.0f / ((max((((t4.SampleLevel(s6, float2(_32, _33), 0.0f)).x) - ((t4.SampleLevel(s6, float2((cb_misc_032.x * _458), (cb_misc_032.y * _459)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _492 = _62 * (_63 + 0.8333333730697632f);
    _497 = saturate((_492 * _40.x) + _26);
    _498 = saturate((_492 * _40.y) + _28);
    min16float4 _503 = t2.SampleLevel(s6, float2(_497, _498), 0.0f);
    _511 = 1.0f / ((max((((t4.SampleLevel(s6, float2(_32, _33), 0.0f)).x) - ((t4.SampleLevel(s6, float2((cb_misc_032.x * _497), (cb_misc_032.y * _498)), 0.0f)).x)), 0.0f) * 3.0f) + 1.0f);
    _529 = half(_511 + float(half(_472 + float(half(_433 + float(half(_394 + float(half(_355 + float(half(_316 + float(half(_278 + float(half(_239 + float(half(_200 + float(half(_161 + float(half(_122 + float(half(_84 + 1.0f)))))))))))))))))))))));
    _535 = saturate((_43 + -0.0002500000118743628f) * 3999.999755859375f);
    _621 = 0.0f;
    _622 = (half)(half((_535 * (float((half)(half((float(_503.x) * _511) + float(half((float(_464.x) * _472) + float(half((float(_425.x) * _433) + float(half((float(_386.x) * _394) + float(half((float(_347.x) * _355) + float(half((float(_308.x) * _316) + float(half((float(_270.x) * _278) + float(half((float(_231.x) * _239) + float(half((float(_192.x) * _200) + float(half((float(_153.x) * _161) + float(half((float(_114.x) * _122) + float(half((float(_76.x) * _84) + _91)))))))))))))))))))))))) / _529) - _91)) + _91));
    _623 = (half)(half((_535 * (float((half)(half((float(_503.y) * _511) + float(half((float(_464.y) * _472) + float(half((float(_425.y) * _433) + float(half((float(_386.y) * _394) + float(half((float(_347.y) * _355) + float(half((float(_308.y) * _316) + float(half((float(_270.y) * _278) + float(half((float(_231.y) * _239) + float(half((float(_192.y) * _200) + float(half((float(_153.y) * _161) + float(half((float(_114.y) * _122) + float(half((float(_76.y) * _84) + _92)))))))))))))))))))))))) / _529) - _92)) + _92));
    _624 = (half)(half(((float((half)(half((float(_503.z) * _511) + float(half((float(_464.z) * _472) + float(half((float(_425.z) * _433) + float(half((float(_386.z) * _394) + float(half((float(_347.z) * _355) + float(half((float(_308.z) * _316) + float(half((float(_270.z) * _278) + float(half((float(_231.z) * _239) + float(half((float(_192.z) * _200) + float(half((float(_153.z) * _161) + float(half((float(_114.z) * _122) + float(half((float(_76.z) * _84) + _93)))))))))))))))))))))))) / _529) - _93) * _535) + _93));
  } else {
    _565 = abs((1.0f - saturate((cb_misc_256.z * ((t4.SampleLevel(s6, float2(_32, _33), 0.0f)).x)) - cb_misc_256.y)) - saturate((cb_misc_256.w * ((t4.SampleLevel(s6, float2(_32, _33), 0.0f)).x)) - cb_misc_256.x));
    _569 = 0.5f - (saturate(_43 * 3999.999755859375f) * 0.5f);
    _571 = half(_565 + -0.5f);
    _575 = _569 * cb_misc_000.x;
    _576 = _569 * cb_misc_000.y;
    _577 = _26 - _575;
    _578 = _28 - _576;
    min16float4 _579 = t2.SampleLevel(s6, float2(_577, _578), 0.0f);
    _583 = _575 + _26;
    min16float4 _584 = t2.SampleLevel(s6, float2(_583, _578), 0.0f);
    _588 = _576 + _28;
    min16float4 _589 = t2.SampleLevel(s6, float2(_577, _588), 0.0f);
    min16float4 _593 = t2.SampleLevel(s6, float2(_583, _588), 0.0f);
    _597 = 1.0h - _571;
    _610 = _571 * 0.25h;
    _621 = _565;
    _622 = (half)(max(((half)(((half)(((half)(((half)(((half)((half)(_584.x) + (half)(_579.x))) + (half)(_589.x))) + (half)(_593.x))) * _610)) + ((half)(_597 * (half)(_36.x))))), 0.0h));
    _623 = (half)(max(((half)(((half)(((half)(((half)(((half)((half)(_584.y) + (half)(_579.y))) + (half)(_589.y))) + (half)(_593.y))) * _610)) + ((half)(_597 * (half)(_36.y))))), 0.0h));
    _624 = (half)(max(((half)(((half)(((half)(((half)(((half)((half)(_584.z) + (half)(_579.z))) + (half)(_589.z))) + (half)(_593.z))) * _610)) + ((half)(_597 * (half)(_36.z))))), 0.0h));
  }
  if (RENODX_TONE_MAP_TYPE != 0) {
    float3 input_color = float3(_622, _623, _624);
    SV_Target = RenoDX(input_color, float2(_18, _19), 0.f);
    return SV_Target;
  }

  _627 = 1.0h / ((half)(1.0h - (half)(dot(half3(_622, _623, _624), half3(0.29907227h, 0.58691406h, 0.11401367h)))));
  _649 = _26 - cb_misc_000.x;
  _650 = _28 - cb_misc_000.y;
  min16float4 _651 = t5.Sample(s6, float2(_649, _650));
  _655 = cb_misc_000.y + _28;
  min16float4 _656 = t5.Sample(s6, float2(_649, _655));
  _663 = cb_misc_000.x + _26;
  min16float4 _664 = t5.Sample(s6, float2(_663, _655));
  min16float4 _671 = t5.Sample(s6, float2(_663, _650));
  _685 = exp2(cb_misc_336.y);
  _688 = half((_685 * 0.0416666679084301f) * ((((((float4)(t3.Sample(s5, float2(_26, (((cb_misc_016.x / cb_misc_016.y) * (_28 + -0.5f)) + 0.5f))))).w) * 20.0f) * cb_instance_016.x) + 1.0f));
  _692 = float(_688 * ((half)(((half)(((half)((half)(_656.x) + (half)(_651.x))) + (half)(_664.x))) + (half)(_671.x))));
  _693 = float(_688 * ((half)(((half)(((half)((half)(_656.y) + (half)(_651.y))) + (half)(_664.y))) + (half)(_671.y))));
  _694 = float(_688 * ((half)(((half)(((half)((half)(_656.z) + (half)(_651.z))) + (half)(_664.z))) + (half)(_671.z))));
  _695 = _692 + float(min(((half)(_627 * _622)), 16384.0h));
  _696 = _693 + float(min(((half)(_627 * _623)), 16384.0h));
  _697 = _694 + float(min(((half)(_627 * _624)), 16384.0h));
  _704 = cb_misc_320.x - _18;
  _706 = (cb_misc_000.w / cb_misc_000.z) * (cb_misc_320.y - _19);
  _716 = saturate((sqrt((_706 * _706) + (_704 * _704)) - (cb_misc_320.z * 0.949999988079071f)) / (cb_misc_320.z * 0.09999996423721313f));
  _722 = ((_716 * _716) * (3.0f - (_716 * 2.0f))) * cb_misc_320.w;
  _732 = (((_692 / _685) - _695) * _722) + _695;
  _733 = (((_693 / _685) - _696) * _722) + _696;
  _734 = (((_694 / _685) - _697) * _722) + _697;
  _737 = _732 * 1.4142135381698608f;
  _738 = _733 * 1.4142135381698608f;
  _739 = _734 * 1.4142135381698608f;
  _794 = t6.Sample(s5, float2(_18, _19));
  _799 = _794.x + -0.5f;
  _800 = _794.y + -0.5f;
  _802 = rsqrt(dot(float3(_799, _800, 1.0f), float3(_799, _800, 1.0f)));
  _814 = (dot(float3((-0.0f - cb_misc_272.x), (-0.0f - cb_misc_272.y), (-0.0f - cb_misc_272.z)), float3((_799 * _802), (_800 * _802), _802)) * 0.5f) + 1.0f;
  _817 = 1.0f - _794.w;
  _819 = (_817 * _794.w) * max((_814 * _814), 0.25f);
  _824 = saturate(cb_misc_288.x);
  _825 = saturate(cb_misc_288.y);
  _826 = saturate(cb_misc_288.z);
  _834 = dot(float3(_824, _825, _826), float3(0.15000000596046448f, 0.15000000596046448f, 0.15000000596046448f)) * 0.25f;
  _838 = _794.w * _794.w;
  _870 = (((((((_722 * 2.0f) + _621) * 0.5f) + 0.5f) + cb_misc_704.x) * 0.008331298828125f) + 0.008331298828125f) * (frac(sin(dot(float2((cb_misc_576.w + _18), (cb_misc_576.w + _19)), float2(12.989800453186035f, 78.23300170898438f))) * 43758.546875f) + -0.5f);
  _871 = _870 + sqrt(max(0.0f, (((_838 * (_819 + _794.x)) * min(_824, _834)) + (_817 * max((((((((((_732 * 3830.7001953125f) + 6801.15234375f) * _737) + 1079.54736328125f) * _737) + 1.1614649295806885f) * _737) + -4.139374868827872e-05f) / ((((((((_732 * 1390.7225341796875f) + 4132.06640625f) * _737) + 2881.652099609375f) * _737) + 128.35911560058594f) * _737) + 1.0f)), 0.0f)))));
  _872 = sqrt(max(0.0f, (((_838 * (_819 + _794.y)) * min(_825, _834)) + (_817 * max((((((((((_733 * 3830.7001953125f) + 6801.15234375f) * _738) + 1079.54736328125f) * _738) + 1.1614649295806885f) * _738) + -4.139374868827872e-05f) / ((((((((_733 * 1390.7225341796875f) + 4132.06640625f) * _738) + 2881.652099609375f) * _738) + 128.35911560058594f) * _738) + 1.0f)), 0.0f))))) + _870;
  _873 = sqrt(max(0.0f, (((_838 * (_819 + _794.z)) * min(_826, _834)) + (_817 * max((((((((((_734 * 3830.7001953125f) + 6801.15234375f) * _739) + 1079.54736328125f) * _739) + 1.1614649295806885f) * _739) + -4.139374868827872e-05f) / ((((((((_734 * 1390.7225341796875f) + 4132.06640625f) * _739) + 2881.652099609375f) * _739) + 128.35911560058594f) * _739) + 1.0f)), 0.0f))))) + _870;
  min16float4 _877 = t1.SampleLevel(s6, float2(_18, _19), 0.0f);
  _885 = float(_877.w);
  _892 = max(6.103519990574569e-05f, (((_871 * _871) * _885) + float(_877.x)));
  _893 = max(6.103519990574569e-05f, (((_872 * _872) * _885) + float(_877.y)));
  _894 = max(6.103519990574569e-05f, (((_873 * _873) * _885) + float(_877.z)));
  _916 = select((_892 > 0.040449999272823334f), exp2(log2((_892 * 0.9478672742843628f) + 0.05213269963860512f) * 2.4000000953674316f), (_892 * 0.07739938050508499f));
  _917 = select((_893 > 0.040449999272823334f), exp2(log2((_893 * 0.9478672742843628f) + 0.05213269963860512f) * 2.4000000953674316f), (_893 * 0.07739938050508499f));
  _918 = select((_894 > 0.040449999272823334f), exp2(log2((_894 * 0.9478672742843628f) + 0.05213269963860512f) * 2.4000000953674316f), (_894 * 0.07739938050508499f));
  _929 = cb_misc_704.y * 9.999999747378752e-05f;
  _942 = exp2(log2(abs(_929 * mad(0.04331360012292862f, _918, mad(0.3292819857597351f, _917, (_916 * 0.627403974533081f))))) * 0.1593017578125f);
  _943 = exp2(log2(abs(_929 * mad(0.011361200362443924f, _918, mad(0.9195399880409241f, _917, (_916 * 0.06909699738025665f))))) * 0.1593017578125f);
  _944 = exp2(log2(abs(_929 * mad(0.8955950140953064f, _918, mad(0.08801320195198059f, _917, (_916 * 0.01639159955084324f))))) * 0.1593017578125f);
  SV_Target.x = exp2(log2(((_942 * 18.8515625f) + 0.8359375f) / ((_942 * 18.6875f) + 1.0f)) * 78.84375f);
  SV_Target.y = exp2(log2(((_943 * 18.8515625f) + 0.8359375f) / ((_943 * 18.6875f) + 1.0f)) * 78.84375f);
  SV_Target.z = exp2(log2(((_944 * 18.8515625f) + 0.8359375f) / ((_944 * 18.6875f) + 1.0f)) * 78.84375f);
  SV_Target.w = 1.0f;
  return SV_Target;
}