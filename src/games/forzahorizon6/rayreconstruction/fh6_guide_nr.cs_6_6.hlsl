// forzahorizon6-rr: DLSS-RR guide generation (M3a).
//
// Not a replacement — this is the add-on's own compute pass, dispatched on the
// game's command list right before the RR evaluate (control-rr rrg pattern).
// It decodes the packed G-buffer normal written by the G-buffer writers
// (R32_UINT target, 12+12-bit packing at bits 8..19 / 20..31, as decoded by
// the game's own resolve chain), transforms it to view space, and packs it with
// linear roughness derived from the packed normal word's low-byte gloss as
// DLSS-RR expects (ePacked: normal xyz + roughness in alpha). It also writes a
// linear-albedo copy (DLSS-RR rejects sRGB albedo) and the SpecularAlbedo
// guide, using the game's own composite reflection weight when the material
// tables, F0 word and occlusion word are available (bit0 below), and Karis'
// environment-BRDF fit otherwise.
//
// Root signature (created in guides.hpp), 2 root parameters:
//   b0: 20 root constants: uint4 p + float4 m0/m1/m2/v
//       p.x = width, p.y = height
//       p.z = flags:
//             bit0 = game-accurate reflection weight from the material tables
//             bit1 = stencil holds the game's material class flag
//       p.w unused
//   m0..m2 = world->view matrix rows (Streamline matrix helper convention)
//   v.x = tan(fovY / 2) * aspect, v.y = signed tan(fovY / 2); both zero means the
//         camera is unknown and the view ray falls back to view forward
//   v.zw unused
//   t0: packed normal bits (r32_uint G-buffer target)
//   t1: material bits (r8g8b8a8_uint G-buffer target)
//   t2: albedo (r8g8b8a8_srgb G-buffer target, linearized on read)
//   t3: explicit F0 word (r32_uint G-buffer target)
//   t4: occlusion / gloss-scale word (r32_uint G-buffer target)
//   t5: stencil plane (X32_TYPELESS_G8X24, plane 1; stencil byte in .y)
//   t6: raw material info table, 4 uints per material
//   t7: raw material data table, 115 uints per material row
//   u0: root UAV = RGBA16F NormalRoughness output
//   u1: root UAV = RGBA8 specular albedo output
//   u2: root UAV = RGBA16F linear diffuse albedo output

Texture2D<uint> g_normal_bits : register(t0);
Texture2D<uint4> g_material_bits : register(t1);
Texture2D<float4> g_albedo : register(t2);
Texture2D<uint> g_f0_bits : register(t3);
Texture2D<uint> g_occlusion_bits : register(t4);
Texture2D<uint2> g_stencil : register(t5);
ByteAddressBuffer g_material_info : register(t6);
ByteAddressBuffer g_material_data : register(t7);
RWTexture2D<float4> g_out : register(u0);
RWTexture2D<float4> g_spec : register(u1);
RWTexture2D<float4> g_albedo_out : register(u2);

