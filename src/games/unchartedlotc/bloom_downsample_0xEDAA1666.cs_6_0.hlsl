// Cs_DownsampleColorTexture
cbuffer DownsampleColor : register(b0) {
  float2 inv_dst_size;
};

Texture2D<float4> source : register(t0);
SamplerState linear_clamp_sampler : register(s0);
RWTexture2D<float4> destination : register(u0);

[numthreads(8, 8, 1)]
void main(uint2 pixel : SV_DispatchThreadID) {
  destination[pixel] = source.SampleLevel(linear_clamp_sampler, (pixel + 0.5f) * inv_dst_size, 0.f);
}