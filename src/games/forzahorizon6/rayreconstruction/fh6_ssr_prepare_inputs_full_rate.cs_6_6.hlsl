// fh6_ssr_prepare_inputs_full_rate: replaces SSR_FullScreen_PrepareInputs_Rough_MipFiltered_DXR.
// Both reflection ray lists go full rate: the screen-space list takes every non-DXR-tile pixel with
// no neighbour-copy bits, and the DXR list takes every DXR-tile pixel instead of the checkerboard
// parity half.

Texture2D<uint4> g_bindless_textures[] : register(t0, space40);
Buffer<uint4> g_tile_list : register(t0, space0);
Texture2D<uint4> g_tile_flags : register(t1, space0);
globallycoherent RWBuffer<uint> g_ss_counter_a : register(u1, space0);
RWBuffer<uint4> g_ss_list_a : register(u2, space0);
globallycoherent RWBuffer<uint> g_dxr_counter_a : register(u3, space0);
RWBuffer<uint4> g_dxr_list_a : register(u4, space0);
globallycoherent RWBuffer<uint> g_ss_counter_b : register(u5, space0);
RWBuffer<uint4> g_ss_list_b : register(u6, space0);
globallycoherent RWBuffer<uint> g_dxr_counter_b : register(u7, space0);
RWBuffer<uint4> g_dxr_list_b : register(u8, space0);

[numthreads(8, 8, 1)]
void main(uint3 group_id : SV_GroupID, uint3 local_id : SV_GroupThreadID)
{
    const uint tile = g_tile_list.Load((group_id.y * 16u) + group_id.x).x;
    const uint tile_x = tile & 0xFFFFu;
    const uint tile_y = tile >> 16u;
    const uint px = (tile_x * 8u) + local_id.x;
    const uint py = (tile_y * 8u) + local_id.y;
    const uint flags = g_tile_flags.Load(int3(tile_x, tile_y, 0)).x;

    const bool dxr_trace = (flags & 2u) != 0u;
    // Every non-DXR pixel gets its own screen-space ray, so no neighbour-copy bits are set.
    const uint ss_trace = ((flags & 2u) == 0u) ? 1u : 0u;
    const uint even_column_bit = 0u;
    const uint even_row_bit = 0u;

    // Bindless entry 36 selects whether the whole wave writes to list set A or B.
    const bool use_list_b = WaveActiveAnyTrue(g_bindless_textures[36].Load(int3(tile_x, tile_y, 0)).x != 0u);
    const bool ss_traced = ss_trace != 0u;
    // Every wave count is taken while the whole wave is active, before any lane diverges.
    const uint ss_count = WaveActiveCountBits(ss_traced);
    const uint dxr_count = WaveActiveCountBits(dxr_trace);
    const uint ss_prefix = WavePrefixCountBits(ss_traced);
    const uint dxr_prefix = WavePrefixCountBits(dxr_trace);
    uint ss_base = 0u;
    uint dxr_base = 0u;
    if (WaveIsFirstLane())
    {
        if (use_list_b)
        {
            InterlockedAdd(g_ss_counter_b[0], ss_count, ss_base);
            InterlockedAdd(g_dxr_counter_b[0], dxr_count, dxr_base);
        }
        else
        {
            InterlockedAdd(g_ss_counter_a[0], ss_count, ss_base);
            InterlockedAdd(g_dxr_counter_a[0], dxr_count, dxr_base);
        }
    }
    ss_base = WaveReadLaneFirst(ss_base);
    dxr_base = WaveReadLaneFirst(dxr_base);

    if (ss_traced)
    {
        const uint index = ss_base + ss_prefix;
        const uint packed = ((py << 15u) & 0x1FFF8000u) | (px & 0x7FFFu) | (even_column_bit << 29u)
                            | (uint(even_row_bit != 0u) << 30u) | (uint(even_column_bit != 0u && even_row_bit != 0u) << 31u);
        if (use_list_b)
        {
            g_ss_list_b[index] = packed.xxxx;
        }
        else
        {
            g_ss_list_a[index] = packed.xxxx;
        }
    }
    if (dxr_trace)
    {
        const uint index = dxr_base + dxr_prefix;
        const uint packed = ((py << 15u) & 0x1FFF8000u) | (px & 0x7FFFu);
        if (use_list_b)
        {
            g_dxr_list_b[index] = packed.xxxx;
        }
        else
        {
            g_dxr_list_a[index] = packed.xxxx;
        }
    }
}
