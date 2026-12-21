cbuffer GaussianBlur : register(b0) {
  float2 inv_size;
};

Texture2D<float4> source : register(t0);
SamplerState linear_sampler : register(s0);
RWTexture2D<float4> destination : register(u0);

// Each off-center linear sample covers two neighboring taps of the nine-tap kernel.
void Gaussian9Blur(uint2 pixel, float2 axis) {
  static const float offsets[] = {0.f, 1.384615421f, 3.230769157f};
  static const float weights[] = {0.2270270139f, 0.3162162006f, 0.07027027011f};
  float2 uv = (pixel + 0.5f) * inv_size;
  float3 color = source.Load(int3(pixel, 0)).rgb * weights[0];
  [loop] for (uint i = 1; i < 3; ++i) {
    float2 offset = axis * inv_size * offsets[i];
    color += source.SampleLevel(linear_sampler, uv + offset, 0.f).rgb * weights[i];
    color += source.SampleLevel(linear_sampler, uv - offset, 0.f).rgb * weights[i];
  }
  destination[pixel] = float4(color, 1.f);
}