// forzahorizon6-rr: copies current-frame raw RTGI into a flat buffer before
// the game's temporal filter overwrites t20.
//
// Buffer layout: 16-byte header (uint2 bounds, uint2(0, 0)), followed by
// 8-half (16-byte) records per GI pixel, row-major with width bounds.x:
//   half4(co, cg, weight, 0), half4(normal_lobe.xyz, yv).

cbuffer cb : register(b0, space36)
{
    float4 m[50] : packoffset(c0);
};

cbuffer RawCopyParams : register(b0, space1)
{
    uint g_capacity;
};

Texture2D<uint4> g_gbuffer : register(t6, space36);
Texture2D<float4> g_radiance : register(t20, space36);
Texture2D<float4> g_normal : register(t37, space36);
Texture2D<uint4> g_material : register(t47, space36);
Buffer<uint4> g_instances : register(t96, space0);
RWByteAddressBuffer g_raw : register(u0, space1);

// Engine packed-normal decode (12/12-bit fields, octahedral fold).
float3 DecodePackedNormal(float packed)
{
    const uint bits = asuint(packed);
    const float nx = float((bits >> 8u) & 4095u) * 0.0004884005174972116947174072265625f - 1.0f;
    const float ny = float(bits >> 20u) * 0.0004884005174972116947174072265625f - 1.0f;
    const float nz = 1.0f - abs(nx) - abs(ny);
    const float negative = clamp(-nz, 0.0f, 1.0f);
    const float3 normal = float3(
        ((nx >= 0.0f) ? -negative : negative) + nx,
        ((ny >= 0.0f) ? -negative : negative) + ny,
        nz);
    return normal * rsqrt(dot(normal, normal));
}

// Original per-sample confidence gate (m[22].y selects the wave mode).
float ConfidenceGate(float confidence, float threshold, bool wave_mode)
{
    if (wave_mode) return (confidence > 0.0f) ? clamp(confidence / threshold, 0.0f, 1.0f) : 1.0f;
    return ((confidence > 0.0f) && (confidence < threshold)) ? 0.0f : 1.0f;
}

bool IsNonFinite(float value)
{
    return (asuint(value) & 2139095040u) == 2139095040u;
}

uint2 PackHalf4(float4 value)
{
    return uint2(
        f32tof16(value.x) | (f32tof16(value.y) << 16u),
        f32tof16(value.z) | (f32tof16(value.w) << 16u));
}

[numthreads(8, 8, 1)]
void main(uint3 global_id : SV_DispatchThreadID)
{
    const uint2 px = global_id.xy;
    const uint2 bounds = uint2(asuint(m[14].x), asuint(m[14].y));
    if (bounds.x == 0u || bounds.y == 0u || bounds.y > (g_capacity / bounds.x))
    {
        if (px.x == 0u && px.y == 0u) g_raw.Store4(0u, uint4(0u, 0u, 0u, 0u));
        return;
    }
    if (px.x == 0u && px.y == 0u) g_raw.Store4(0u, uint4(bounds.x, bounds.y, 0u, 0u));
    if (px.x >= bounds.x || px.y >= bounds.y) return;

    const uint byte_offset = 16u + (px.y * bounds.x + px.x) * 16u;
    const float4 own = g_normal.Load(int3(px, 0));
    if (!(own.y > 0.0f))
    {
        g_raw.Store4(byte_offset, uint4(PackHalf4(float4(0.0f, 0.0f, 1.0f, 0.0f)), uint2(0u, 0u)));
        return;
    }

    // Original hash-jittered material lookup coordinate.
    const uint seed = (px.x * 5u) + px.y;
    const uint hash_x = seed + 37u;
    const uint hash_x2 = ((hash_x >> 8u) ^ hash_x) + 1759714724u;
    const uint hash_x3 = ((hash_x2 << 8u) ^ hash_x2) * 458671337u;
    const uint hash_y = seed + 38u;
    const uint hash_y2 = ((hash_y >> 8u) ^ hash_y) + 1759714724u;
    const uint hash_y3 = ((hash_y2 << 8u) ^ hash_y2) * 458671337u;
    const uint2 material_px = uint2(
        uint((float((hash_x3 & 16777215u) ^ (hash_x3 >> 8u)) * 5.9604644775390625e-08f + float(px.x)) * m[25].x),
        uint((float((hash_y3 & 16777215u) ^ (hash_y3 >> 8u)) * 5.9604644775390625e-08f + float(px.y)) * m[25].y));

    const uint4 gbuffer = g_gbuffer.Load(int3(material_px, 0));
    const uint material_class = g_material.Load(int3(material_px, 0)).y;
    const uint flag_128 = gbuffer.w & 128u;
    const uint instance_index = (flag_128 != 0u) ? 1u : ((gbuffer.x << 7u) | gbuffer.w);
    const uint class_flag = ((material_class & 64u) != 0u) ? uint((material_class & 4294967167u) != 66u) : 4294967295u;
    const uint flags = g_instances.Load(instance_index * 4u).x;
    const uint base_flags = ((flags & 1u) != 0u) ? 0u : 18u;
    uint material_flags;
    if (flag_128 == 0u)
    {
        const bool dynamic = ((flags & 2097152u) != 0u) && (class_flag == clamp(class_flag, 0u, 1u));
        material_flags = dynamic ? (base_flags | 128u) : base_flags;
    }
    else
    {
        material_flags = gbuffer.w;
    }
    const bool opaque = ((material_flags & 128u) | (g_instances.Load(instance_index * 4u + 1u).x & 512u)) == 0u;
    const float confidence_threshold = opaque ? m[28].x : m[28].y;
    const bool wave_mode = (asuint(m[22].y) & 1u) != 0u;

    const float3 normal = DecodePackedNormal(own.x);
    const float4 centre = g_radiance.Load(int3(px, 0));
    const float3 sample = centre.xyz;
    const float weight = ConfidenceGate(centre.w, confidence_threshold, wave_mode);
    const float sum = dot(sample, 1.0f.xxx);
    const float clamped_sum = clamp(sum * 0.03125f, 0.0f, 1.0f) * 32.0f;
    const float3 v = (sum > 0.0f) ? (clamped_sum * sample / sum) : 0.0f.xxx;
    const float co = dot(float3(0.5f, 0.0f, -0.5f), v);
    const float cg = dot(float3(-0.25f, 0.5f, -0.25f), v);
    const float yv = dot(float3(0.25f, 0.5f, 0.25f), v) * 0.5f;
    const float3 normal_lobe = yv * normal;

    const float4 out_a = (IsNonFinite(co) || IsNonFinite(cg) || IsNonFinite(weight))
                             ? float4(0.0f, 0.0f, 0.0f, 0.0f)
                             : float4(co, cg, weight, 0.0f);
    const float4 out_b = (IsNonFinite(normal_lobe.x) || IsNonFinite(normal_lobe.y)
                          || IsNonFinite(normal_lobe.z) || IsNonFinite(yv))
                             ? 0.0f.xxxx
                             : float4(normal_lobe, yv);
    g_raw.Store4(byte_offset, uint4(PackHalf4(out_a), PackHalf4(out_b)));
}
