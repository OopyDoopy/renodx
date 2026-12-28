/*
 * Copyright (C) 2026 Carlos Lopez, speedlemur
 * SPDX-License-Identifier: MIT
 */

#pragma once

#include <algorithm>
#include <array>
#include <cctype>
#include <cstdint>
#include <cstring>
#include <iterator>
#include <optional>
#include <ranges>
#include <span>
#include <string_view>
#include <vector>

#include "../../../utils/shader_compiler_directx.hpp"

namespace rtgi_patcher {

enum class Role : uint8_t {
  SPATIAL_FILTER_DISK,
  TEMPORAL_FILTER_HIGH,
  RESOLVE_HIGH,
  TEMPORAL_FILTER_MEDIUM,
  UPSCALE_2X_MEDIUM,
  SSR_PREPARE_INPUTS_FULL_RATE,
  SSR_TIDY_CHECKERBOARD,
};
inline constexpr size_t ROLE_COUNT = 7u;

enum class MatchKind : uint8_t {
  NONE,
  DEBUG_NAME,
  DEBUG_NAME_ABI_MISMATCH,
  PSV0,
  PSV0_AMBIGUOUS,
};

struct ResourceBinding {
  uint32_t res_type = 0u;
  uint32_t space = 0u;
  uint32_t lower_bound = 0u;
  uint32_t upper_bound = 0u;

  // Avoid MSVC STL's _Find_vectorized static assertion for 16-byte trivially equality-comparable structs.
  constexpr bool operator==(const ResourceBinding& other) const {
    return res_type == other.res_type && space == other.space
        && lower_bound == other.lower_bound && upper_bound == other.upper_bound;
  }
};

struct Target {
  Role role = Role::SPATIAL_FILTER_DISK;
  std::string_view pdb_name;
  std::array<uint32_t, 3> num_threads = {};
  std::span<const ResourceBinding> resources;
  // False when other game shaders share this exact ABI with different code (the SSR variants), so only the debug name may match.
  bool psv0_fallback = true;
};

struct Classification {
  MatchKind kind = MatchKind::NONE;
  Role role = Role::SPATIAL_FILTER_DISK;
};

// ILDN: uint16 flags, uint16 name length, then the name.
inline constexpr size_t DEBUG_NAME_TEXT_OFFSET = 4u;
// PSV0: uint32 runtime-info size, runtime info, uint32 resource count, uint32 bind-info size, bind infos.
inline constexpr size_t PSV_RUNTIME_INFO_SHADER_STAGE_OFFSET = 24u;
inline constexpr size_t PSV_RUNTIME_INFO_NUM_THREADS_OFFSET = 36u;
inline constexpr size_t PSV_RUNTIME_INFO_2_SIZE = 48u;
inline constexpr size_t PSV_RESOURCE_BIND_INFO_0_SIZE = 16u;
inline constexpr uint32_t PSV_SHADER_KIND_COMPUTE = 5u;
inline constexpr uint32_t PSV_RESOURCE_CBV = 2u;
inline constexpr uint32_t PSV_RESOURCE_SRV_TYPED = 3u;
inline constexpr uint32_t PSV_RESOURCE_SRV_STRUCTURED = 5u;
inline constexpr uint32_t PSV_RESOURCE_UAV_TYPED = 6u;
inline constexpr uint32_t RTGI_REGISTER_SPACE = 36u;

inline constexpr std::array<ResourceBinding, 8> SPATIAL_FILTER_DISK_RESOURCES = {{
    {.res_type = PSV_RESOURCE_CBV, .space = RTGI_REGISTER_SPACE, .lower_bound = 0u, .upper_bound = 0u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 0u, .upper_bound = 0u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 1u, .upper_bound = 1u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 22u, .upper_bound = 22u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 23u, .upper_bound = 23u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 28u, .upper_bound = 28u},
    {.res_type = PSV_RESOURCE_UAV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 2u, .upper_bound = 2u},
    {.res_type = PSV_RESOURCE_UAV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 3u, .upper_bound = 3u},
}};

inline constexpr std::array<ResourceBinding, 18> TEMPORAL_FILTER_RESOURCES = {{
    {.res_type = PSV_RESOURCE_CBV, .space = RTGI_REGISTER_SPACE, .lower_bound = 0u, .upper_bound = 0u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 2u, .upper_bound = 2u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 3u, .upper_bound = 3u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 4u, .upper_bound = 4u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 6u, .upper_bound = 6u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 7u, .upper_bound = 7u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 20u, .upper_bound = 20u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 26u, .upper_bound = 26u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 27u, .upper_bound = 27u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 28u, .upper_bound = 28u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 37u, .upper_bound = 37u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 47u, .upper_bound = 47u},
    {.res_type = PSV_RESOURCE_SRV_STRUCTURED, .space = 0u, .lower_bound = 96u, .upper_bound = 96u},
    {.res_type = PSV_RESOURCE_UAV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 2u, .upper_bound = 2u},
    {.res_type = PSV_RESOURCE_UAV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 3u, .upper_bound = 3u},
    {.res_type = PSV_RESOURCE_UAV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 4u, .upper_bound = 4u},
    {.res_type = PSV_RESOURCE_UAV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 30u, .upper_bound = 30u},
    {.res_type = PSV_RESOURCE_UAV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 31u, .upper_bound = 31u},
}};

inline constexpr std::array<ResourceBinding, 6> RESOLVE_RESOURCES = {{
    {.res_type = PSV_RESOURCE_CBV, .space = RTGI_REGISTER_SPACE, .lower_bound = 0u, .upper_bound = 0u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 0u, .upper_bound = 0u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 1u, .upper_bound = 1u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 22u, .upper_bound = 22u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 23u, .upper_bound = 23u},
    {.res_type = PSV_RESOURCE_UAV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 0u, .upper_bound = 0u},
}};

inline constexpr std::array<ResourceBinding, 7> UPSCALE_2X_RESOURCES = {{
    {.res_type = PSV_RESOURCE_CBV, .space = RTGI_REGISTER_SPACE, .lower_bound = 0u, .upper_bound = 0u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 0u, .upper_bound = 0u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 1u, .upper_bound = 1u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 22u, .upper_bound = 22u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 23u, .upper_bound = 23u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 38u, .upper_bound = 38u},
    {.res_type = PSV_RESOURCE_UAV_TYPED, .space = RTGI_REGISTER_SPACE, .lower_bound = 0u, .upper_bound = 0u},
}};

inline constexpr std::array<ResourceBinding, 12> SSR_PREPARE_INPUTS_RESOURCES = {{
    {.res_type = PSV_RESOURCE_CBV, .space = 0u, .lower_bound = 3u, .upper_bound = 3u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = 40u, .lower_bound = 0u, .upper_bound = UINT32_MAX},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = 0u, .lower_bound = 0u, .upper_bound = 0u},
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = 0u, .lower_bound = 1u, .upper_bound = 1u},
    {.res_type = PSV_RESOURCE_UAV_TYPED, .space = 0u, .lower_bound = 1u, .upper_bound = 1u},
    {.res_type = PSV_RESOURCE_UAV_TYPED, .space = 0u, .lower_bound = 2u, .upper_bound = 2u},
    {.res_type = PSV_RESOURCE_UAV_TYPED, .space = 0u, .lower_bound = 3u, .upper_bound = 3u},
    {.res_type = PSV_RESOURCE_UAV_TYPED, .space = 0u, .lower_bound = 4u, .upper_bound = 4u},
    {.res_type = PSV_RESOURCE_UAV_TYPED, .space = 0u, .lower_bound = 5u, .upper_bound = 5u},
    {.res_type = PSV_RESOURCE_UAV_TYPED, .space = 0u, .lower_bound = 6u, .upper_bound = 6u},
    {.res_type = PSV_RESOURCE_UAV_TYPED, .space = 0u, .lower_bound = 7u, .upper_bound = 7u},
    {.res_type = PSV_RESOURCE_UAV_TYPED, .space = 0u, .lower_bound = 8u, .upper_bound = 8u},
}};

