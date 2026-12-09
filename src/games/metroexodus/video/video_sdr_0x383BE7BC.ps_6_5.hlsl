#include "../common.hlsl"

Texture2D<float4> t0 : register(t0);

Texture2D<float4> t1 : register(t1);

SamplerState s6 : register(s6);

// DXIL FirstbitHi: returns bit position counting from MSB (leading zeros count)
uint firstbithigh_msb(int value) { return (value == 0) ? 0xFFFFFFFF : (31u - firstbithigh(value)); }
uint firstbithigh_msb(uint value) { return (value == 0) ? 0xFFFFFFFF : (31u - firstbithigh(value)); }

float4 main(
  precise noperspective float4 SV_Position : SV_Position,
  linear float3 TEXCOORD : TEXCOORD,
  linear float TEXCOORD_2 : TEXCOORD2,
  linear float4 TEXCOORD_1 : TEXCOORD1
) : SV_Target {
  if (CUSTOM_VIDEO != 0.f) {
    bool in_bounds = (TEXCOORD.y <= 1.0f) && (TEXCOORD.x <= 1.0f) && (TEXCOORD.x >= 0.0f) && (TEXCOORD.y >= 0.0f);
    float3 ycbcr = in_bounds ? float3(t0.Sample(s6, TEXCOORD.xy).x, t1.Sample(s6, TEXCOORD.xy).xy) : 0.f;
    return ProcessCustomVideo(ycbcr, in_bounds, false);
  }
  float4 SV_Target;
  float _33;
  float _34;
  float _35;
  float _17;
  float4 _18;
  float _20;
  float _22;
  float _45;
  float _46;
  float _47;
  float _48;
  float _49;
  if ((TEXCOORD.y <= 1.0f) && ((TEXCOORD.x <= 1.0f) && ((TEXCOORD.x >= 0.0f) && (TEXCOORD.y >= 0.0f)))) {
    _17 = (((float4)(t0.Sample(s6, float2(TEXCOORD.x, TEXCOORD.y)))).x) + -0.0625f;
    _18 = t1.Sample(s6, float2(TEXCOORD.x, TEXCOORD.y));
    _20 = _18.x + -0.5f;
    _22 = _18.y + -0.5f;
    _33 = min(1.0f, max(0.0f, dot(float3(1.164383053779602f, 0.0f, 1.5960270166397095f), float3(_17, _20, _22))));
    _34 = min(1.0f, max(0.0f, dot(float3(1.164383053779602f, -0.39176198840141296f, -0.8129680156707764f), float3(_17, _20, _22))));
    _35 = min(1.0f, max(0.0f, dot(float3(1.164383053779602f, 2.0172319412231445f, 0.0f), float3(_17, _20, _22))));

  } else {
    _33 = 0.0f;
    _34 = 0.0f;
    _35 = 0.0f;
  }
  _45 = frac(sin(dot(float2((TEXCOORD.x + TEXCOORD_2), (TEXCOORD.y + TEXCOORD_2)), float2(12.989800453186035f, 78.23300170898438f))) * 43758.546875f) + -0.5f;
  _46 = dot(float3(_45, _45, _45), float3(0.003332519670948386f, 0.003332519670948386f, 0.003332519670948386f));
  _47 = _46 + sqrt(_33);
  _48 = _46 + sqrt(_34);
  _49 = _46 + sqrt(_35);
  SV_Target.x = (_47 * _47);
  SV_Target.y = (_48 * _48);
  SV_Target.z = (_49 * _49);
  SV_Target.w = 1.0f;
  return SV_Target;
}
