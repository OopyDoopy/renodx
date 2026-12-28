// fh6_rtgi_raw_upscale2x — Medium RTGI_Upscale2x raw write-back.
// Runs after the game's own RTGI_Upscale2x dispatch. Leaves mirror-smooth
// pixels and invalid-depth pixels untouched; blends raw RTGI reconstructed from
// the buffer copied before the temporal pass into u0 elsewhere. Picks one raw
// sample from a wide geometry-gated strided pool with firefly clamping. Scales
// the picked sample's luminance and adjusts its AO to match the ratio between
// the game's local denoised output in u0 and the mean of the game's denoised
// half-res pair (t22/t23) over the same pool.

cbuffer cb : register(b0, space36)
{
    float4 m[50] : packoffset(c0);
};

Texture2D<uint4> g_normal : register(t0, space36);
Texture2D<float4> g_depth : register(t1, space36);
Texture2D<float4> g_denoised_a : register(t22, space36);
Texture2D<float4> g_denoised_b : register(t23, space36);
Texture2D<float2> g_guide : register(t38, space36);
ByteAddressBuffer g_raw : register(t0, space1);
RWTexture2D<float4> g_out : register(u0, space36);

// Relative linear-depth difference at which the original's depth weight
// reaches zero (its falloff is 1 - saturate(20 * ratio)).
static const float kGuideDepthRatio = 0.05f;

static const float kFireflyStrength = 1.0f;
static const float kFireflyRatio = 60.0f;
static const int kPickHalf = 4;
static const int kPickStep = 3;
static const float kMinNormalDot = 0.0f;

