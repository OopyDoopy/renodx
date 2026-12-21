#include "./bloom_gaussian.hlsli"

[numthreads(8, 8, 1)]
void main(uint2 pixel : SV_DispatchThreadID) {
  Gaussian9Blur(pixel, float2(1.f, 0.f));
}