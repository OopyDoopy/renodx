// Cs_Box3Blur uses binomial weights, not a uniform box average.
Texture2D<float4> source : register(t0);
RWTexture2D<float4> destination : register(u0);

[numthreads(8, 8, 1)]
void main(uint2 pixel : SV_DispatchThreadID) {
  static const int2 offsets[] = {
    int2(-1, -1), int2(0, -1), int2(1, -1),
    int2(-1,  0), int2(0,  0), int2(1,  0),
    int2(-1,  1), int2(0,  1), int2(1,  1),
  };
  static const float weights[] = {
    0.0625f, 0.125f, 0.0625f,
    0.125f,  0.25f,  0.125f,
    0.0625f, 0.125f, 0.0625f,
  };
  float3 color = 0.f;
  [loop] for (uint i = 0; i < 9; ++i) {
    color += source.Load(int3(int2(pixel) + offsets[i], 0)).rgb * weights[i];
  }
  destination[pixel] = float4(color, 1.f);
}