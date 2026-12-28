/*
 * Copyright (C) 2026 Carlos Lopez, speedlemur
 * SPDX-License-Identifier: MIT
 *
 * forzahorizon6-rr: real DLSS-RR guide buffers (M3a, experimental).
 *
 * Captures the game's live G-buffer render targets and generates the RR guide
 * buffers from them:
 *   - NormalRoughness: decoded from the packed normal target (R32_UINT, the
 *     12+12-bit packing used by the game's own resolve chain), transformed to
 *     view space, plus linear roughness from the packed word's low-byte gloss,
 *     by our own compute pass (rayreconstruction/fh6_guide_nr.cs_6_6.hlsl)
 *     dispatched on the game's command list right before the RR evaluate.
 *   - Albedo: linearized copy written by the same pass (DLSS-RR requires
 *     linear albedo; the captured G-buffer target is sRGB and unsupported).
 *   - SpecularAlbedo: generated in the same pass from the game's own composite
 *     reflection weight, falling back to Karis' environment-BRDF fit for clear
 *     coat / car paint, undecoded materials, or missing table inputs.
 *
 * The pass decodes the game's own material tables and the remaining G-buffer
 * words to reproduce the composite's reflection weight and diffuse albedo:
 *   RT6 r32_uint      = explicit F0 word
 *   RT7 r32_uint      = occlusion / gloss-scale word
 *   MaterialIDInfo    = 65536-byte table, 4 uints per material
 *   MaterialIDMaterialData = 1884160-byte table, 115 uints per material row
 * Each of those is optional: any missing input drops the affected pixels back
 * to the environment-BRDF fit above.
 *
 * Capture is keyed on the live render-target FORMAT SIGNATURE, not on shader
 * hashes — the writer shaders are recompiled per game build/quality tier and
 * their hashes drift (this was the initial "captures 0" cause). Verified live
 * from a garage snapshot via DevKit:
 *   RT2 r8g8b8a8_uint  = material bits
 *   RT3 r32_uint       = packed normal bits
 *   RT4 r8g8b8a8_srgb  = albedo (image-confirmed: car paint)
 *
 * Everything fails closed: any missing capture, format mismatch or pipeline
 * failure keeps the placeholder guides in charge for that frame.
 */

#pragma once

#include <windows.h>
#include <d3d12.h>

#include <array>
#include <atomic>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <map>
#include <mutex>
#include <string>
#include <unordered_map>
#include <vector>

#include <include/reshade.hpp>
#include <embed/shaders.h>

#include "../../utils/shader.hpp"
#include "../../utils/state.hpp"
#include "./patcher/rtgi_patcher.hpp"

#pragma comment(lib, "d3d12.lib")

