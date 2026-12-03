/*
 * Copyright (C) 2026 Carlos Lopez, speedlemur
 * SPDX-License-Identifier: MIT
 *
 * forzahorizon6-rr: RTGI denoiser replacements located by shader identity instead of hash.
 *
 * On Medium and High RTGI, replaces the denoising stages so DLSS-RR receives the
 * current-frame ray signal. Each game compute shader is classified at init_pipeline
 * (rtgi_signature.hpp); discovered hashes receive live, per-device runtime replacements
 * on the bind-time replacement path, so a toggle applies within a frame and the game's
 * pipelines are never modified.
 */

#pragma once

#include <windows.h>

#include <algorithm>
#include <array>
#include <cstdint>
#include <format>
#include <mutex>
#include <shared_mutex>
#include <span>
#include <string>
#include <unordered_set>
#include <vector>

#include <include/reshade.hpp>
#include <embed/shaders.h>

#include "../../../utils/data.hpp"
#include "../../../utils/hash.hpp"
#include "../../../utils/shader.hpp"
#include "./rtgi_signature.hpp"

namespace rtgi_patcher {

inline constexpr uint8_t HIGH_TIER_MASK = 1u << 0u;
inline constexpr uint8_t MEDIUM_TIER_MASK = 1u << 1u;

struct RoleReplacement {
  std::span<const uint8_t> shader;
  uint8_t tier_mask = 0u;
};

// Indexed by Role.
inline constexpr std::array<RoleReplacement, ROLE_COUNT> ROLE_REPLACEMENTS = {{
    {.shader = __fh6_rtgi_spatial_filter_disk, .tier_mask = HIGH_TIER_MASK | MEDIUM_TIER_MASK},
    {.shader = __fh6_rtgi_temporal_filter, .tier_mask = HIGH_TIER_MASK},
    {.shader = __fh6_rtgi_resolve, .tier_mask = HIGH_TIER_MASK},
    {.shader = __fh6_rtgi_temporal_filter, .tier_mask = MEDIUM_TIER_MASK},
    {.shader = __fh6_rtgi_upscale2x, .tier_mask = MEDIUM_TIER_MASK},
}};

// utils::pipeline never marks replacement pipelines (is_replacement stays false), so this
// add-on's own replacement and guide compute shaders are excluded by bytecode CRC32.
static const std::array<uint32_t, 5> OWN_SHADER_HASHES = [] {
  constexpr std::array<std::span<const uint8_t>, 5> own_shaders = {
      __fh6_rtgi_spatial_filter_disk,
      __fh6_rtgi_temporal_filter,
      __fh6_rtgi_resolve,
      __fh6_rtgi_upscale2x,
      __fh6_guide_nr,
  };
  std::array<uint32_t, 5> hashes = {};
  std::ranges::transform(own_shaders, hashes.begin(), [](std::span<const uint8_t> shader) {
    return renodx::utils::hash::ComputeCRC32(shader.data(), shader.size());
  });
  return hashes;
}();

struct State {
  std::shared_mutex mutex;
  reshade::api::device* device = nullptr;
  uint8_t enabled_tier_mask = 0u;
  std::array<std::vector<uint32_t>, ROLE_COUNT> role_shader_hashes = {};
  // Hashes registered on `device`; empty whenever `device` is null.
  std::unordered_set<uint32_t> registered_shader_hashes;
  std::array<bool, ROLE_COUNT> warned_abi_mismatch = {};
  bool warned_ambiguous_fallback = false;
};
static State state;

// Bind-time role lookup, kept outside State so OnBindPipeline never takes State::mutex.
static renodx::utils::data::ParallelFlatHashMap<uint32_t, Role, std::shared_mutex> shader_roles;

static void Reconcile() {
  // The lock stays held across the runtime-replacement calls so registration is serialized with
  // discovery: a concurrent toggle can neither miss a newly discovered hash nor re-register a
  // disabled one. Pipeline destruction inside these calls cannot re-enter this module because it
  // observes no destroy_pipeline event.
  std::unique_lock lock(state.mutex);
  // A tier applies only when every role it replaces is resolved, so a fail-closed role never
  // leaves a partial bypass (for example spatial and resolve replaced, temporal original).
  const auto is_tier_ready = [](uint8_t tier_mask) {
    if ((state.enabled_tier_mask & tier_mask) == 0u) return false;
    for (size_t role_index = 0u; role_index < ROLE_COUNT; ++role_index) {
      if ((ROLE_REPLACEMENTS[role_index].tier_mask & tier_mask) != 0u && state.role_shader_hashes[role_index].empty()) {
        return false;
      }
    }
    return true;
  };
  const uint8_t ready_tier_mask = static_cast<uint8_t>(
      (is_tier_ready(HIGH_TIER_MASK) ? HIGH_TIER_MASK : 0u) | (is_tier_ready(MEDIUM_TIER_MASK) ? MEDIUM_TIER_MASK : 0u));
  for (size_t role_index = 0u; role_index < ROLE_COUNT; ++role_index) {
    const bool replace_role = state.device != nullptr && (ROLE_REPLACEMENTS[role_index].tier_mask & ready_tier_mask) != 0u;
    for (const uint32_t shader_hash : state.role_shader_hashes[role_index]) {
      if (state.registered_shader_hashes.contains(shader_hash) == replace_role) continue;
      if (replace_role) {
        renodx::utils::shader::AddRuntimeReplacement(state.device, shader_hash, ROLE_REPLACEMENTS[role_index].shader);
        state.registered_shader_hashes.insert(shader_hash);
      } else {
        renodx::utils::shader::RemoveRuntimeReplacements(state.device, {shader_hash});
        state.registered_shader_hashes.erase(shader_hash);
      }
    }
  }
}

static void OnInitDevice(reshade::api::device* device) {
  int vendor_id = 0;
  if (!device->get_property(reshade::api::device_properties::vendor_id, &vendor_id) || vendor_id != 0x10DE) return;
  {
    std::unique_lock lock(state.mutex);
    if (state.device != device) {
      state.device = device;
      state.registered_shader_hashes.clear();
    }
  }
  Reconcile();
}

static void OnDestroyDevice(reshade::api::device* device) {
  // utils::shader erases this device's runtime replacements on destroy_device.
  std::unique_lock lock(state.mutex);
  if (state.device != device) return;
  state.device = nullptr;
  state.registered_shader_hashes.clear();
}

static void OnInitPipeline(
    reshade::api::device* /*device*/,
    reshade::api::pipeline_layout /*layout*/,
    uint32_t subobject_count,
    const reshade::api::pipeline_subobject* subobjects,
    reshade::api::pipeline /*pipeline*/) {
  bool discovered_shader = false;
  for (uint32_t index = 0u; index < subobject_count; ++index) {
    if (subobjects[index].type != reshade::api::pipeline_subobject_type::compute_shader) continue;
    const auto* desc = static_cast<const reshade::api::shader_desc*>(subobjects[index].data);
    if (desc == nullptr || desc->code == nullptr || desc->code_size == 0u) continue;
    const std::span<const uint8_t> bytecode = {static_cast<const uint8_t*>(desc->code), desc->code_size};
    const Classification classification = Classify(bytecode);
    if (classification.kind == MatchKind::NONE) continue;
    // Classification runs first so only candidate shaders pay for the CRC32.
    const uint32_t shader_hash = renodx::utils::hash::ComputeCRC32(bytecode.data(), bytecode.size());
    if (std::ranges::find(OWN_SHADER_HASHES, shader_hash) != OWN_SHADER_HASHES.end()) continue;
    const auto role_index = static_cast<size_t>(classification.role);
    switch (classification.kind) {
      case MatchKind::DEBUG_NAME:
      case MatchKind::PSV0: {
        bool inserted = false;
        {
          std::unique_lock lock(state.mutex);
          auto& role_shader_hashes = state.role_shader_hashes[role_index];
          if (std::ranges::find(role_shader_hashes, shader_hash) == role_shader_hashes.end()) {
            role_shader_hashes.push_back(shader_hash);
            shader_roles.insert_or_assign(shader_hash, classification.role);
            inserted = true;
          }
        }
        if (inserted) {
          discovered_shader = true;
          reshade::log::message(
              reshade::log::level::info,
              std::format(
                  "rtgi_patcher: {} -> 0x{:08X} ({})",
                  TARGETS[role_index].pdb_name,
                  shader_hash,
                  (classification.kind == MatchKind::DEBUG_NAME ? "debug name" : "PSV0 fallback"))
                  .c_str());
        }
        break;
      }
      case MatchKind::DEBUG_NAME_ABI_MISMATCH: {
        bool first_warning = false;
        {
          std::unique_lock lock(state.mutex);
          first_warning = !state.warned_abi_mismatch[role_index];
          state.warned_abi_mismatch[role_index] = true;
        }
        if (first_warning) {
          reshade::log::message(
              reshade::log::level::warning,
              std::format(
                  "rtgi_patcher: {} (0x{:08X}) matched by debug name but failed the PSV0 ABI check; not replaced",
                  TARGETS[role_index].pdb_name,
                  shader_hash)
                  .c_str());
        }
        break;
      }
      case MatchKind::PSV0_AMBIGUOUS: {
        bool first_warning = false;
        {
          std::unique_lock lock(state.mutex);
          first_warning = !state.warned_ambiguous_fallback;
          state.warned_ambiguous_fallback = true;
        }
        if (first_warning) {
          reshade::log::message(
              reshade::log::level::warning,
              std::format(
                  "rtgi_patcher: 0x{:08X} has no debug name and its PSV0 matches more than one RTGI target; not replaced",
                  shader_hash)
                  .c_str());
        }
        break;
      }
      case MatchKind::NONE:
        break;
    }
  }
  if (discovered_shader) {
    Reconcile();
  }
}

static void Use(DWORD fdw_reason) {
  renodx::utils::shader::Use(fdw_reason);
  switch (fdw_reason) {
    case DLL_PROCESS_ATTACH:
      reshade::register_event<reshade::addon_event::init_device>(OnInitDevice);
      reshade::register_event<reshade::addon_event::destroy_device>(OnDestroyDevice);
      // Registered directly (not as a utils::pipeline init callback, which runs under the
      // pipeline_infos write lock) and after utils::shader::Use, so the pipeline is already
      // tracked when AddRuntimeReplacement looks up its handles.
      reshade::register_event<reshade::addon_event::init_pipeline>(OnInitPipeline);
      break;
    case DLL_PROCESS_DETACH:
      reshade::unregister_event<reshade::addon_event::init_pipeline>(OnInitPipeline);
      reshade::unregister_event<reshade::addon_event::destroy_device>(OnDestroyDevice);
      reshade::unregister_event<reshade::addon_event::init_device>(OnInitDevice);
      break;
  }
}

}  // namespace rtgi_patcher
