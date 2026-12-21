#include "../../shaders/renodx.hlsl"

Texture2D<float4> g_applyHdrCodingSrcTmpBuffer : register(t0, space0);
SamplerState g_applyHdrCodingSamplerState : register(s0, space0);

cbuffer g_applyHdrCodingConstants : register(b0, space1) {
  // Native paper white, UI white, display peak, transport gamut (0 = Vanilla).
  float4 m_params;
};

struct PSInput {
  float4 SV_Position : SV_POSITION;
  float2 TEXCOORD : TEXCOORD;
};

float4 main(PSInput IN)
    : SV_Target {
  float3 inputColor = g_applyHdrCodingSrcTmpBuffer.Sample(g_applyHdrCodingSamplerState, IN.TEXCOORD).xyz;

  // Vanilla and Preset Off retain the game's per-channel correction before PQ encoding.
  if (m_params.w == 0.f) {
    const float3 rgb = select(inputColor < 0.04045f, inputColor * 0.07739938050508499f,
                              pow((inputColor + 0.055f) * 0.9478673338890076f, 2.4f));
    const float3 bt2020 = mad(float3(0.04331306740641594f, 0.011362316086888313f, 0.8955952525138855f), rgb.b,
                              mad(float3(0.3292830288410187f, 0.9195404052734375f, 0.08801330626010895f), rgb.g,
                                  float3(0.6274039149284363f, 0.06909728795289993f, 0.016391439363360405f) * rgb.r));

    // PS_ApplyHdrCode corrects each BT.2020 channel independently, only in [0, 300) nits.
    const float3 nits = bt2020 * m_params.x;
    const float3 normalized = nits * 0.0033333334140479565f;
    const float3 srgb = select(normalized <= 0.0031308f, nits * 0.04306666925549507f,
                               pow(normalized, 0.4166666567325592f) * 1.055f - 0.055f);
    const float3 corrected = select(and(nits >= 0.f, nits < 300.f), pow(srgb, 2.2f) * 300.f / m_params.x, bt2020);
    const float3 pq = pow((m_params.x * 0.0001f) * corrected, 0.1593017578125f);
    return float4(pow((pq * 18.8515625f + 0.8359375f) / (pq * 18.6875f + 1.f), 78.84375f), 1.f);
  }

  float3 color = renodx::color::gamma::DecodeSafe(inputColor, 2.2f);
  if (m_params.w == 2.f) {
    color = mul(renodx::color::DISPLAYP3_TO_BT709_MAT, color);
  }
  float3 bt2020 = m_params.w == 3.f ? color : renodx::color::bt2020::from::BT709(color);
  return float4(renodx::color::pq::EncodeSafe(min(bt2020, m_params.z / m_params.y), m_params.y), 1.f);
}