float3 DecodePackedNormal(uint bits)
{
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

float4 UnpackHalf4(uint2 packed)
{
    return float4(
        f16tof32(packed.x & 0xFFFFu),
        f16tof32(packed.x >> 16u),
        f16tof32(packed.y & 0xFFFFu),
        f16tof32(packed.y >> 16u));
}

void LoadRaw(uint2 raw_px, uint raw_width, out float4 a, out float4 b)
{
    const uint4 packed = g_raw.Load4(16u + (raw_px.y * raw_width + raw_px.x) * 16u);
    a = UnpackHalf4(packed.xy);
    b = UnpackHalf4(packed.zw);
}

[numthreads(16, 8, 1)]
void main(uint3 global_id : SV_DispatchThreadID)
{
    const uint2 raw_bounds = g_raw.Load4(0u).xy;
    if (raw_bounds.x == 0u || raw_bounds.y == 0u) return;

    const uint2 px = uint2(global_id.x, global_id.y);
    const uint4 bounds = asuint(m[17]);
    if (px.x >= bounds.x || px.y >= bounds.y) return;

    const float depth = g_depth.Load(int3(px, 0)).x;
    const float linear_depth = (depth <= 0.0f) ? 0.0f : (m[0].w / (depth - m[0].z));
    if (!(linear_depth > 9.9999999747524270787835121154785e-07f))
    {
        return;
    }

    const uint4 packed_normal = g_normal.Load(int3(px, 0));
    const float gloss = float(packed_normal.x & 255u) * (1.0f / 255.0f);
    const float mirror = smoothstep(0.90f, 0.98f, gloss);
    if (mirror >= 1.0f)
    {
        return;
    }

    const float3 n = DecodePackedNormal(packed_normal.x);

    const uint in_w = raw_bounds.x;
    const uint in_h = raw_bounds.y;
    const uint2 in_max = uint2(in_w - 1u, in_h - 1u);
    const uint2 pool_centre = min(px >> 1u, in_max);

    float pool_luma_sum = 0.0f;
    float pool_count = 0.0f;
    float wide_luma_sum = 0.0f;
    float wide_ao_sum = 0.0f;

    for (int pool_iy = -kPickHalf; pool_iy <= kPickHalf; ++pool_iy)
    {
        const int pool_y = pool_iy * kPickStep;
        for (int pool_ix = -kPickHalf; pool_ix <= kPickHalf; ++pool_ix)
        {
            const int pool_x = pool_ix * kPickStep;
            const uint2 pool_px = uint2(clamp(
                int2(pool_centre) + int2(pool_x, pool_y), int2(0, 0), int2(in_max)));
            const float2 pool_guide = g_guide.Load(int3(pool_px, 0));
            const float pool_normal_gate =
                step(kMinNormalDot, dot(n, DecodePackedNormal(asuint(pool_guide.x))));
            const float pool_depth_gate = step(
                abs(linear_depth - pool_guide.y) / (pool_guide.y + linear_depth),
                kGuideDepthRatio);
            if ((pool_normal_gate * pool_depth_gate) <= 0.0f) continue;
            float4 pool_a;
            float4 pool_b;
            LoadRaw(pool_px, in_w, pool_a, pool_b);
            pool_luma_sum += pool_b.w + dot(pool_b.xyz, n);
            const float4 denoised_a = g_denoised_a.Load(int3(pool_px, 0));
            const float4 denoised_b = g_denoised_b.Load(int3(pool_px, 0));
            wide_luma_sum += max(0.0f, denoised_b.w + dot(denoised_b.xyz, n));
            wide_ao_sum += saturate(denoised_a.w);
            pool_count += 1.0f;
        }
    }

    if (pool_count <= 0.0f)
    {
        float4 a;
        float4 b;
        LoadRaw(pool_centre, in_w, a, b);
        const float base = b.w + dot(b.xyz, n);
        const float4 raw_out = float4(a.x - a.y + base, base + a.y, -a.x - a.y + base, a.z);
        g_out[px] = (mirror > 0.0f) ? lerp(raw_out, g_out[px], mirror) : raw_out;
        return;
    }

    uint pick_hash = (px.x * 73856093u) ^ (px.y * 19349663u);
    pick_hash ^= asuint(depth) * 2654435761u;
    pick_hash ^= pick_hash >> 13u;
    pick_hash *= 1274126177u;
    pick_hash ^= pick_hash >> 16u;
    const float pick_target =
        float(pick_hash & 0x00FFFFFFu) * 5.9604645e-08f * pool_count;

    float4 a_selected;
    float4 b_selected;
    LoadRaw(pool_centre, in_w, a_selected, b_selected);
    float cumulative = 0.0f;
    bool picked = false;
    for (int pool_iy = -kPickHalf; pool_iy <= kPickHalf && !picked; ++pool_iy)
    {
        const int pool_y = pool_iy * kPickStep;
        for (int pool_ix = -kPickHalf; pool_ix <= kPickHalf; ++pool_ix)
        {
            const int pool_x = pool_ix * kPickStep;
            const uint2 pool_px = uint2(clamp(
                int2(pool_centre) + int2(pool_x, pool_y), int2(0, 0), int2(in_max)));
            const float2 pool_guide = g_guide.Load(int3(pool_px, 0));
            const float pool_normal_gate =
                step(kMinNormalDot, dot(n, DecodePackedNormal(asuint(pool_guide.x))));
            const float pool_depth_gate = step(
                abs(linear_depth - pool_guide.y) / (pool_guide.y + linear_depth),
                kGuideDepthRatio);
            if ((pool_normal_gate * pool_depth_gate) <= 0.0f) continue;
            cumulative += 1.0f;
            if (pick_target < cumulative)
            {
                LoadRaw(pool_px, in_w, a_selected, b_selected);
                picked = true;
                break;
            }
        }
    }

    if (kFireflyStrength > 0.0f)
    {
        const float reference_luma = pool_luma_sum / pool_count;
        const float cap = reference_luma * kFireflyRatio;
        const float selected_luma = b_selected.w + dot(b_selected.xyz, n);
        if ((reference_luma > 0.0f) && (selected_luma > cap))
        {
            const float scale = exp2(-kFireflyStrength * log2(selected_luma / cap));
            a_selected.xy *= scale;
            b_selected *= scale;
        }
    }

    const float4 game_out = g_out[px];

    const float wide_luma = wide_luma_sum / pool_count;
    const float wide_ao = wide_ao_sum / pool_count;
    const float local_luma =
        max(0.0f, (game_out.r + 2.0f * game_out.g + game_out.b) * 0.25f);
    const float local_ao = saturate(game_out.a);

    const float luma_scale =
        (wide_luma > 1e-6f) ? min(local_luma / wide_luma, 4.0f) : 1.0f;
    a_selected.xy *= luma_scale;
    b_selected *= luma_scale;

    const float raw_ao = saturate(a_selected.z);
    float ao = raw_ao;
    if (local_ao <= wide_ao)
    {
        if (wide_ao > 1e-6f)
        {
            ao = raw_ao * local_ao / wide_ao;
        }
    }
    else
    {
        ao = 1.0f - (1.0f - raw_ao) * (1.0f - local_ao) / (1.0f - wide_ao);
    }
    a_selected.z = ao;

    const float picked_base = b_selected.w + dot(b_selected.xyz, n);
    const float4 raw_out = float4(
        a_selected.x - a_selected.y + picked_base,
        picked_base + a_selected.y,
        -a_selected.x - a_selected.y + picked_base,
        a_selected.z);
    g_out[px] = (mirror > 0.0f) ? lerp(raw_out, game_out, mirror) : raw_out;
}
