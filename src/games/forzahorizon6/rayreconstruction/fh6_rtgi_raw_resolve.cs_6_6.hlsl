// fh6_rtgi_raw_resolve — High RTGI_Resolve raw write-back.
// Runs after the game's own RTGI_Resolve dispatch. Leaves mirror-smooth pixels
// and invalid-depth pixels untouched; blends raw RTGI into u0 elsewhere using
// the raw buffer copied before the temporal pass. No occlusion fade is applied.

Texture2D<uint4> g_packed_normal : register(t0, space36);
Texture2D<float4> g_depth : register(t1, space36);
ByteAddressBuffer g_raw : register(t0, space1);
RWTexture2D<float4> g_output : register(u0, space36);

cbuffer Constants : register(b0, space36)
{
    float4 g_depth_constants : packoffset(c0.x);
    int2 g_radiance_scale : packoffset(c20.x);
};

float4 UnpackHalf4(uint2 packed)
{
    return float4(
        f16tof32(packed.x & 0xFFFFu),
        f16tof32(packed.x >> 16u),
        f16tof32(packed.y & 0xFFFFu),
        f16tof32(packed.y >> 16u));
}

[numthreads(8, 8, 1)]
void main(uint3 dispatch_id : SV_DispatchThreadID)
{
    const uint2 raw_bounds = g_raw.Load4(0u).xy;
    if (raw_bounds.x == 0u || raw_bounds.y == 0u)
    {
        return;
    }

    const int2 pixel = int2(dispatch_id.xy);
    uint output_width, output_height;
    g_output.GetDimensions(output_width, output_height);
    if (dispatch_id.x >= output_width || dispatch_id.y >= output_height)
    {
        return;
    }

    const float depth = g_depth.Load(int3(pixel, 0)).x;
    const float linear_depth = (depth <= 0.0f)
                                   ? 0.0f
                                   : (g_depth_constants.w / (depth - g_depth_constants.z));
    if (linear_depth <= 1.0e-6f)
    {
        return;
    }

    const uint4 packed_normal = g_packed_normal.Load(int3(pixel, 0));
    const float gloss = float(packed_normal.x & 255u) * (1.0f / 255.0f);
    const float mirror = smoothstep(0.90f, 0.98f, gloss);
    if (mirror >= 1.0f)
    {
        return;
    }

    float2 oct = float2(
        float((packed_normal.x >> 8u) & 4095u),
        float(packed_normal.x >> 20u)) * 0.0004884005174972117f - 1.0f;
    const float nz = 1.0f - abs(oct.x) - abs(oct.y);
    const float fold = saturate(-nz);
    const float3 decoded = float3(
        oct.x + ((oct.x >= 0.0f) ? -fold : fold),
        oct.y + ((oct.y >= 0.0f) ? -fold : fold),
        nz);
    float3 normal = decoded * rsqrt(dot(decoded, decoded));
    normal *= rsqrt(dot(normal, normal));

    const uint2 radiance_pixel = min(uint2(pixel / g_radiance_scale), raw_bounds - 1u);
    const uint4 packed_raw = g_raw.Load4(16u + (radiance_pixel.y * raw_bounds.x + radiance_pixel.x) * 16u);
    const float4 radiance_a = UnpackHalf4(packed_raw.xy);
    const float4 radiance_b = UnpackHalf4(packed_raw.zw);
    const float normal_lobe = dot(normal, radiance_b.xyz) + radiance_b.w;

    const float4 raw_out = float4(
        (radiance_a.x - radiance_a.y) + normal_lobe,
        normal_lobe + radiance_a.y,
        normal_lobe - radiance_a.y - radiance_a.x,
        radiance_a.z);
    g_output[pixel] = (mirror > 0.0f) ? lerp(raw_out, g_output[pixel], mirror) : raw_out;
}