namespace guides {

// Real guides are generated from the game's live G-buffer every evaluate; the
// placeholder guides stay as the fail-closed fallback. `enabled` is driven by
// the mod's single RR switch.
inline std::atomic<bool> enabled = false;
inline std::atomic<bool> raw_rtgi_enabled = false;

// Counts PrepareEvaluate calls that reach the guide pass so retired buffers
// are swept independently of FG present events.
inline std::atomic<uint64_t> evaluate_count{0};

// ---------------------------------------------------------------------------
// diagnostic logging
//
// Off by default; driven by the overlay's "Debug logging" switch, so it needs
// no environment variable and no rebuild. Every distinct outcome is logged once,
// so a per-frame loop cannot flood the log: the goal is to learn which gate
// rejects on a given machine, not to trace every frame.
// ---------------------------------------------------------------------------

inline std::atomic<bool> diagnostics = false;

inline bool DiagGuidesEnabled() { return diagnostics.load(); }

// Shared state for the once-per-reason log, so SetDiagnostics can clear it and
// let a later toggle-on re-report every gate.
inline std::mutex& OnceMutex() {
  static std::mutex m;
  return m;
}

inline std::map<std::string, bool>& OnceSeen() {
  static std::map<std::string, bool> seen;
  return seen;
}

// Logs `msg` the first time `key` is seen. Thread-safe.
inline void LogOnce(const std::string& key, const std::string& msg) {
  const std::lock_guard lock(OnceMutex());
  if (OnceSeen().emplace(key, true).second) {
    reshade::log::message(reshade::log::level::info, ("sl-rr guides: " + msg).c_str());
  }
}

// Logs every time (for state transitions, which are rare by construction).
inline void LogEvent(const std::string& msg) {
  reshade::log::message(reshade::log::level::info, ("sl-rr guides: " + msg).c_str());
}

// Rate-limits a message that would otherwise repeat per frame. Logs the first
// occurrence, then at most one line per interval, reporting how many repeats
// were folded in. This keeps a per-frame event visible without letting it
// crowd out everything else in the log, which is the whole point of the
// diagnostic: the capture line was producing ~53k lines out of 5.5 MB and
// burying the NGX error text we are trying to read.
struct ThrottleSlot {
  std::chrono::steady_clock::time_point last{};
  uint32_t suppressed = 0;
};

inline std::map<std::string, ThrottleSlot>& ThrottleSeen() {
  static std::map<std::string, ThrottleSlot> slots;
  return slots;
}

inline void LogThrottled(const std::string& key, const std::string& msg,
                         std::chrono::milliseconds interval = std::chrono::seconds(5)) {
  const auto now = std::chrono::steady_clock::now();
  std::string out;
  {
    const std::lock_guard lock(OnceMutex());
    ThrottleSlot& slot = ThrottleSeen()[key];
    // First sighting, or the quiet window has elapsed, emits. Otherwise just
    // count the occurrence and wait for the next emit.
    if (slot.last.time_since_epoch().count() != 0 && now - slot.last < interval) {
      ++slot.suppressed;
      return;
    }
    if (slot.suppressed != 0) {
      out = msg + " (+" + std::to_string(slot.suppressed) + " more)";
      slot.suppressed = 0;
    } else {
      out = msg;
    }
    slot.last = now;
  }
  reshade::log::message(reshade::log::level::info, ("sl-rr guides: " + out).c_str());
}

inline void SetDiagnostics(bool on) {
  const bool was = diagnostics.exchange(on);
  if (on == was) return;
  {
    const std::lock_guard lock(OnceMutex());
    OnceSeen().clear();
    ThrottleSeen().clear();
  }
  LogEvent(on ? "debug logging enabled" : "debug logging disabled");
}

// Captured G-buffer targets. `handle` is a borrowed ID3D12Resource pointer from
// the render-target bind callback, which runs on several recording threads, so
// it is NOT atomic here: `capture_mutex` serialises every read and write of
// this struct. `ref` keeps the resource alive for as long as it is captured, so
// the evaluate thread can never dereference a freed texture.
struct CapturedTexture {
  uint64_t handle = 0;
  ID3D12Resource* ref = nullptr;
  uint32_t format = 0;
  uint32_t width = 0;
  uint32_t height = 0;
};

// One lock covers capture and evaluate. The bind callback runs on every
// recording thread and PrepareEvaluate runs on the evaluate thread; without
// this they race on the handles and on the descriptor-group bookkeeping.
inline std::mutex capture_mutex;

// PrepareEvaluate creates its own D3D12 resources through ReShade's proxy
// device, and ReShade fires `init_resource` synchronously on the calling thread,
// i.e. while capture_mutex is held. OnInitResource would then take the same
// mutex and MSVC's std::mutex throws resource_deadlock_would_occur. Set for the
// whole duration of PrepareEvaluate so a re-entrant OnInitResource returns
// immediately: resources this module creates must never be recorded, or they
// would break the game's material-table creation sequence.
inline thread_local bool inside_guide_pass = false;

struct GuidePassScope {
  GuidePassScope() { inside_guide_pass = true; }
  ~GuidePassScope() { inside_guide_pass = false; }
};

inline CapturedTexture captured_albedo;    // RT4 r8g8b8a8_srgb
inline CapturedTexture captured_material;  // RT2 r8g8b8a8_uint
inline CapturedTexture captured_normal;    // RT3 r32_uint
inline CapturedTexture captured_f0;         // RT6 r32_uint explicit F0 word
inline CapturedTexture captured_occlusion;  // RT7 r32_uint occlusion / gloss scale

// The game's two persistent material tables, created once at boot as committed
// byte-address buffers. Their SRVs are not distinctive (filtering on the
// Nsight-derived 4096-element SRV shape never matched live), so the pair is
// recognised by its creation sequence instead: an unrelated 233472-byte buffer,
// then MaterialIDInfo, then MaterialIDMaterialData, created back to back.
constexpr uint64_t MATERIAL_TABLE_LEAD_BYTES = 233472;  // unrelated table created just before it
constexpr uint64_t MATERIAL_INFO_BYTES = 65536;         // 4 uints per material
constexpr uint64_t MATERIAL_DATA_BYTES = 1884160;       // 115 uints per material row

struct CapturedBuffer {
  ID3D12Resource* ref = nullptr;
  uint64_t size = 0;
};

inline CapturedBuffer captured_material_info;  // t96 MaterialIDInfo
inline CapturedBuffer captured_material_data;  // t98 MaterialIDMaterialData
inline CapturedBuffer pending_material_info;   // 65536-byte info candidate awaiting the data table

// Byte size of the most recently created resource, zero for anything that is not
// a buffer. Only OnInitResource touches it, under capture_mutex like the captures
// it decides.
inline uint64_t previous_resource_size = 0;

// Releases the currently held reference. Caller must hold capture_mutex.
inline void ClearCapture(CapturedTexture& out) {
  if (out.ref != nullptr) {
    out.ref->Release();
    out.ref = nullptr;
  }
  out.handle = 0;
  out.format = 0;
  out.width = 0;
  out.height = 0;
}

inline void StoreCapture(reshade::api::resource resource, CapturedTexture& out) {
  auto* native = reinterpret_cast<ID3D12Resource*>(resource.handle);
  if (native == nullptr) return;
  const D3D12_RESOURCE_DESC native_desc = native->GetDesc();
  // Take the new reference before dropping the old one: if this capture is the
  // resource we already hold, that keeps it alive across the swap.
  native->AddRef();
  ClearCapture(out);
  out.ref = native;
  out.handle = resource.handle;
  out.format = static_cast<uint32_t>(native_desc.Format);
  out.width = static_cast<uint32_t>(native_desc.Width);
  out.height = static_cast<uint32_t>(native_desc.Height);
}

// Same contract as ClearCapture, for the material tables.
inline void ClearBufferCapture(CapturedBuffer& out) {
  if (out.ref != nullptr) {
    out.ref->Release();
    out.ref = nullptr;
  }
  out.size = 0;
}

// Records the game's material tables from its boot-time creation sequence
// (233472-byte lead -> 65536-byte info -> 1884160-byte data); any other resource
// in between drops the pending candidate. A lone data-table buffer only drops a
// pending candidate and never clears the captured pair, because DLSS Frame
// Generation creates buffers of that size whenever its feature is (re)created;
// capture is recorded regardless of `enabled` because both tables exist long
// before RR can be switched on.
inline void OnInitResource(
    reshade::api::device* device, const reshade::api::resource_desc& desc,
    const reshade::api::subresource_data* initial_data,
    reshade::api::resource_usage initial_state, reshade::api::resource resource) {
  // ReShade reports our own resource creation from inside PrepareEvaluate, which
  // holds capture_mutex; returning before any lock keeps that re-entrancy safe.
  if (inside_guide_pass) return;
  (void)device;
  (void)initial_data;
  (void)initial_state;
  auto* native = reinterpret_cast<ID3D12Resource*>(resource.handle);
  const uint64_t size = (desc.type == reshade::api::resource_type::buffer ? desc.buffer.size : 0u);

  const std::lock_guard lock(capture_mutex);
  const uint64_t preceding_size = previous_resource_size;
  previous_resource_size = size;
  // Same ordering reason as StoreCapture: the incoming resource may be one we
  // already hold, so take the reference before dropping the old one.
  if (native != nullptr && size == MATERIAL_INFO_BYTES
      && preceding_size == MATERIAL_TABLE_LEAD_BYTES) {
    native->AddRef();
    ClearBufferCapture(pending_material_info);
    pending_material_info = {.ref = native, .size = size};
  } else if (native != nullptr && size == MATERIAL_DATA_BYTES
             && preceding_size == MATERIAL_INFO_BYTES
             && pending_material_info.ref != nullptr) {
    native->AddRef();
    ClearBufferCapture(captured_material_data);
    captured_material_data = {.ref = native, .size = size};
    ClearBufferCapture(captured_material_info);
    captured_material_info = pending_material_info;
    pending_material_info = {};
  } else if (pending_material_info.ref != nullptr) {
    ClearBufferCapture(pending_material_info);
  }
}

// Capture the live G-buffer from a bound render-target list, identified by
// its format signature. Accepts both event shapes (bind + render pass).
inline void CaptureFromViews(
    reshade::api::command_list* cmd_list, const reshade::api::resource_view* views,
    uint32_t count) {
  const bool diag = DiagGuidesEnabled();
  if (!enabled.load()) {
    if (diag) LogOnce("capture:disabled", "render targets bound but guides are disabled");
    return;
  }
  if (views == nullptr || count < 8) {
    if (diag) {
      LogOnce("capture:targetcount",
              "render target list too small to be the 8-target G-buffer (count="
                  + std::to_string(count) + ")");
    }
    return;
  }
  auto* device = cmd_list->get_device();
  if (device == nullptr) {
    if (diag) LogOnce("capture:nodevice", "render targets bound with a null device");
    return;
  }

  const auto resolve = [&](uint32_t index) -> reshade::api::resource {
    if (views[index].handle == 0u) return {0};
    return device->get_resource_from_view(views[index]);
  };
  const reshade::api::resource albedo = resolve(4);
  const reshade::api::resource material = resolve(2);
  const reshade::api::resource normal = resolve(3);
  if (albedo.handle == 0u || material.handle == 0u || normal.handle == 0u) {
    if (diag) {
      LogOnce("capture:nullviews",
              "G-buffer slots 2/3/4 are not all bound (material=0x"
                  + std::to_string(material.handle) + " normal=0x"
                  + std::to_string(normal.handle) + " albedo=0x"
                  + std::to_string(albedo.handle) + ")");
    }
    return;
  }

  const reshade::api::resource_desc albedo_desc = device->get_resource_desc(albedo);
  const reshade::api::resource_desc material_desc = device->get_resource_desc(material);
  const reshade::api::resource_desc normal_desc = device->get_resource_desc(normal);
  if (albedo_desc.type != reshade::api::resource_type::texture_2d
      || material_desc.type != reshade::api::resource_type::texture_2d
      || normal_desc.type != reshade::api::resource_type::texture_2d) {
    if (diag) LogOnce("capture:not2d", "G-buffer slots are not 2D textures");
    return;
  }
  if (albedo_desc.texture.width < 320u || albedo_desc.texture.height < 180u) {
    if (diag) {
      LogOnce("capture:small",
              "G-buffer too small to be the main pass (" + std::to_string(albedo_desc.texture.width)
                  + "x" + std::to_string(albedo_desc.texture.height) + ")");
    }
    return;
  }
  if (albedo_desc.texture.width != material_desc.texture.width
      || albedo_desc.texture.height != material_desc.texture.height
      || albedo_desc.texture.width != normal_desc.texture.width
      || albedo_desc.texture.height != normal_desc.texture.height) {
    if (diag) {
      LogOnce("capture:mismatch",
              "G-buffer slot sizes disagree (albedo "
                  + std::to_string(albedo_desc.texture.width) + "x"
                  + std::to_string(albedo_desc.texture.height) + ", material "
                  + std::to_string(material_desc.texture.width) + "x"
                  + std::to_string(material_desc.texture.height) + ", normal "
                  + std::to_string(normal_desc.texture.width) + "x"
                  + std::to_string(normal_desc.texture.height) + ")");
    }
    return;
  }
  if (albedo_desc.texture.format != reshade::api::format::r8g8b8a8_unorm_srgb
      || material_desc.texture.format != reshade::api::format::r8g8b8a8_uint
      || normal_desc.texture.format != reshade::api::format::r32_uint) {
    if (diag) {
      LogOnce("capture:format",
              "G-buffer formats do not match the expected signature (albedo "
                  + std::to_string(static_cast<uint32_t>(albedo_desc.texture.format))
                  + ", material "
                  + std::to_string(static_cast<uint32_t>(material_desc.texture.format))
                  + ", normal "
                  + std::to_string(static_cast<uint32_t>(normal_desc.texture.format))
                  + ")");
    }
    return;
  }

  // The explicit-F0 and occlusion words ride in the same bind. They only feed
  // the accurate-reflection path, so a missing or unexpected pair clears them
  // without rejecting the albedo/material/normal capture above.
  const reshade::api::resource f0 = resolve(6);
  const reshade::api::resource occlusion = resolve(7);
  bool extra_ok = f0.handle != 0u && occlusion.handle != 0u;
  if (extra_ok) {
    const reshade::api::resource_desc f0_desc = device->get_resource_desc(f0);
    const reshade::api::resource_desc occlusion_desc = device->get_resource_desc(occlusion);
    extra_ok = f0_desc.type == reshade::api::resource_type::texture_2d
               && occlusion_desc.type == reshade::api::resource_type::texture_2d
               && f0_desc.texture.format == reshade::api::format::r32_uint
               && occlusion_desc.texture.format == reshade::api::format::r32_uint
               && f0_desc.texture.width == albedo_desc.texture.width
               && f0_desc.texture.height == albedo_desc.texture.height
               && occlusion_desc.texture.width == albedo_desc.texture.width
               && occlusion_desc.texture.height == albedo_desc.texture.height;
  }
  if (diag && !extra_ok) {
    LogOnce("capture:extra",
            "F0/occlusion targets are not the expected r32_uint pair at the G-buffer size");
  }

  // Throttled rather than once-per-distinct-size: the capture fires on every
  // recording thread every frame, so a plain LogEvent buried the log. Keyed on
  // dimensions so a resolution change is still reported on its own line.
  if (diag) {
    const std::string dims = std::to_string(albedo_desc.texture.width) + "x"
                             + std::to_string(albedo_desc.texture.height);
    LogThrottled("capture:gbuffer:" + dims, "captured G-buffer " + dims);
  }
  {
    const std::lock_guard lock(capture_mutex);
    StoreCapture(albedo, captured_albedo);
    StoreCapture(material, captured_material);
    StoreCapture(normal, captured_normal);
    if (extra_ok) {
      StoreCapture(f0, captured_f0);
      StoreCapture(occlusion, captured_occlusion);
    } else {
      ClearCapture(captured_f0);
      ClearCapture(captured_occlusion);
    }
  }
}

inline void OnBindRenderTargetsAndDepthStencil(
    reshade::api::command_list* cmd_list, uint32_t count,
    const reshade::api::resource_view* rtvs, reshade::api::resource_view dsv) {
  (void)dsv;
  CaptureFromViews(cmd_list, rtvs, count);
}

inline void OnBeginRenderPass(
    reshade::api::command_list* cmd_list, uint32_t count,
    const reshade::api::render_pass_render_target_desc* rts,
    const reshade::api::render_pass_depth_stencil_desc* ds) {
  (void)ds;
  if (rts == nullptr || count < 8) return;
  std::array<reshade::api::resource_view, 8> views{};
  const uint32_t n = count < 8u ? count : 8u;
  for (uint32_t i = 0; i < n; ++i) views[i] = rts[i].view;
  CaptureFromViews(cmd_list, views.data(), n);
}

// --- NormalRoughness + specular guide pass (native D3D12) ------------------

inline constexpr uint64_t kRetireAfterEvaluates = 32;

struct GuidePass {
  ID3D12Resource* normal_roughness = nullptr;
  D3D12_RESOURCE_STATES normal_roughness_state = D3D12_RESOURCE_STATE_COMMON;
  ID3D12Resource* specular = nullptr;
  D3D12_RESOURCE_STATES specular_state = D3D12_RESOURCE_STATE_COMMON;
  ID3D12Resource* albedo_linear = nullptr;
  D3D12_RESOURCE_STATES albedo_linear_state = D3D12_RESOURCE_STATE_COMMON;
  ID3D12Resource* raw_rtgi_buffer = nullptr;
  uint32_t raw_rtgi_capacity = 0;
  // Retired guide textures and raw RTGI buffers stay alive across in-flight
  // command lists until kRetireAfterEvaluates evaluates later.
  struct RetiredResource {
    ID3D12Resource* resource = nullptr;
    uint64_t retired_evaluate = 0;
  };
  std::vector<RetiredResource> retired_resources;
  uint32_t width = 0;
  uint32_t height = 0;
  ID3D12RootSignature* root_signature = nullptr;
  ID3D12PipelineState* pso = nullptr;
  ID3D12RootSignature* rtgi_copy_root_signature = nullptr;
  ID3D12PipelineState* rtgi_copy_pso = nullptr;
  ID3D12RootSignature* rtgi_writeback_root_signature = nullptr;
  ID3D12PipelineState* rtgi_resolve_pso = nullptr;
  ID3D12PipelineState* rtgi_upscale2x_pso = nullptr;
  // Typed texture access is not allowed through root descriptors, so every
  // binding lives in a shader-visible descriptor heap (validated offline on
  // WARP: only descriptor tables satisfy these resource declarations). The
  // eleven descriptors are rewritten every evaluate from the currently
  // captured handles; a cached per-set table would outlive the G-buffer it
  // points at.
  ID3D12DescriptorHeap* heap = nullptr;
  UINT heap_increment = 0;
  bool init_failed = false;
  bool rtgi_init_failed = false;
};

struct PendingRawRtgiCopy {
  uint64_t root_signature = 0;
  ID3D12Resource* buffer = nullptr;
  bool is_high = false;
};

inline std::mutex pending_rtgi_mutex;
inline std::unordered_map<reshade::api::command_list*, PendingRawRtgiCopy> pending_rtgi_copies;

inline GuidePass guide_pass;

inline bool EnsureGuideTextures(ID3D12Device* device, uint32_t width, uint32_t height,
                                uint64_t current_evaluate) {
  if (guide_pass.normal_roughness != nullptr && guide_pass.width == width
      && guide_pass.height == height) {
    return true;
  }
  // Keep old guide textures and raw RTGI buffer alive across in-flight command
  // lists; swept in PrepareEvaluate after kRetireAfterEvaluates evaluates.
  if (guide_pass.normal_roughness != nullptr) {
    guide_pass.retired_resources.push_back(
        {guide_pass.normal_roughness, current_evaluate});
    guide_pass.normal_roughness = nullptr;
    guide_pass.normal_roughness_state = D3D12_RESOURCE_STATE_COMMON;
  }
  if (guide_pass.specular != nullptr) {
    guide_pass.retired_resources.push_back(
        {guide_pass.specular, current_evaluate});
    guide_pass.specular = nullptr;
    guide_pass.specular_state = D3D12_RESOURCE_STATE_COMMON;
  }
  if (guide_pass.albedo_linear != nullptr) {
    guide_pass.retired_resources.push_back(
        {guide_pass.albedo_linear, current_evaluate});
    guide_pass.albedo_linear = nullptr;
    guide_pass.albedo_linear_state = D3D12_RESOURCE_STATE_COMMON;
  }
  if (guide_pass.raw_rtgi_buffer != nullptr) {
    guide_pass.retired_resources.push_back(
        {guide_pass.raw_rtgi_buffer, current_evaluate});
    guide_pass.raw_rtgi_buffer = nullptr;
  }
  guide_pass.raw_rtgi_capacity = 0;

  D3D12_HEAP_PROPERTIES heap{};
  heap.Type = D3D12_HEAP_TYPE_DEFAULT;

  D3D12_RESOURCE_DESC nr_desc{};
  nr_desc.Dimension = D3D12_RESOURCE_DIMENSION_TEXTURE2D;
  nr_desc.Width = width;
  nr_desc.Height = height;
  nr_desc.DepthOrArraySize = 1;
  nr_desc.MipLevels = 1;
  nr_desc.Format = DXGI_FORMAT_R16G16B16A16_FLOAT;
  nr_desc.SampleDesc.Count = 1;
  nr_desc.Flags = D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS;
  const HRESULT nr_hr = device->CreateCommittedResource(
      &heap, D3D12_HEAP_FLAG_NONE, &nr_desc, D3D12_RESOURCE_STATE_COMMON,
      nullptr, IID_PPV_ARGS(&guide_pass.normal_roughness));
  if (FAILED(nr_hr) || guide_pass.normal_roughness == nullptr) {
    if (DiagGuidesEnabled()) {
      LogOnce("textures:nr",
              "CreateCommittedResource(NormalRoughness) failed hr=0x" + std::to_string(
                  static_cast<uint32_t>(nr_hr)) + " size " + std::to_string(width) + "x"
                  + std::to_string(height));
    }
    guide_pass.normal_roughness = nullptr;
    return false;
  }

  D3D12_RESOURCE_DESC spec_desc{};
  spec_desc.Dimension = D3D12_RESOURCE_DIMENSION_TEXTURE2D;
  spec_desc.Width = width;
  spec_desc.Height = height;
  spec_desc.DepthOrArraySize = 1;
  spec_desc.MipLevels = 1;
  spec_desc.Format = DXGI_FORMAT_R8G8B8A8_UNORM;
  spec_desc.SampleDesc.Count = 1;
  spec_desc.Flags = D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS;
  const HRESULT spec_hr = device->CreateCommittedResource(
      &heap, D3D12_HEAP_FLAG_NONE, &spec_desc, D3D12_RESOURCE_STATE_COMMON,
      nullptr, IID_PPV_ARGS(&guide_pass.specular));
  if (FAILED(spec_hr) || guide_pass.specular == nullptr) {
    if (DiagGuidesEnabled()) {
      LogOnce("textures:spec",
              "CreateCommittedResource(Specular) failed hr=0x"
                  + std::to_string(static_cast<uint32_t>(spec_hr)));
    }
    guide_pass.normal_roughness->Release();
    guide_pass.normal_roughness = nullptr;
    guide_pass.specular = nullptr;
    return false;
  }

  D3D12_RESOURCE_DESC alb_desc{};
  alb_desc.Dimension = D3D12_RESOURCE_DIMENSION_TEXTURE2D;
  alb_desc.Width = width;
  alb_desc.Height = height;
  alb_desc.DepthOrArraySize = 1;
  alb_desc.MipLevels = 1;
  alb_desc.Format = DXGI_FORMAT_R16G16B16A16_FLOAT;
  alb_desc.SampleDesc.Count = 1;
  alb_desc.Flags = D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS;
  const HRESULT alb_hr = device->CreateCommittedResource(
      &heap, D3D12_HEAP_FLAG_NONE, &alb_desc, D3D12_RESOURCE_STATE_COMMON,
      nullptr, IID_PPV_ARGS(&guide_pass.albedo_linear));
  if (FAILED(alb_hr) || guide_pass.albedo_linear == nullptr) {
    if (DiagGuidesEnabled()) {
      LogOnce("textures:albedo",
              "CreateCommittedResource(AlbedoLinear) failed hr=0x"
                  + std::to_string(static_cast<uint32_t>(alb_hr)));
    }
    guide_pass.normal_roughness->Release();
    guide_pass.normal_roughness = nullptr;
    guide_pass.specular->Release();
    guide_pass.specular = nullptr;
    guide_pass.albedo_linear = nullptr;
    return false;
  }

  D3D12_RESOURCE_DESC raw_desc{};
  raw_desc.Dimension = D3D12_RESOURCE_DIMENSION_BUFFER;
  raw_desc.Width = static_cast<UINT64>(width) * static_cast<UINT64>(height) * 16ull + 16ull;
  raw_desc.Height = 1;
  raw_desc.DepthOrArraySize = 1;
  raw_desc.MipLevels = 1;
  raw_desc.Format = DXGI_FORMAT_UNKNOWN;
  raw_desc.SampleDesc.Count = 1;
  raw_desc.Layout = D3D12_TEXTURE_LAYOUT_ROW_MAJOR;
  raw_desc.Flags = D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS;
  const HRESULT raw_hr = device->CreateCommittedResource(
      &heap, D3D12_HEAP_FLAG_NONE, &raw_desc, D3D12_RESOURCE_STATE_COMMON,
      nullptr, IID_PPV_ARGS(&guide_pass.raw_rtgi_buffer));
  if (FAILED(raw_hr) || guide_pass.raw_rtgi_buffer == nullptr) {
    if (DiagGuidesEnabled()) {
      LogOnce("textures:raw_rtgi",
              "CreateCommittedResource(RawRtgiBuffer) failed hr=0x"
                  + std::to_string(static_cast<uint32_t>(raw_hr)));
    }
    guide_pass.raw_rtgi_buffer = nullptr;
    guide_pass.raw_rtgi_capacity = 0;
  } else {
    guide_pass.raw_rtgi_capacity = width * height;
  }

  guide_pass.width = width;
  guide_pass.height = height;
  guide_pass.normal_roughness_state = D3D12_RESOURCE_STATE_COMMON;
  guide_pass.specular_state = D3D12_RESOURCE_STATE_COMMON;
  guide_pass.albedo_linear_state = D3D12_RESOURCE_STATE_COMMON;

  if (guide_pass.heap == nullptr) {
    D3D12_DESCRIPTOR_HEAP_DESC heap_desc{};
    heap_desc.Type = D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV;
    heap_desc.NumDescriptors = 64;  // 8 source SRVs + 3 UAVs per evaluate
    heap_desc.Flags = D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE;
    const HRESULT heap_hr = device->CreateDescriptorHeap(
        &heap_desc, IID_PPV_ARGS(&guide_pass.heap));
    if (FAILED(heap_hr) || guide_pass.heap == nullptr) {
      if (DiagGuidesEnabled()) {
        LogOnce("textures:heap",
                "CreateDescriptorHeap failed hr=0x" + std::to_string(
                    static_cast<uint32_t>(heap_hr)));
      }
      guide_pass.heap = nullptr;
      return false;
    }
    if (DiagGuidesEnabled()) {
      LogOnce("textures:ok",
              "guide textures created at " + std::to_string(width) + "x"
                  + std::to_string(height) + ", heap increment "
                  + std::to_string(device->GetDescriptorHandleIncrementSize(
                      D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV)));
    }
    guide_pass.heap_increment = device->GetDescriptorHandleIncrementSize(
        D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV);
  }
  return true;
}

inline bool EnsureGuidePipeline(ID3D12Device* device) {
  if ((guide_pass.pso == nullptr || guide_pass.root_signature == nullptr)
      && !guide_pass.init_failed) {
    D3D12_DESCRIPTOR_RANGE ranges[2] = {};
    ranges[0].RangeType = D3D12_DESCRIPTOR_RANGE_TYPE_SRV;
    ranges[0].NumDescriptors = 8;  // t0..t7
    ranges[0].BaseShaderRegister = 0;
    ranges[0].RegisterSpace = 0;
    ranges[0].OffsetInDescriptorsFromTableStart = 0;
    ranges[1].RangeType = D3D12_DESCRIPTOR_RANGE_TYPE_UAV;
    ranges[1].NumDescriptors = 3;  // u0..u2
    ranges[1].BaseShaderRegister = 0;
    ranges[1].RegisterSpace = 0;
    ranges[1].OffsetInDescriptorsFromTableStart = 8;

    D3D12_ROOT_PARAMETER params[2] = {};
    params[0].ParameterType = D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS;
    params[0].Constants.ShaderRegister = 0;
    params[0].Constants.RegisterSpace = 0;
    params[0].Constants.Num32BitValues = 20;
    params[0].ShaderVisibility = D3D12_SHADER_VISIBILITY_ALL;
    params[1].ParameterType = D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE;
    params[1].DescriptorTable.NumDescriptorRanges = 2;
    params[1].DescriptorTable.pDescriptorRanges = ranges;
    params[1].ShaderVisibility = D3D12_SHADER_VISIBILITY_ALL;

    D3D12_ROOT_SIGNATURE_DESC root_desc{};
    root_desc.NumParameters = 2;
    root_desc.pParameters = params;
    root_desc.Flags = D3D12_ROOT_SIGNATURE_FLAG_NONE;

    ID3DBlob* signature = nullptr;
    ID3DBlob* error = nullptr;
    const HRESULT serialize = D3D12SerializeRootSignature(
        &root_desc, D3D_ROOT_SIGNATURE_VERSION_1, &signature, &error);
    if (error != nullptr) error->Release();
    if (FAILED(serialize) || signature == nullptr) {
      if (DiagGuidesEnabled()) {
        LogOnce("pipeline:serialize",
                "D3D12SerializeRootSignature failed hr=0x"
                    + std::to_string(static_cast<uint32_t>(serialize)));
      }
      guide_pass.init_failed = true;
      return false;
    }
    const HRESULT created = device->CreateRootSignature(
        0, signature->GetBufferPointer(), signature->GetBufferSize(),
        IID_PPV_ARGS(&guide_pass.root_signature));
    signature->Release();
    if (FAILED(created) || guide_pass.root_signature == nullptr) {
      if (DiagGuidesEnabled()) {
        LogOnce("pipeline:rootsig",
                "CreateRootSignature failed hr=0x" + std::to_string(
                    static_cast<uint32_t>(created)));
      }
      guide_pass.init_failed = true;
      return false;
    }

    D3D12_COMPUTE_PIPELINE_STATE_DESC pso_desc{};
    pso_desc.pRootSignature = guide_pass.root_signature;
    pso_desc.CS.pShaderBytecode = __fh6_guide_nr.data();
    pso_desc.CS.BytecodeLength = __fh6_guide_nr.size();
    const HRESULT pso_created = device->CreateComputePipelineState(
        &pso_desc, IID_PPV_ARGS(&guide_pass.pso));
    if (FAILED(pso_created) || guide_pass.pso == nullptr) {
      if (DiagGuidesEnabled()) {
        LogOnce("pipeline:pso",
                "CreateComputePipelineState failed hr=0x" + std::to_string(
                    static_cast<uint32_t>(pso_created)));
      }
      guide_pass.init_failed = true;
      return false;
    }
    if (DiagGuidesEnabled()) LogOnce("pipeline:ok", "guide compute pipeline created");
  }
  if (guide_pass.pso == nullptr || guide_pass.root_signature == nullptr) return false;

  if ((guide_pass.rtgi_copy_pso == nullptr || guide_pass.rtgi_copy_root_signature == nullptr
       || guide_pass.rtgi_writeback_root_signature == nullptr
       || guide_pass.rtgi_resolve_pso == nullptr || guide_pass.rtgi_upscale2x_pso == nullptr)
      && !guide_pass.rtgi_init_failed) {
    // Raw copy root signature: single-descriptor ranges at the game's RTGI table
    // offsets (param 0: t96 space0 +0, t6 space36 +9, t47 space36 +18;
    // param 1: t20 space36 +0, t37 space36 +17; param 2: b0 space36 +0),
    // plus root constant capacity (b0 space1) and root UAV g_raw (u0 space1).
    D3D12_DESCRIPTOR_RANGE copy_t0_ranges[3] = {};
    copy_t0_ranges[0].RangeType = D3D12_DESCRIPTOR_RANGE_TYPE_SRV;
    copy_t0_ranges[0].NumDescriptors = 1;
    copy_t0_ranges[0].BaseShaderRegister = 96;
    copy_t0_ranges[0].RegisterSpace = 0;
    copy_t0_ranges[0].OffsetInDescriptorsFromTableStart = 0;
    copy_t0_ranges[1].RangeType = D3D12_DESCRIPTOR_RANGE_TYPE_SRV;
    copy_t0_ranges[1].NumDescriptors = 1;
    copy_t0_ranges[1].BaseShaderRegister = 6;
    copy_t0_ranges[1].RegisterSpace = 36;
    copy_t0_ranges[1].OffsetInDescriptorsFromTableStart = 9;
    copy_t0_ranges[2].RangeType = D3D12_DESCRIPTOR_RANGE_TYPE_SRV;
    copy_t0_ranges[2].NumDescriptors = 1;
    copy_t0_ranges[2].BaseShaderRegister = 47;
    copy_t0_ranges[2].RegisterSpace = 36;
    copy_t0_ranges[2].OffsetInDescriptorsFromTableStart = 18;

    D3D12_DESCRIPTOR_RANGE copy_t1_ranges[2] = {};
    copy_t1_ranges[0].RangeType = D3D12_DESCRIPTOR_RANGE_TYPE_SRV;
    copy_t1_ranges[0].NumDescriptors = 1;
    copy_t1_ranges[0].BaseShaderRegister = 20;
    copy_t1_ranges[0].RegisterSpace = 36;
    copy_t1_ranges[0].OffsetInDescriptorsFromTableStart = 0;
    copy_t1_ranges[1].RangeType = D3D12_DESCRIPTOR_RANGE_TYPE_SRV;
    copy_t1_ranges[1].NumDescriptors = 1;
    copy_t1_ranges[1].BaseShaderRegister = 37;
    copy_t1_ranges[1].RegisterSpace = 36;
    copy_t1_ranges[1].OffsetInDescriptorsFromTableStart = 17;

    D3D12_DESCRIPTOR_RANGE copy_t2_range{};
    copy_t2_range.RangeType = D3D12_DESCRIPTOR_RANGE_TYPE_CBV;
    copy_t2_range.NumDescriptors = 1;
    copy_t2_range.BaseShaderRegister = 0;
    copy_t2_range.RegisterSpace = 36;
    copy_t2_range.OffsetInDescriptorsFromTableStart = 0;

    D3D12_ROOT_PARAMETER copy_params[5] = {};
    copy_params[0].ParameterType = D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE;
    copy_params[0].DescriptorTable.NumDescriptorRanges = 3;
    copy_params[0].DescriptorTable.pDescriptorRanges = copy_t0_ranges;
    copy_params[0].ShaderVisibility = D3D12_SHADER_VISIBILITY_ALL;
    copy_params[1].ParameterType = D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE;
    copy_params[1].DescriptorTable.NumDescriptorRanges = 2;
    copy_params[1].DescriptorTable.pDescriptorRanges = copy_t1_ranges;
    copy_params[1].ShaderVisibility = D3D12_SHADER_VISIBILITY_ALL;
    copy_params[2].ParameterType = D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE;
    copy_params[2].DescriptorTable.NumDescriptorRanges = 1;
    copy_params[2].DescriptorTable.pDescriptorRanges = &copy_t2_range;
    copy_params[2].ShaderVisibility = D3D12_SHADER_VISIBILITY_ALL;
    copy_params[3].ParameterType = D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS;
    copy_params[3].Constants.ShaderRegister = 0;
    copy_params[3].Constants.RegisterSpace = 1;
    copy_params[3].Constants.Num32BitValues = 1;
    copy_params[3].ShaderVisibility = D3D12_SHADER_VISIBILITY_ALL;
    copy_params[4].ParameterType = D3D12_ROOT_PARAMETER_TYPE_UAV;
    copy_params[4].Descriptor.ShaderRegister = 0;
    copy_params[4].Descriptor.RegisterSpace = 1;
    copy_params[4].ShaderVisibility = D3D12_SHADER_VISIBILITY_ALL;

    D3D12_ROOT_SIGNATURE_DESC copy_root_desc{};
    copy_root_desc.NumParameters = 5;
    copy_root_desc.pParameters = copy_params;
    copy_root_desc.Flags = D3D12_ROOT_SIGNATURE_FLAG_NONE;

    // Write-back root signature shared by High raw_resolve and Medium raw_upscale2x:
    // param 0: t0 space36 (+3), t1 space36 (+4);
    // param 1: t22 space36 (+2), t23 space36 (+3), t38 space36 (+18);
    // param 2: b0 space36 (+0); param 3: u0 space36 (+0);
    // param 4: root SRV g_raw (t0 space1).
    D3D12_DESCRIPTOR_RANGE wb_t0_ranges[2] = {};
    wb_t0_ranges[0].RangeType = D3D12_DESCRIPTOR_RANGE_TYPE_SRV;
    wb_t0_ranges[0].NumDescriptors = 1;
    wb_t0_ranges[0].BaseShaderRegister = 0;
    wb_t0_ranges[0].RegisterSpace = 36;
    wb_t0_ranges[0].OffsetInDescriptorsFromTableStart = 3;
    wb_t0_ranges[1].RangeType = D3D12_DESCRIPTOR_RANGE_TYPE_SRV;
    wb_t0_ranges[1].NumDescriptors = 1;
    wb_t0_ranges[1].BaseShaderRegister = 1;
    wb_t0_ranges[1].RegisterSpace = 36;
    wb_t0_ranges[1].OffsetInDescriptorsFromTableStart = 4;

    D3D12_DESCRIPTOR_RANGE wb_t1_ranges[3] = {};
    wb_t1_ranges[0].RangeType = D3D12_DESCRIPTOR_RANGE_TYPE_SRV;
    wb_t1_ranges[0].NumDescriptors = 1;
    wb_t1_ranges[0].BaseShaderRegister = 22;
    wb_t1_ranges[0].RegisterSpace = 36;
    wb_t1_ranges[0].OffsetInDescriptorsFromTableStart = 2;
    wb_t1_ranges[1].RangeType = D3D12_DESCRIPTOR_RANGE_TYPE_SRV;
    wb_t1_ranges[1].NumDescriptors = 1;
    wb_t1_ranges[1].BaseShaderRegister = 23;
    wb_t1_ranges[1].RegisterSpace = 36;
    wb_t1_ranges[1].OffsetInDescriptorsFromTableStart = 3;
    wb_t1_ranges[2].RangeType = D3D12_DESCRIPTOR_RANGE_TYPE_SRV;
    wb_t1_ranges[2].NumDescriptors = 1;
    wb_t1_ranges[2].BaseShaderRegister = 38;
    wb_t1_ranges[2].RegisterSpace = 36;
    wb_t1_ranges[2].OffsetInDescriptorsFromTableStart = 18;

    D3D12_DESCRIPTOR_RANGE wb_t3_range{};
    wb_t3_range.RangeType = D3D12_DESCRIPTOR_RANGE_TYPE_UAV;
    wb_t3_range.NumDescriptors = 1;
    wb_t3_range.BaseShaderRegister = 0;
    wb_t3_range.RegisterSpace = 36;
    wb_t3_range.OffsetInDescriptorsFromTableStart = 0;

    D3D12_ROOT_PARAMETER wb_params[5] = {};
    wb_params[0].ParameterType = D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE;
    wb_params[0].DescriptorTable.NumDescriptorRanges = 2;
    wb_params[0].DescriptorTable.pDescriptorRanges = wb_t0_ranges;
    wb_params[0].ShaderVisibility = D3D12_SHADER_VISIBILITY_ALL;
    wb_params[1].ParameterType = D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE;
    wb_params[1].DescriptorTable.NumDescriptorRanges = 3;
    wb_params[1].DescriptorTable.pDescriptorRanges = wb_t1_ranges;
    wb_params[1].ShaderVisibility = D3D12_SHADER_VISIBILITY_ALL;
    wb_params[2].ParameterType = D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE;
    wb_params[2].DescriptorTable.NumDescriptorRanges = 1;
    wb_params[2].DescriptorTable.pDescriptorRanges = &copy_t2_range;
    wb_params[2].ShaderVisibility = D3D12_SHADER_VISIBILITY_ALL;
    wb_params[3].ParameterType = D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE;
    wb_params[3].DescriptorTable.NumDescriptorRanges = 1;
    wb_params[3].DescriptorTable.pDescriptorRanges = &wb_t3_range;
    wb_params[3].ShaderVisibility = D3D12_SHADER_VISIBILITY_ALL;
    wb_params[4].ParameterType = D3D12_ROOT_PARAMETER_TYPE_SRV;
    wb_params[4].Descriptor.ShaderRegister = 0;
    wb_params[4].Descriptor.RegisterSpace = 1;
    wb_params[4].ShaderVisibility = D3D12_SHADER_VISIBILITY_ALL;

    D3D12_ROOT_SIGNATURE_DESC wb_root_desc{};
    wb_root_desc.NumParameters = 5;
    wb_root_desc.pParameters = wb_params;
    wb_root_desc.Flags = D3D12_ROOT_SIGNATURE_FLAG_NONE;

    const auto create_root_sig = [&](const D3D12_ROOT_SIGNATURE_DESC& desc,
                                     ID3D12RootSignature** out_sig,
                                     const char* tag) {
      ID3DBlob* sig = nullptr;
      ID3DBlob* err = nullptr;
      const HRESULT ser_hr =
          D3D12SerializeRootSignature(&desc, D3D_ROOT_SIGNATURE_VERSION_1, &sig, &err);
      if (err != nullptr) err->Release();
      if (FAILED(ser_hr) || sig == nullptr) {
        if (DiagGuidesEnabled()) {
          LogOnce(std::string("pipeline:") + tag + "_serialize",
                  std::string(tag) + " D3D12SerializeRootSignature failed hr=0x"
                      + std::to_string(static_cast<uint32_t>(ser_hr)));
        }
        return false;
      }
      const HRESULT create_hr = device->CreateRootSignature(
          0, sig->GetBufferPointer(), sig->GetBufferSize(), IID_PPV_ARGS(out_sig));
      sig->Release();
      if (FAILED(create_hr) || *out_sig == nullptr) {
        if (DiagGuidesEnabled()) {
          LogOnce(std::string("pipeline:") + tag + "_rootsig",
                  std::string(tag) + " CreateRootSignature failed hr=0x"
                      + std::to_string(static_cast<uint32_t>(create_hr)));
        }
        *out_sig = nullptr;
        return false;
      }
      return true;
    };
    const auto create_pso = [&](ID3D12RootSignature* root_sig,
                                const void* bytecode, size_t size,
                                ID3D12PipelineState** out_pso,
                                const char* tag) {
      D3D12_COMPUTE_PIPELINE_STATE_DESC desc{};
      desc.pRootSignature = root_sig;
      desc.CS.pShaderBytecode = bytecode;
      desc.CS.BytecodeLength = size;
      const HRESULT pso_hr = device->CreateComputePipelineState(&desc, IID_PPV_ARGS(out_pso));
      if (FAILED(pso_hr) || *out_pso == nullptr) {
        if (DiagGuidesEnabled()) {
          LogOnce(std::string("pipeline:") + tag + "_pso",
                  std::string(tag) + " CreateComputePipelineState failed hr=0x"
                      + std::to_string(static_cast<uint32_t>(pso_hr)));
        }
        *out_pso = nullptr;
        return false;
      }
      return true;
    };

    const bool ok =
        create_root_sig(copy_root_desc, &guide_pass.rtgi_copy_root_signature, "rtgi_copy")
        && create_pso(guide_pass.rtgi_copy_root_signature, __fh6_rtgi_raw_copy.data(),
                      __fh6_rtgi_raw_copy.size(), &guide_pass.rtgi_copy_pso, "rtgi_copy")
        && create_root_sig(wb_root_desc, &guide_pass.rtgi_writeback_root_signature, "rtgi_wb")
        && create_pso(guide_pass.rtgi_writeback_root_signature, __fh6_rtgi_raw_resolve.data(),
                      __fh6_rtgi_raw_resolve.size(), &guide_pass.rtgi_resolve_pso, "rtgi_resolve")
        && create_pso(guide_pass.rtgi_writeback_root_signature, __fh6_rtgi_raw_upscale2x.data(),
                      __fh6_rtgi_raw_upscale2x.size(), &guide_pass.rtgi_upscale2x_pso,
                      "rtgi_upscale2x");
    if (!ok) {
      if (guide_pass.rtgi_upscale2x_pso != nullptr) {
        guide_pass.rtgi_upscale2x_pso->Release();
        guide_pass.rtgi_upscale2x_pso = nullptr;
      }
      if (guide_pass.rtgi_resolve_pso != nullptr) {
        guide_pass.rtgi_resolve_pso->Release();
        guide_pass.rtgi_resolve_pso = nullptr;
      }
      if (guide_pass.rtgi_writeback_root_signature != nullptr) {
        guide_pass.rtgi_writeback_root_signature->Release();
        guide_pass.rtgi_writeback_root_signature = nullptr;
      }
      if (guide_pass.rtgi_copy_pso != nullptr) {
        guide_pass.rtgi_copy_pso->Release();
        guide_pass.rtgi_copy_pso = nullptr;
      }
      if (guide_pass.rtgi_copy_root_signature != nullptr) {
        guide_pass.rtgi_copy_root_signature->Release();
        guide_pass.rtgi_copy_root_signature = nullptr;
      }
      guide_pass.rtgi_init_failed = true;
    } else if (DiagGuidesEnabled()) {
      LogOnce("pipeline:rtgi_ok", "raw RTGI copy and write-back compute pipelines created");
    }
  }
  return true;
}

struct ReadyGuides {
  bool real = false;
  void* normal_roughness = nullptr;
  void* albedo = nullptr;
  uint32_t albedo_format = 0;
  void* specular = nullptr;
  uint32_t specular_format = 0;
};

inline D3D12_RESOURCE_BARRIER TransitionBarrier(
    ID3D12Resource* resource, D3D12_RESOURCE_STATES before,
    D3D12_RESOURCE_STATES after) {
  D3D12_RESOURCE_BARRIER barrier{};
  barrier.Type = D3D12_RESOURCE_BARRIER_TYPE_TRANSITION;
  barrier.Transition.pResource = resource;
  barrier.Transition.Subresource = D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES;
  barrier.Transition.StateBefore = before;
  barrier.Transition.StateAfter = after;
  return barrier;
}

// Called from the evaluate hook before the guide tags are built. Dispatches
// the guide pass on the game's command list and returns the live guide
// resources, or a not-ready result so placeholders stay in charge. `depth` is
// the game's depth tag resource (nullptr when tag capture has not happened) and
// `depth_state` is the state the game tagged it with.
inline ReadyGuides PrepareEvaluate(
    ID3D12Device* device, ID3D12GraphicsCommandList* cmd_list, uint32_t width,
    uint32_t height, const float world_to_view_rows[3][4],
    const float view_ray_scale[2], ID3D12Resource* depth, uint32_t depth_state) {
  ReadyGuides ready{};
  const bool diag = DiagGuidesEnabled();
  // Marked before the lock so the init_resource events fired by the resource
  // creation below cannot re-enter OnInitResource and relock capture_mutex.
  const GuidePassScope guide_pass_scope;
  // Serialise against the capture callback: it mutates the captured targets and
  // this reads them to build descriptors and dispatch work.
  const std::lock_guard capture_lock(capture_mutex);
  if (!enabled.load()) {
    if (diag) LogOnce("prepare:disabled", "evaluate reached but guides are disabled");
    return ready;
  }
  if (device == nullptr || cmd_list == nullptr) {
    if (diag) LogOnce("prepare:null", "evaluate reached with a null device or command list");
    return ready;
  }
  if (width == 0 || height == 0) {
    if (diag) LogOnce("prepare:dims", "evaluate reached with zero input extent");
    return ready;
  }

  const uint64_t current_evaluate = evaluate_count.fetch_add(1, std::memory_order_relaxed) + 1u;
  std::erase_if(guide_pass.retired_resources, [current_evaluate](const GuidePass::RetiredResource& entry) {
    if (current_evaluate >= entry.retired_evaluate
        && (current_evaluate - entry.retired_evaluate) >= kRetireAfterEvaluates) {
      if (entry.resource != nullptr) entry.resource->Release();
      return true;
    }
    return false;
  });

  const uint64_t albedo = captured_albedo.handle;
  const uint64_t material = captured_material.handle;
  const uint64_t normal = captured_normal.handle;
  if (normal == 0 || albedo == 0) {
    if (diag) {
      LogOnce("prepare:nocapture",
              "G-buffer targets not captured yet (albedo=0x" + std::to_string(albedo)
                  + " normal=0x" + std::to_string(normal) + ")");
    }
    return ready;  // G-buffer targets not captured yet
  }

  if (!EnsureGuideTextures(device, width, height, current_evaluate)) {
    if (diag) LogOnce("prepare:textures", "guide texture creation failed");
    return ready;
  }
  if (!EnsureGuidePipeline(device)) {
    if (diag) LogOnce("prepare:pipeline", "guide pipeline creation failed");
    return ready;
  }

  auto* gbuffer_albedo = reinterpret_cast<ID3D12Resource*>(albedo);
  auto* gbuffer_material = reinterpret_cast<ID3D12Resource*>(material);
  auto* gbuffer_normal = reinterpret_cast<ID3D12Resource*>(normal);
  ID3D12Resource* gbuffer_f0 = captured_f0.ref;
  ID3D12Resource* gbuffer_occlusion = captured_occlusion.ref;
  ID3D12Resource* material_info = captured_material_info.ref;
  const uint64_t material_info_size = captured_material_info.size;
  ID3D12Resource* material_data = captured_material_data.ref;
  const uint64_t material_data_size = captured_material_data.size;

  // The stencil plane carries the game's per-pixel material class flag that the
  // composite uses to keep clear-coat/car-paint on its dedicated branch.
  // Streamline leaves `state` at UINT_MAX when the game tagged none, and that
  // cannot be a barrier state, so that case binds a null stencil.
  ID3D12Resource* stencil_resource = nullptr;
  if (depth != nullptr && depth_state != UINT32_MAX) {
    const D3D12_RESOURCE_DESC depth_desc = depth->GetDesc();
    const bool stencil_format = depth_desc.Format == DXGI_FORMAT_R32G8X24_TYPELESS
                                || depth_desc.Format == DXGI_FORMAT_D32_FLOAT_S8X24_UINT;
    if (stencil_format && depth_desc.Width == captured_albedo.width
        && depth_desc.Height == captured_albedo.height) {
      stencil_resource = depth;
    }
  }

  // Flag bits (matched in fh6_guide_nr.cs_6_6.hlsl):
  //   bit0 = game-accurate reflection weight from the material tables
  //   bit1 = stencil holds the game's material class flag
  uint32_t flags = 0u;
  if (material != 0 && gbuffer_f0 != nullptr && gbuffer_occlusion != nullptr
      && material_info != nullptr && material_data != nullptr) {
    flags |= 1u;
  }
  if (stencil_resource != nullptr) {
    flags |= 2u;
  }
  if (diag) {
    std::string missing;
    const auto note_missing = [&](const char* name, bool present) {
      if (present) return;
      if (!missing.empty()) missing += ", ";
      missing += name;
    };
    note_missing("material bits", material != 0);
    note_missing("F0 word", gbuffer_f0 != nullptr);
    note_missing("occlusion word", gbuffer_occlusion != nullptr);
    note_missing("material info", material_info != nullptr);
    note_missing("material data", material_data != nullptr);
    note_missing("stencil", stencil_resource != nullptr);
    if (!missing.empty()) {
      LogOnce("prepare:missing", "game-accurate specular inputs missing: " + missing);
    }
  }

  const D3D12_RESOURCE_STATES srv_state = static_cast<D3D12_RESOURCE_STATES>(
      D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE
      | D3D12_RESOURCE_STATE_PIXEL_SHADER_RESOURCE);

  // The tagged depth state is used as is when it already allows a non-pixel SRV
  // read; otherwise the depth resource is transitioned for the dispatch and put
  // back to the tagged state afterwards.
  D3D12_RESOURCE_STATES tagged_depth_state = D3D12_RESOURCE_STATE_COMMON;
  bool restore_depth_state = false;
  D3D12_RESOURCE_STATES depth_srv_state = D3D12_RESOURCE_STATE_COMMON;
  if (stencil_resource != nullptr) {
    tagged_depth_state = static_cast<D3D12_RESOURCE_STATES>(depth_state);
    depth_srv_state = tagged_depth_state;
    if ((tagged_depth_state & D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE) == 0) {
      restore_depth_state = true;
      depth_srv_state = static_cast<D3D12_RESOURCE_STATES>(
          D3D12_RESOURCE_STATE_DEPTH_READ
          | D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE);
    }
  }

  D3D12_RESOURCE_BARRIER barriers[4] = {};
  uint32_t barrier_count = 0;
  if (guide_pass.normal_roughness_state != D3D12_RESOURCE_STATE_UNORDERED_ACCESS) {
    barriers[barrier_count++] = TransitionBarrier(
        guide_pass.normal_roughness, guide_pass.normal_roughness_state,
        D3D12_RESOURCE_STATE_UNORDERED_ACCESS);
  }
  if (guide_pass.specular_state != D3D12_RESOURCE_STATE_UNORDERED_ACCESS) {
    barriers[barrier_count++] = TransitionBarrier(
        guide_pass.specular, guide_pass.specular_state,
        D3D12_RESOURCE_STATE_UNORDERED_ACCESS);
  }
  if (guide_pass.albedo_linear_state != D3D12_RESOURCE_STATE_UNORDERED_ACCESS) {
    barriers[barrier_count++] = TransitionBarrier(
        guide_pass.albedo_linear, guide_pass.albedo_linear_state,
        D3D12_RESOURCE_STATE_UNORDERED_ACCESS);
  }
  if (restore_depth_state) {
    barriers[barrier_count++] =
        TransitionBarrier(stencil_resource, tagged_depth_state, depth_srv_state);
  }
  cmd_list->ResourceBarrier(barrier_count, barriers);

  // Descriptor slots 0..10: (normal, material, albedo, F0, occlusion, stencil,
  // material info, material data) then (NR, spec, albedo_linear). Rewritten
  // every evaluate from the live captured handles; captured resources are kept
  // referenced by StoreCapture, so these stay valid. Every source slot is
  // always written, so a missing input binds a null descriptor of the shape the
  // shader declares instead of a stale descriptor from an earlier frame. The
  // output UAVs are always bound.
  {
    const D3D12_CPU_DESCRIPTOR_HANDLE heap_base =
        guide_pass.heap->GetCPUDescriptorHandleForHeapStart();
    const auto slot = [&](uint32_t index) {
      D3D12_CPU_DESCRIPTOR_HANDLE handle = heap_base;
      handle.ptr += static_cast<SIZE_T>(guide_pass.heap_increment) * index;
      return handle;
    };

    D3D12_SHADER_RESOURCE_VIEW_DESC texture_srv{};
    texture_srv.ViewDimension = D3D12_SRV_DIMENSION_TEXTURE2D;
    texture_srv.Shader4ComponentMapping = D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING;
    texture_srv.Texture2D.MipLevels = 1;

    device->CreateShaderResourceView(gbuffer_normal, nullptr, slot(0));
    if (material != 0) {
      device->CreateShaderResourceView(gbuffer_material, nullptr, slot(1));
    } else {
      texture_srv.Format = DXGI_FORMAT_R8G8B8A8_UINT;
      device->CreateShaderResourceView(nullptr, &texture_srv, slot(1));
    }
    device->CreateShaderResourceView(gbuffer_albedo, nullptr, slot(2));

    texture_srv.Format = DXGI_FORMAT_R32_UINT;
    if (gbuffer_f0 != nullptr) {
      device->CreateShaderResourceView(gbuffer_f0, nullptr, slot(3));
    } else {
      device->CreateShaderResourceView(nullptr, &texture_srv, slot(3));
    }
    if (gbuffer_occlusion != nullptr) {
      device->CreateShaderResourceView(gbuffer_occlusion, nullptr, slot(4));
    } else {
      device->CreateShaderResourceView(nullptr, &texture_srv, slot(4));
    }

    // The stencil plane of a D32_FLOAT_S8X24 depth target is a typeless-X32 SRV
    // with PlaneSlice 1; the shader reads the stencil byte from .y.
    texture_srv.Format = DXGI_FORMAT_X32_TYPELESS_G8X24_UINT;
    texture_srv.Texture2D.PlaneSlice = 1;
    if (stencil_resource != nullptr) {
      device->CreateShaderResourceView(stencil_resource, &texture_srv, slot(5));
    } else {
      device->CreateShaderResourceView(nullptr, &texture_srv, slot(5));
    }

    D3D12_SHADER_RESOURCE_VIEW_DESC buffer_srv{};
    buffer_srv.ViewDimension = D3D12_SRV_DIMENSION_BUFFER;
    buffer_srv.Shader4ComponentMapping = D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING;
    buffer_srv.Format = DXGI_FORMAT_R32_TYPELESS;
    buffer_srv.Buffer.Flags = D3D12_BUFFER_SRV_FLAG_RAW;
    if (material_info != nullptr) {
      buffer_srv.Buffer.NumElements = static_cast<UINT>(material_info_size / 4);
      device->CreateShaderResourceView(material_info, &buffer_srv, slot(6));
    } else {
      buffer_srv.Buffer.NumElements = 1;
      device->CreateShaderResourceView(nullptr, &buffer_srv, slot(6));
    }
    if (material_data != nullptr) {
      buffer_srv.Buffer.NumElements = static_cast<UINT>(material_data_size / 4);
      device->CreateShaderResourceView(material_data, &buffer_srv, slot(7));
    } else {
      buffer_srv.Buffer.NumElements = 1;
      device->CreateShaderResourceView(nullptr, &buffer_srv, slot(7));
    }

    D3D12_UNORDERED_ACCESS_VIEW_DESC nr_uav{};
    nr_uav.Format = DXGI_FORMAT_R16G16B16A16_FLOAT;
    nr_uav.ViewDimension = D3D12_UAV_DIMENSION_TEXTURE2D;
    device->CreateUnorderedAccessView(guide_pass.normal_roughness, nullptr, &nr_uav, slot(8));
    D3D12_UNORDERED_ACCESS_VIEW_DESC spec_uav{};
    spec_uav.Format = DXGI_FORMAT_R8G8B8A8_UNORM;
    spec_uav.ViewDimension = D3D12_UAV_DIMENSION_TEXTURE2D;
    device->CreateUnorderedAccessView(guide_pass.specular, nullptr, &spec_uav, slot(9));
    D3D12_UNORDERED_ACCESS_VIEW_DESC alb_uav{};
    alb_uav.Format = DXGI_FORMAT_R16G16B16A16_FLOAT;
    alb_uav.ViewDimension = D3D12_UAV_DIMENSION_TEXTURE2D;
    device->CreateUnorderedAccessView(guide_pass.albedo_linear, nullptr, &alb_uav, slot(10));
  }

  cmd_list->SetComputeRootSignature(guide_pass.root_signature);
  cmd_list->SetPipelineState(guide_pass.pso);
  const uint32_t params[4] = {
      width, height, flags, 0u,  // p.w unused
  };
  cmd_list->SetComputeRoot32BitConstants(0, 4, params, 0);
  cmd_list->SetComputeRoot32BitConstants(0, 12, world_to_view_rows, 4);
  const float ray_scale[4] = {
      view_ray_scale[0], view_ray_scale[1], 0.f, 0.f};
  cmd_list->SetComputeRoot32BitConstants(0, 4, ray_scale, 16);
  ID3D12DescriptorHeap* heaps[1] = {guide_pass.heap};
  cmd_list->SetDescriptorHeaps(1, heaps);
  D3D12_GPU_DESCRIPTOR_HANDLE table =
      guide_pass.heap->GetGPUDescriptorHandleForHeapStart();
  cmd_list->SetComputeRootDescriptorTable(1, table);
  if (diag) {
    LogOnce("prepare:dispatch",
            "dispatching guide pass " + std::to_string((width + 7u) / 8u) + "x"
                + std::to_string((height + 7u) / 8u) + " groups, output "
                + std::to_string(width) + "x" + std::to_string(height));
  }
  cmd_list->Dispatch((width + 7u) / 8u, (height + 7u) / 8u, 1u);

  D3D12_RESOURCE_BARRIER after[7] = {};
  uint32_t after_count = 0;
  after[after_count].Type = D3D12_RESOURCE_BARRIER_TYPE_UAV;
  after[after_count++].UAV.pResource = guide_pass.normal_roughness;
  after[after_count].Type = D3D12_RESOURCE_BARRIER_TYPE_UAV;
  after[after_count++].UAV.pResource = guide_pass.specular;
  after[after_count].Type = D3D12_RESOURCE_BARRIER_TYPE_UAV;
  after[after_count++].UAV.pResource = guide_pass.albedo_linear;
  after[after_count++] = TransitionBarrier(
      guide_pass.normal_roughness, D3D12_RESOURCE_STATE_UNORDERED_ACCESS, srv_state);
  after[after_count++] = TransitionBarrier(
      guide_pass.specular, D3D12_RESOURCE_STATE_UNORDERED_ACCESS, srv_state);
  after[after_count++] = TransitionBarrier(
      guide_pass.albedo_linear, D3D12_RESOURCE_STATE_UNORDERED_ACCESS, srv_state);
  if (restore_depth_state) {
    after[after_count++] =
        TransitionBarrier(stencil_resource, depth_srv_state, tagged_depth_state);
  }
  cmd_list->ResourceBarrier(after_count, after);
  guide_pass.normal_roughness_state = srv_state;
  guide_pass.specular_state = srv_state;
  guide_pass.albedo_linear_state = srv_state;

  ready.real = true;
  ready.normal_roughness = guide_pass.normal_roughness;
  ready.albedo = guide_pass.albedo_linear;
  ready.albedo_format = static_cast<uint32_t>(DXGI_FORMAT_R16G16B16A16_FLOAT);
  ready.specular = guide_pass.specular;
  ready.specular_format = static_cast<uint32_t>(DXGI_FORMAT_R8G8B8A8_UNORM);
  if (diag) LogOnce("prepare:real", "real guide pass recorded for this frame");
  return ready;
}

inline void OnResetCommandList(reshade::api::command_list* cmd_list) {
  if (cmd_list == nullptr) return;
  const std::lock_guard lock(pending_rtgi_mutex);
  pending_rtgi_copies.erase(cmd_list);
}

// Copies raw RTGI before the game's temporal filter overwrites t20, and writes
// it back on non-mirror pixels after the game's Resolve (High) or Upscale2x
// (Medium) dispatch. Uses the game's own bound descriptor tables without
// changing descriptor heaps.
inline bool OnDispatch(reshade::api::command_list* cmd_list,
                       uint32_t group_count_x,
                       uint32_t group_count_y,
                       uint32_t group_count_z) {
  if (!raw_rtgi_enabled.load(std::memory_order_relaxed)) {
    return false;
  }
  const uint32_t shader_hash = renodx::utils::state::GetCurrentShaderHash(
      cmd_list, reshade::api::pipeline_stage::compute_shader);
  if (shader_hash == 0u) return false;
  bool found_role = false;
  rtgi_patcher::Role role = rtgi_patcher::Role::SPATIAL_FILTER_DISK;
  rtgi_patcher::shader_roles.if_contains(shader_hash, [&](const auto& entry) {
    found_role = true;
    role = entry.second;
  });
  if (!found_role) return false;

  const bool is_copy =
      (role == rtgi_patcher::Role::TEMPORAL_FILTER_HIGH
       || role == rtgi_patcher::Role::TEMPORAL_FILTER_MEDIUM);
  const bool is_writeback =
      (role == rtgi_patcher::Role::RESOLVE_HIGH
       || role == rtgi_patcher::Role::UPSCALE_2X_MEDIUM);
  if (!is_copy && !is_writeback) return false;

  const bool is_high =
      (role == rtgi_patcher::Role::TEMPORAL_FILTER_HIGH
       || role == rtgi_patcher::Role::RESOLVE_HIGH);

  PendingRawRtgiCopy pending{};
  if (is_writeback) {
    const std::lock_guard lock(pending_rtgi_mutex);
    const auto it = pending_rtgi_copies.find(cmd_list);
    if (it == pending_rtgi_copies.end()) return false;
    pending = it->second;
    pending_rtgi_copies.erase(it);
  }

  ID3D12Resource* buffer = nullptr;
  uint32_t capacity = 0;
  ID3D12RootSignature* root_sig = nullptr;
  ID3D12PipelineState* pso = nullptr;
  {
    const std::lock_guard lock(capture_mutex);
    buffer = guide_pass.raw_rtgi_buffer;
    if (buffer != nullptr) buffer->AddRef();
    capacity = guide_pass.raw_rtgi_capacity;
    if (is_copy) {
      root_sig = guide_pass.rtgi_copy_root_signature;
      pso = guide_pass.rtgi_copy_pso;
    } else {
      root_sig = guide_pass.rtgi_writeback_root_signature;
      pso = is_high ? guide_pass.rtgi_resolve_pso : guide_pass.rtgi_upscale2x_pso;
    }
  }
  if (buffer == nullptr || capacity == 0 || root_sig == nullptr || pso == nullptr) {
    if (buffer != nullptr) buffer->Release();
    LogOnce(is_copy ? "rtgi:copy:no_pass" : "rtgi:wb:no_pass",
            std::string("raw RTGI ") + (is_copy ? "copy" : "write-back")
                + " skipped: buffer or pipeline not ready");
    return false;
  }

  if (is_writeback && (pending.buffer != buffer || pending.is_high != is_high)) {
    buffer->Release();
    LogOnce("rtgi:wb:mismatch",
            "raw RTGI write-back skipped: pending copy buffer or tier mismatch");
    return false;
  }

  const auto tables = renodx::utils::state::CopyBoundDescriptorTables(
      cmd_list, renodx::utils::state::PipelineBindPoint::COMPUTE);
  if (!tables.has_value() || !tables->known || tables->layout.handle == 0u) {
    buffer->Release();
    LogOnce(is_copy ? "rtgi:copy:no_layout" : "rtgi:wb:no_layout",
            std::string("raw RTGI ") + (is_copy ? "copy" : "write-back")
                + " skipped: compute root signature or tables unknown");
    return false;
  }
  if (is_writeback && pending.root_signature != tables->layout.handle) {
    buffer->Release();
    LogOnce("rtgi:wb:rootsig_mismatch",
            "raw RTGI write-back skipped: root signature differs from copy");
    return false;
  }
  std::array<D3D12_GPU_DESCRIPTOR_HANDLE, 6> game_tables{};
  for (uint32_t i = 0; i < 4; ++i) {
    if (!tables->tables.has(i) || tables->tables.get(i).handle == 0u) {
      buffer->Release();
      LogOnce((is_copy ? "rtgi:copy:table:" : "rtgi:wb:table:") + std::to_string(i),
              std::string("raw RTGI ") + (is_copy ? "copy" : "write-back")
                  + " skipped: compute descriptor table " + std::to_string(i)
                  + " missing or zero");
      return false;
    }
    game_tables[i].ptr = static_cast<UINT64>(tables->tables.get(i).handle);
  }
  for (uint32_t i = 4; i < 6; ++i) {
    if (tables->tables.has(i) && tables->tables.get(i).handle != 0u) {
      game_tables[i].ptr = static_cast<UINT64>(tables->tables.get(i).handle);
    }
  }
  const auto bound_pso = renodx::utils::state::GetBoundShaderPipeline(
      cmd_list, reshade::api::pipeline_stage::compute_shader);
  if (bound_pso.handle == 0u) {
    buffer->Release();
    LogOnce(is_copy ? "rtgi:copy:no_pso" : "rtgi:wb:no_pso",
            std::string("raw RTGI ") + (is_copy ? "copy" : "write-back")
                + " skipped: bound compute pipeline unknown");
    return false;
  }

  auto* native_cmd =
      reinterpret_cast<ID3D12GraphicsCommandList*>(cmd_list->get_native());
  if (is_copy) {
    // Buffer starts in COMMON (decays between submits) and promotes implicitly
    // on UAV write, or is back in UAV after the previous write-back.
    native_cmd->SetComputeRootSignature(root_sig);
    native_cmd->SetPipelineState(pso);
    native_cmd->SetComputeRootDescriptorTable(0, game_tables[0]);
    native_cmd->SetComputeRootDescriptorTable(1, game_tables[1]);
    native_cmd->SetComputeRootDescriptorTable(2, game_tables[2]);
    native_cmd->SetComputeRoot32BitConstants(3, 1, &capacity, 0);
    native_cmd->SetComputeRootUnorderedAccessView(4, buffer->GetGPUVirtualAddress());
    native_cmd->Dispatch(group_count_x, group_count_y, group_count_z);

    const D3D12_RESOURCE_BARRIER barrier = TransitionBarrier(
        buffer, D3D12_RESOURCE_STATE_UNORDERED_ACCESS,
        D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE);
    native_cmd->ResourceBarrier(1, &barrier);

    native_cmd->SetComputeRootSignature(
        reinterpret_cast<ID3D12RootSignature*>(tables->layout.handle));
    for (uint32_t i = 0; i < 6; ++i) {
      if (game_tables[i].ptr != 0u) {
        native_cmd->SetComputeRootDescriptorTable(i, game_tables[i]);
      }
    }
    native_cmd->SetPipelineState(
        reinterpret_cast<ID3D12PipelineState*>(bound_pso.handle));

    {
      const std::lock_guard lock(pending_rtgi_mutex);
      pending_rtgi_copies[cmd_list] = {
          .root_signature = tables->layout.handle,
          .buffer = buffer,
          .is_high = is_high,
      };
    }
    LogOnce(is_high ? "rtgi:copy:high" : "rtgi:copy:medium",
            std::string("raw RTGI copy recorded (") + (is_high ? "High" : "Medium") + ")");
    buffer->Release();
    return false;
  }

  // Write-back: run the game's own pass first with its state still bound.
  native_cmd->Dispatch(group_count_x, group_count_y, group_count_z);

  D3D12_RESOURCE_BARRIER uav_barrier{};
  uav_barrier.Type = D3D12_RESOURCE_BARRIER_TYPE_UAV;
  uav_barrier.UAV.pResource = nullptr;
  native_cmd->ResourceBarrier(1, &uav_barrier);

  native_cmd->SetComputeRootSignature(root_sig);
  native_cmd->SetPipelineState(pso);
  native_cmd->SetComputeRootDescriptorTable(0, game_tables[0]);
  native_cmd->SetComputeRootDescriptorTable(1, game_tables[1]);
  native_cmd->SetComputeRootDescriptorTable(2, game_tables[2]);
  native_cmd->SetComputeRootDescriptorTable(3, game_tables[3]);
  native_cmd->SetComputeRootShaderResourceView(4, buffer->GetGPUVirtualAddress());
  native_cmd->Dispatch(group_count_x, group_count_y, group_count_z);

  const D3D12_RESOURCE_BARRIER barrier = TransitionBarrier(
      buffer, D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE,
      D3D12_RESOURCE_STATE_UNORDERED_ACCESS);
  native_cmd->ResourceBarrier(1, &barrier);

  native_cmd->SetComputeRootSignature(
      reinterpret_cast<ID3D12RootSignature*>(tables->layout.handle));
  for (uint32_t i = 0; i < 6; ++i) {
    if (game_tables[i].ptr != 0u) {
      native_cmd->SetComputeRootDescriptorTable(i, game_tables[i]);
    }
  }
  native_cmd->SetPipelineState(
      reinterpret_cast<ID3D12PipelineState*>(bound_pso.handle));

  LogOnce(is_high ? "rtgi:wb:high" : "rtgi:wb:medium",
          std::string("raw RTGI write-back recorded (") + (is_high ? "High" : "Medium") + ")");
  buffer->Release();
  return true;
}

inline void Use(DWORD fdw_reason) {
  renodx::utils::shader::Use(fdw_reason);
  switch (fdw_reason) {
    case DLL_PROCESS_ATTACH:
      reshade::register_event<reshade::addon_event::init_resource>(OnInitResource);
      reshade::register_event<reshade::addon_event::bind_render_targets_and_depth_stencil>(
          OnBindRenderTargetsAndDepthStencil);
      reshade::register_event<reshade::addon_event::begin_render_pass>(OnBeginRenderPass);
      reshade::register_event<reshade::addon_event::dispatch>(OnDispatch);
      reshade::register_event<reshade::addon_event::reset_command_list>(OnResetCommandList);
      break;
    case DLL_PROCESS_DETACH:
      reshade::unregister_event<reshade::addon_event::reset_command_list>(OnResetCommandList);
      reshade::unregister_event<reshade::addon_event::dispatch>(OnDispatch);
      reshade::unregister_event<reshade::addon_event::init_resource>(OnInitResource);
      reshade::unregister_event<reshade::addon_event::bind_render_targets_and_depth_stencil>(
          OnBindRenderTargetsAndDepthStencil);
      reshade::unregister_event<reshade::addon_event::begin_render_pass>(OnBeginRenderPass);
      {
        const std::lock_guard lock(pending_rtgi_mutex);
        pending_rtgi_copies.clear();
      }
      {
        const std::lock_guard lock(capture_mutex);
        ClearCapture(captured_albedo);
        ClearCapture(captured_material);
        ClearCapture(captured_normal);
        ClearCapture(captured_f0);
        ClearCapture(captured_occlusion);
        ClearBufferCapture(captured_material_info);
        ClearBufferCapture(captured_material_data);
        ClearBufferCapture(pending_material_info);
        previous_resource_size = 0;
      }
      break;
  }
}

}  // namespace guides