inline constexpr std::array<ResourceBinding, 4> SSR_TIDY_CHECKERBOARD_RESOURCES = {{
    {.res_type = PSV_RESOURCE_SRV_TYPED, .space = 0u, .lower_bound = 0u, .upper_bound = 0u},
    {.res_type = PSV_RESOURCE_UAV_TYPED, .space = 0u, .lower_bound = 0u, .upper_bound = 0u},
    {.res_type = PSV_RESOURCE_UAV_TYPED, .space = 0u, .lower_bound = 1u, .upper_bound = 1u},
    {.res_type = PSV_RESOURCE_UAV_TYPED, .space = 0u, .lower_bound = 2u, .upper_bound = 2u},
}};

// Indexed by Role.
inline constexpr std::array<Target, ROLE_COUNT> TARGETS = {{
    {
        .role = Role::SPATIAL_FILTER_DISK,
        .pdb_name = "RTGI_SpatialFilter_Disk.cshader.pdb",
        .num_threads = {8u, 8u, 1u},
        .resources = SPATIAL_FILTER_DISK_RESOURCES,
    },
    {
        .role = Role::TEMPORAL_FILTER_HIGH,
        .pdb_name = "RTGI_TemporalFilter.cshader.pdb",
        .num_threads = {8u, 8u, 1u},
        .resources = TEMPORAL_FILTER_RESOURCES,
    },
    {
        .role = Role::RESOLVE_HIGH,
        .pdb_name = "RTGI_Resolve.cshader.pdb",
        .num_threads = {8u, 8u, 1u},
        .resources = RESOLVE_RESOURCES,
    },
    {
        .role = Role::TEMPORAL_FILTER_MEDIUM,
        .pdb_name = "RTGI_TemporalFilter_Neighborhood_Search.cshader.pdb",
        .num_threads = {8u, 8u, 1u},
        .resources = TEMPORAL_FILTER_RESOURCES,
    },
    {
        .role = Role::UPSCALE_2X_MEDIUM,
        .pdb_name = "RTGI_Upscale2x.cshader.pdb",
        .num_threads = {16u, 8u, 1u},
        .resources = UPSCALE_2X_RESOURCES,
    },
    {
        .role = Role::SSR_PREPARE_INPUTS_FULL_RATE,
        .pdb_name = "SSR_FullScreen_PrepareInputs_Rough_MipFiltered_DXR.cshader.pdb",
        .num_threads = {8u, 8u, 1u},
        .resources = SSR_PREPARE_INPUTS_RESOURCES,
        .psv0_fallback = false,
    },
    {
        .role = Role::SSR_TIDY_CHECKERBOARD,
        .pdb_name = "SSR_FullScreen_TidyCheckerboard_Rough_MipFiltered.cshader.pdb",
        .num_threads = {8u, 8u, 1u},
        .resources = SSR_TIDY_CHECKERBOARD_RESOURCES,
        .psv0_fallback = false,
    },
}};
static_assert(std::ranges::all_of(std::views::iota(size_t{0u}, ROLE_COUNT), [](size_t role_index) {
  return TARGETS[role_index].role == static_cast<Role>(role_index);
}));