cbuffer Params : register(b0)
{
    uint4 p;
    float4 m0;
    float4 m1;
    float4 m2;
    float4 v;
};

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    if (id.x >= p.x || id.y >= p.y) return;

    // Exact copy of the resolve chain's packed-normal decode.
    const uint packed = g_normal_bits.Load(int3(int2(id.xy), 0)).x;
    const float nx0 = (float((packed >> 8u) & 4095u) * 0.0004884005174972116947174072265625f) - 1.0f;
    const float ny0 = (float(packed >> 20u) * 0.0004884005174972116947174072265625f) - 1.0f;
    const float nz0 = 1.0f - abs(nx0) - abs(ny0);
    const float neg = clamp(-nz0, 0.0f, 1.0f);
    const float nxn = ((nx0 >= 0.0f) ? -neg : neg) + nx0;
    const float nyn = ((ny0 >= 0.0f) ? -neg : neg) + ny0;
    const float nlen = rsqrt(dot(float3(nxn, nyn, nz0), float3(nxn, nyn, nz0)));
    float3 n = float3(nxn, nyn, nz0) * nlen;

    // The G-buffer packs world-space normals (built from WORLDNORMAL); DLSS-RR
    // from Streamline receives the game's real world->view matrix, so feed
    // view-space normals (control-rr convention); rows-as-basis per
    // sl_matrix_helpers: view.axis = dot(world_normal, row).
    n = normalize(float3(dot(m0.xyz, n), dot(m1.xyz, n), dot(m2.xyz, n)));

    // The game's reflection gloss is the low byte of the packed normal word
    // (lobe alpha = (1 - gloss)^2); DLSS-RR wants linear roughness.
    const float roughness = 1.0f - float(packed & 255u) * (1.0f / 255.0f);

    g_out[id.xy] = float4(n, roughness);

    // Linear diffuse albedo: DLSS-RR requires linear albedo and rejects sRGB
    // textures; the sample is already linear (hardware sRGB decode on the t2 SRV
    // read). The game-accurate path below replaces it with the composite's own
    // diffuse albedo. Metalness is the texture's linear alpha channel.
    const float4 albedo_texel = g_albedo.Load(int3(int2(id.xy), 0));
    const float3 albedo = saturate(albedo_texel.rgb);
    const float metalness = albedo_texel.a;
    float3 diffuse = albedo;

    // Specular albedo: the composite's own reflection weight replaces Karis'
    // environment-BRDF fit for every pixel whose material decodes from the
    // tables (bit0). Clear coat / car paint, "not decoded" pixels, and frames
    // missing the tables keep the analytic fit using gloss-derived roughness.
    const float2 ndc = float2(
        2.0f * (float(id.x) + 0.5f) / float(p.x) - 1.0f,
        1.0f - 2.0f * (float(id.y) + 0.5f) / float(p.y));
    const float3 dir = (v.x != 0.0f)
                           ? normalize(float3(ndc.x * v.x, ndc.y * v.y, 1.0f))
                           : float3(0.0f, 0.0f, 1.0f);
    // abs() makes n dot v independent of the view-space forward sign convention.
    const float n_dot_v = max(abs(dot(n, dir)), 1e-4f);

    bool game_weight_ok = false;
    float3 game_specular = 0.0f;
    float game_diffuse_scale = 1.0f;
    if ((p.z & 1u) != 0u)
    {
        const uint4 mat = g_material_bits.Load(int3(int2(id.xy), 0));
        // Clear coat / car paint (bit 7 of the material word) and the
        // composite's "not decoded" material flag keep the analytic fit:
        // those pixels are not described by the tables.
        const bool special =
            ((mat.w & 128u) != 0u)
            || (((p.z & 2u) != 0u) && ((g_stencil[id.xy].y & 64u) != 0u));
        const uint material_id = (mat.x << 7u) | mat.w;
        const uint4 info = g_material_info.Load4(material_id * 16u);
        const uint f387 = info.x;
        const uint f391 = info.y;
        const uint row = info.w;
        if (!special && (f387 & 0x2000000u) == 0u)
        {
            const float gloss = float(packed & 255u) * (1.0f / 255.0f);
            float3 f0;
            float metal_factor = 0.0f;
            float g;
            if ((f387 & 0x1000000u) != 0u)
            {
                // Table path: the row carries F0 and gloss directly and the
                // diffuse albedo is unscaled.
                f0 = asfloat(g_material_data.Load((row * 115u + 80u) * 4u)).xxx;
                g = asfloat(g_material_data.Load((row * 115u + 81u) * 4u));
            }
            else
            {
                float3 base;
                if ((f387 & 0x1100000u) == 0x100000u)
                {
                    // Explicit F0 word from RT6, decoded as three halves; bit
                    // 3 of f391 selects the dielectric base instead.
                    const uint f0_word = g_f0_bits[id.xy];
                    base = ((f391 & 8u) != 0u)
                               ? 0.04f
                               : float3(
                                     f16tof32((f0_word << 4u) & 0x7FF0u),
                                     f16tof32((f0_word >> 7u) & 0x7FF0u),
                                     f16tof32((f0_word >> 17u) & 0x7FE0u));
                }
                else
                {
                    base = 0.04f;
                    metal_factor = metalness;
                }
                // Pull the albedo metalness up to the material's own specular
                // level, so a bright diffuse colour still reaches full metal.
                const float k = asfloat(g_material_data.Load((row * 115u + 1u) * 4u));
                float3 metal_albedo = albedo;
                if (k != 0.0f)
                {
                    const float albedo_max = max(albedo.r, max(albedo.g, albedo.b));
                    metal_albedo = (albedo_max > 0.001f)
                                       ? (albedo * (k / min(k, albedo_max)))
                                       : k.xxx;
                }
                f0 = lerp(base, metal_albedo, metal_factor);
                g = gloss;
            }
            float occlusion = 1.0f;
            float gloss_scale = 1.0f;
            if ((f387 & 0x400000u) != 0u)
            {
                const uint occlusion_word = g_occlusion_bits[id.xy];
                occlusion = f16tof32((occlusion_word >> 7u) & 0x7FF0u);
                gloss_scale = f16tof32((occlusion_word >> 17u) & 0x7FE0u);
            }
            g *= gloss_scale;
            // The composite's analytic split of the environment BRDF into a
            // view-dependent weight A and a constant B.
            const float b_term =
                ((min(g * 0.475f, exp2(n_dot_v * -9.28f)) * 1.04166667f + 0.01822917f) * g)
                - 0.015625f;
            const float a_term = (g * 0.25f + 0.75f) - b_term;
            game_specular = saturate(occlusion * f0 * a_term + b_term);
            game_diffuse_scale = 1.0f - metal_factor;
            game_weight_ok = true;
        }
    }

    float3 specular;
    if (game_weight_ok)
    {
        specular = game_specular;
        diffuse = albedo * game_diffuse_scale;
    }
    else
    {
        const float3 f0 = saturate(0.04f + albedo * albedo * 0.5f);
        const float4 c0 = float4(-1.0f, -0.0275f, -0.572f, 0.022f);
        const float4 c1 = float4(1.0f, 0.0425f, 1.04f, -0.04f);
        const float4 r = roughness * c0 + c1;
        const float a004 = min(r.x * r.x, exp2(-9.28f * n_dot_v)) * r.x + r.y;
        const float2 ab = float2(-1.04f, 1.04f) * a004 + r.zw;
        specular = saturate(f0 * ab.x + ab.y);
    }
    g_spec[id.xy] = float4(specular, 1.0f);
    g_albedo_out[id.xy] = float4(diffuse, 1.0f);
}
