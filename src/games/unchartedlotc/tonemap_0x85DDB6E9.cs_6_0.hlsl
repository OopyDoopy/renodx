#include "./tonemap.hlsli"

ByteAddressBuffer g_prePost_exposureControlBuffer : register(t9);

[numthreads(8, 8, 1)]
void main(uint3 SV_DispatchThreadID : SV_DispatchThreadID) {
  RunPrePostProcessing(SV_DispatchThreadID, asfloat(g_prePost_exposureControlBuffer.Load(0)));
}