inline Classification Classify(std::span<const uint8_t> bytecode) {
  namespace directx = renodx::utils::shader::compiler::directx;
  const auto read_u32 = [](std::span<const uint8_t> data, size_t offset) -> std::optional<uint32_t> {
    if (offset > data.size() || data.size() - offset < sizeof(uint32_t)) return std::nullopt;
    uint32_t value = 0u;
    std::memcpy(&value, data.data() + offset, sizeof(value));
    return value;
  };

  if (bytecode.size() < sizeof(directx::DxilContainerHeader)) return {};
  directx::DxilContainerHeader container_header = {};
  std::memcpy(&container_header, bytecode.data(), sizeof(container_header));
  if (container_header.four_cc != directx::FourCC('D', 'X', 'B', 'C')) return {};
  if (container_header.container_size > bytecode.size()) return {};
  const auto container = bytecode.first(container_header.container_size);

  std::optional<std::span<const uint8_t>> debug_name_part;
  std::span<const uint8_t> psv0_part;
  for (uint32_t part_index = 0u; part_index < container_header.part_count; ++part_index) {
    const auto part_offset = read_u32(
        container, sizeof(directx::DxilContainerHeader) + (size_t{part_index} * sizeof(uint32_t)));
    if (!part_offset.has_value()) return {};
    const auto part_four_cc = read_u32(container, *part_offset);
    const auto part_size = read_u32(container, size_t{*part_offset} + sizeof(uint32_t));
    if (!part_four_cc.has_value() || !part_size.has_value()) return {};
    const size_t part_data_offset = size_t{*part_offset} + sizeof(directx::DxilPartHeader);
    if (container.size() - part_data_offset < *part_size) return {};
    switch (*part_four_cc) {
      case directx::FourCC('I', 'L', 'D', 'N'):
        debug_name_part = container.subspan(part_data_offset, *part_size);
        break;
      case directx::FourCC('P', 'S', 'V', '0'):
        psv0_part = container.subspan(part_data_offset, *part_size);
        break;
      default:
        break;
    }
  }

  const Target* named_target = nullptr;
  if (debug_name_part.has_value()) {
    if (debug_name_part->size() < DEBUG_NAME_TEXT_OFFSET) return {};
    uint16_t name_length = 0u;
    std::memcpy(&name_length, debug_name_part->data() + sizeof(uint16_t), sizeof(name_length));
    if (debug_name_part->size() - DEBUG_NAME_TEXT_OFFSET < name_length) return {};
    const std::string_view debug_name(
        reinterpret_cast<const char*>(debug_name_part->data() + DEBUG_NAME_TEXT_OFFSET), name_length);
    // npos + 1 wraps to 0, so a bare file name is kept whole.
    const std::string_view pdb_name = debug_name.substr(debug_name.find_last_of("\\/") + 1u);
    const auto target = std::ranges::find_if(TARGETS, [&pdb_name](const Target& candidate) {
      return std::ranges::equal(pdb_name, candidate.pdb_name, [](char left, char right) {
        return std::tolower(static_cast<unsigned char>(left)) == std::tolower(static_cast<unsigned char>(right));
      });
    });
    // A shader that carries a debug name is never retried through the PSV0 fallback.
    if (target == TARGETS.end()) return {};
    named_target = &*target;
  }

  struct ShaderAbi {
    uint32_t shader_stage = 0u;
    std::array<uint32_t, 3> num_threads = {};
    std::vector<ResourceBinding> resources;
  };
  const std::optional<ShaderAbi> shader_abi = [&]() -> std::optional<ShaderAbi> {
    const auto runtime_info_size = read_u32(psv0_part, 0u);
    if (!runtime_info_size.has_value() || *runtime_info_size < PSV_RUNTIME_INFO_2_SIZE) return std::nullopt;
    const auto runtime_info = psv0_part.subspan(sizeof(uint32_t));
    const auto num_threads_x = read_u32(runtime_info, PSV_RUNTIME_INFO_NUM_THREADS_OFFSET);
    const auto num_threads_y = read_u32(runtime_info, PSV_RUNTIME_INFO_NUM_THREADS_OFFSET + sizeof(uint32_t));
    const auto num_threads_z = read_u32(runtime_info, PSV_RUNTIME_INFO_NUM_THREADS_OFFSET + (2u * sizeof(uint32_t)));
    const size_t resource_count_offset = sizeof(uint32_t) + size_t{*runtime_info_size};
    const auto resource_count = read_u32(psv0_part, resource_count_offset);
    if (!num_threads_x.has_value() || !num_threads_y.has_value() || !num_threads_z.has_value()
        || !resource_count.has_value()) {
      return std::nullopt;
    }
    ShaderAbi abi = {
        .shader_stage = runtime_info[PSV_RUNTIME_INFO_SHADER_STAGE_OFFSET],
        .num_threads = {*num_threads_x, *num_threads_y, *num_threads_z},
    };
    if (*resource_count == 0u) return abi;
    const auto bind_info_size = read_u32(psv0_part, resource_count_offset + sizeof(uint32_t));
    if (!bind_info_size.has_value() || *bind_info_size < PSV_RESOURCE_BIND_INFO_0_SIZE) return std::nullopt;
    const size_t bind_infos_offset = resource_count_offset + (2u * sizeof(uint32_t));
    for (uint32_t resource_index = 0u; resource_index < *resource_count; ++resource_index) {
      const size_t bind_info_offset = bind_infos_offset + (size_t{resource_index} * size_t{*bind_info_size});
      const auto res_type = read_u32(psv0_part, bind_info_offset);
      const auto space = read_u32(psv0_part, bind_info_offset + sizeof(uint32_t));
      const auto lower_bound = read_u32(psv0_part, bind_info_offset + (2u * sizeof(uint32_t)));
      const auto upper_bound = read_u32(psv0_part, bind_info_offset + (3u * sizeof(uint32_t)));
      if (!res_type.has_value() || !space.has_value() || !lower_bound.has_value() || !upper_bound.has_value()) {
        return std::nullopt;
      }
      abi.resources.push_back({
          .res_type = *res_type,
          .space = *space,
          .lower_bound = *lower_bound,
          .upper_bound = *upper_bound,
      });
    }
    return abi;
  }();

  const auto matches_abi = [&shader_abi](const Target& target, bool exact_resources) {
    if (!shader_abi.has_value()) return false;
    if (shader_abi->shader_stage != PSV_SHADER_KIND_COMPUTE || shader_abi->num_threads != target.num_threads) return false;
    if (exact_resources && shader_abi->resources.size() != target.resources.size()) return false;
    return std::ranges::all_of(target.resources, [&shader_abi](const ResourceBinding& required) {
      return std::ranges::find(shader_abi->resources, required) != shader_abi->resources.end();
    });
  };

  if (named_target != nullptr) {
    return {
        .kind = (matches_abi(*named_target, false) ? MatchKind::DEBUG_NAME : MatchKind::DEBUG_NAME_ABI_MISMATCH),
        .role = named_target->role,
    };
  }

  const auto matches_exact_abi = [&matches_abi](const Target& target) {
    return target.psv0_fallback && matches_abi(target, true);
  };
  const auto fallback_target = std::ranges::find_if(TARGETS, matches_exact_abi);
  if (fallback_target == TARGETS.end()) return {};
  // Exact PSV0 cannot separate targets that share one ABI (both temporal filters), so fail closed.
  if (std::any_of(std::next(fallback_target), TARGETS.end(), matches_exact_abi)) {
    return {.kind = MatchKind::PSV0_AMBIGUOUS};
  }
  return {.kind = MatchKind::PSV0, .role = fallback_target->role};
}

}  // namespace rtgi_patcher
