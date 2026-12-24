/*
 * Copyright (C) 2026 Carlos Lopez
 * SPDX-License-Identifier: MIT
 */

#define ImTextureID ImU64

#include <algorithm>
#include <array>
#include <atomic>
#include <charconv>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <exception>
#include <format>
#include <memory>
#include <mutex>
#include <optional>
#include <shared_mutex>
#include <span>
#include <sstream>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

#include <d3d9.h>
#include <d3d10_1.h>
#include <d3d11.h>
#include <d3d12.h>
#include <wrl/client.h>
#include <deps/imgui/imgui.h>
#include <gtl/phmap.hpp>
#include <include/reshade.hpp>

#include <embed/shaders.h>

#include "automatic_detection.hpp"
#include "utils/reflection.hpp"

#include "../../mods/swapchain.hpp"  // IWYU pragma: keep
#include "../../utils/command_action.hpp"
#include "../../utils/data.hpp"
#include "../../utils/descriptor.hpp"
#include "../../utils/device_proxy.hpp"
#include "../../utils/device_upgrade.hpp"
#include "../../utils/pipeline_layout.hpp"
#include "../../utils/resource.hpp"
#include "../../utils/settings.hpp"
#include "../../utils/shader.hpp"
#include "../../utils/shader_compiler_directx.hpp"
#include "../../utils/state.hpp"
#include "../../utils/swapchain.hpp"

namespace {

using Setting = renodx::utils::settings::Setting;
using SettingValueType = renodx::utils::settings::SettingValueType;
namespace automatic_detection = renodx::addons::upgrade::automatic_detection;

constexpr float UPGRADE_TYPE_OUTPUT_SIZE = 1.f;
constexpr float UPGRADE_TYPE_OUTPUT_RATIO = 2.f;
constexpr float UPGRADE_TYPE_ANY_SIZE = 3.f;
constexpr uint32_t MAX_SIMULTANEOUS_RENDER_TARGETS = 8u;
constexpr float AUTOMATIC_SOURCE_SIZE_TOLERANCE = 0.01f;

constexpr std::array UPGRADE_TARGETS = {
    std::pair{"R8G8B8A8_TYPELESS", reshade::api::format::r8g8b8a8_typeless},
    std::pair{"B8G8R8A8_TYPELESS", reshade::api::format::b8g8r8a8_typeless},
    std::pair{"R8G8B8A8_UNORM", reshade::api::format::r8g8b8a8_unorm},
    std::pair{"B8G8R8A8_UNORM", reshade::api::format::b8g8r8a8_unorm},
    std::pair{"R8G8B8A8_SNORM", reshade::api::format::r8g8b8a8_snorm},
    std::pair{"R8G8B8A8_UNORM_SRGB", reshade::api::format::r8g8b8a8_unorm_srgb},
    std::pair{"B8G8R8A8_UNORM_SRGB", reshade::api::format::b8g8r8a8_unorm_srgb},
    std::pair{"R10G10B10A2_TYPELESS", reshade::api::format::r10g10b10a2_typeless},
    std::pair{"R10G10B10A2_UNORM", reshade::api::format::r10g10b10a2_unorm},
    std::pair{"B10G10R10A2_UNORM", reshade::api::format::b10g10r10a2_unorm},
    std::pair{"R11G11B10_FLOAT", reshade::api::format::r11g11b10_float},
    std::pair{"R16G16B16A16_TYPELESS", reshade::api::format::r16g16b16a16_typeless},
};

renodx::utils::settings::Settings settings = {};
bool upgrade_output = false;
bool effect_insertion_enabled = false;
float fps_limiter_enabled = 0.f;
float fps_limit_value = 60.f;
std::atomic<float> display_refresh_rate = 0.f;
bool initialized = false;

constexpr const char* CONFIG_SECTION = "renodx-upgrade";

enum class EffectInsertionMode : uint32_t {
    automatic = 0u,
    manual = 1u,
};

enum class AutomaticEffectInsertionSourceSize : uint32_t {
    swapchain = 0u,
    aspect_ratio_16_9 = 1u,
};

enum class AutomaticOutputMode : uint32_t {
    undecided = 0u,
    final_target = 1u,
    swapchain = 2u,
    copy = 3u,
};

[[nodiscard]] constexpr const char* GetAutomaticOutputModeName(AutomaticOutputMode mode) {
    switch (mode) {
        case AutomaticOutputMode::undecided: return "undecided";
        case AutomaticOutputMode::final_target: return "final-target";
        case AutomaticOutputMode::swapchain: return "swapchain";
        case AutomaticOutputMode::copy: return "copy";
        default: return "unknown";
    }
}

[[nodiscard]] constexpr const char* GetCopyOperationName(
        automatic_detection::SwapchainCopy::Operation operation) {
    switch (operation) {
        case automatic_detection::SwapchainCopy::Operation::copy_resource: return "copy_resource";
        case automatic_detection::SwapchainCopy::Operation::copy_texture_region: return "copy_texture_region";
        default: return "unknown copy operation";
    }
}

void LogAutomaticOutputModeTransition(
        AutomaticOutputMode previous,
        AutomaticOutputMode current,
        std::string_view reason) {
    if (previous == current) return;
    reshade::log::message(
        reshade::log::level::info,
        std::format(
            "RenoDX Upgrade Automatic output mode: {} -> {} ({}).",
            GetAutomaticOutputModeName(previous),
            GetAutomaticOutputModeName(current),
            reason)
            .c_str());
}

struct EffectInsertionRule {
    bool enabled = false;
    bool match_format = true;
    bool match_dimensions = true;
    uint32_t shader_hash = 0u;
    uint32_t rtv_index = 0u;
    uint32_t occurrence = 1u;
    reshade::api::format format = reshade::api::format::unknown;
    uint32_t width = 0u;
    uint32_t height = 0u;

    bool operator==(const EffectInsertionRule&) const = default;
};

struct EffectInsertionTechnique {
    std::string effect_name;
    std::string technique_name;

    bool operator==(const EffectInsertionTechnique&) const = default;
};

struct EffectInsertionDrawKey {
    uint32_t shader_hash = 0u;
    uint32_t rtv_index = 0u;
    reshade::api::format format = reshade::api::format::unknown;
    uint32_t width = 0u;
    uint32_t height = 0u;

    bool operator==(const EffectInsertionDrawKey&) const = default;
};

struct EffectInsertionDrawKeyHash {
    [[nodiscard]] size_t operator()(const EffectInsertionDrawKey& key) const {
        size_t value = key.shader_hash;
        const auto combine = [&value](uint32_t part) {
            value ^= static_cast<size_t>(part) + 0x9e3779b9u + (value << 6u) + (value >> 2u);
        };
        combine(key.rtv_index);
        combine(static_cast<uint32_t>(key.format));
        combine(key.width);
        combine(key.height);
        return value;
    }
};

struct EffectInsertionDraw {
    uint32_t draw_index = 0u;
    uint32_t shader_hash = 0u;
    struct Target {
        EffectInsertionDrawKey key = {};
        reshade::api::resource_type resource_type = reshade::api::resource_type::unknown;
        reshade::api::format view_format = reshade::api::format::unknown;
        reshade::api::resource_view view = {0u};
        uint32_t occurrence = 0u;
    };
    std::vector<Target> targets;
};

struct EffectInsertionPreviewSRV {
    reshade::api::resource resource = {0u};
    reshade::api::resource_view view = {0u};
};

struct __declspec(uuid("ae845c75-7314-47b4-832c-b8ab6059772b")) EffectInsertionDeviceData {
    struct ReflectedShaderBindings {
        bool scanned = false;
        std::vector<renodx::addons::upgrade::utils::reflection::SrvBinding> srvs;
    };

    std::shared_mutex mutex;
    std::recursive_mutex effect_runtime_mutex;
    bool present_in_progress = false;
    std::vector<uint32_t> occurrences;
    std::atomic_uint64_t rule_revision = 0u;
    bool rendered = false;
    std::unordered_set<reshade::api::effect_runtime*> final_effect_runtimes_pending;
    renodx::addons::upgrade::automatic_detection::Detector automatic_detector;
    AutomaticOutputMode automatic_output_mode = AutomaticOutputMode::undecided;
    bool automatic_final_target_active = false;
    std::atomic_uint64_t final_target_mask = 0u;
    uint32_t automatic_true_output_shader_hash = 0u;
    uint64_t automatic_true_output_resource = 0u;
    std::vector<uint64_t> automatic_final_target_resources;
    std::vector<uint64_t> automatic_current_final_target_resources;
    renodx::addons::upgrade::automatic_detection::Detector automatic_final_target_detector;
    std::vector<renodx::addons::upgrade::automatic_detection::SwapchainCopy> automatic_swapchain_copies;
    std::atomic_bool insertion_failed = false;
        struct OutputView {
            reshade::api::swapchain* owner;
            reshade::api::resource_view view;
        };
        std::unordered_map<uint64_t, OutputView> swapchain_rtvs;
        std::unordered_set<reshade::api::effect_runtime*> runtimes;
    bool capture_requested = false;
    bool capturing = false;
    bool working_capture_truncated = false;
    bool captured_frame_truncated = false;
    uint32_t capture_draw_index = 0u;
    std::vector<EffectInsertionDraw> working_draws;
    std::shared_ptr<const std::vector<EffectInsertionDraw>> captured_draws;
    std::unordered_map<EffectInsertionDrawKey, uint32_t, EffectInsertionDrawKeyHash> capture_occurrences;
    std::unordered_map<uint64_t, EffectInsertionPreviewSRV> preview_srvs;
    std::shared_mutex reflected_shader_bindings_mutex;
    // Published bindings are immutable and live until device destruction.
    std::unordered_map<uint32_t, ReflectedShaderBindings> reflected_shader_bindings;
};

struct __declspec(uuid("627784c3-9367-48da-ad83-cbefa3fc14fa")) EffectInsertionCommandListData {
        struct DeferredDraw {
            EffectInsertionRule rule;
            reshade::api::resource_view view;
            reshade::api::resource resource;
            uint64_t revision;
        };
    mutable std::shared_mutex mutex;
        std::optional<DeferredDraw> deferred;
    std::atomic_bool has_automatic_records{false};
    uint64_t automatic_revision = 0u;
    std::vector<renodx::addons::upgrade::automatic_detection::SwapchainWriter> automatic_writers;
    std::vector<renodx::addons::upgrade::automatic_detection::SwapchainWriter> automatic_final_target_writers;
    std::vector<renodx::addons::upgrade::automatic_detection::SwapchainCopy> automatic_swapchain_copies;
    reshade::api::pipeline_layout graphics_pipeline_layout = {0u};
    std::vector<reshade::api::descriptor_table> graphics_descriptor_tables;
        std::vector<uint64_t> first_writer_sources;

        void ResetWriters(uint64_t revision) {
            automatic_revision = revision;
            automatic_writers.clear();
            automatic_final_target_writers.clear();
            automatic_swapchain_copies.clear();
            first_writer_sources.clear();
            has_automatic_records.store(false, std::memory_order_release);
        }
};

EffectInsertionMode active_effect_insertion_mode = EffectInsertionMode::automatic;
std::atomic<uint32_t> active_effect_insertion_mode_atomic{static_cast<uint32_t>(EffectInsertionMode::automatic)};
EffectInsertionMode saved_effect_insertion_mode = EffectInsertionMode::automatic;
AutomaticEffectInsertionSourceSize active_automatic_effect_insertion_source_size =
    AutomaticEffectInsertionSourceSize::swapchain;
AutomaticEffectInsertionSourceSize saved_automatic_effect_insertion_source_size =
    AutomaticEffectInsertionSourceSize::swapchain;
std::vector<EffectInsertionRule> active_effect_insertion_rules = {};
std::vector<EffectInsertionRule> saved_effect_insertion_rules = {};
std::vector<EffectInsertionRule> draft_effect_insertion_rules = {};
EffectInsertionRule draft_effect_insertion_rule = {};
std::vector<EffectInsertionTechnique> active_effect_insertion_techniques = {};
std::vector<EffectInsertionTechnique> selected_effect_insertion_techniques = {};
std::array<char, 11u> effect_insertion_shader_hash_text = {};
bool effect_insertion_config_dirty = false;
bool manual_effect_insertion_rules_dirty = false;
thread_local bool is_rendering_inserted_effects = false;
// command_action replays and invokes the post callback synchronously on the recording thread.
thread_local EffectInsertionRule pending_rule;
thread_local uint64_t pending_rule_revision = 0u;
std::atomic<reshade::api::device*> effect_insertion_capture_device = nullptr;
std::shared_mutex active_effect_insertion_rule_mutex;
std::atomic_uint64_t active_effect_insertion_rule_revision = 1u;
std::atomic_uint32_t automatic_submission_counter = 0u;
uint32_t selected_effect_insertion_shader_hash = 0u;
size_t selected_effect_insertion_rule_index = SIZE_MAX;

constexpr size_t MAX_CAPTURED_EFFECT_INSERTION_DRAWS = 16384u;

[[nodiscard]] const char* GetResourceTypeName(const reshade::api::resource_type type) {
    switch (type) {
        case reshade::api::resource_type::buffer:
            return "Buffer";
        case reshade::api::resource_type::texture_1d:
            return "Texture 1D";
        case reshade::api::resource_type::texture_2d:
            return "Texture 2D";
        case reshade::api::resource_type::texture_3d:
            return "Texture 3D";
        case reshade::api::resource_type::surface:
            return "Surface";
        case reshade::api::resource_type::unknown:
        default:
            return "Unknown";
    }
}
[[nodiscard]] const char* GetFormatName(const reshade::api::format format) {
    switch (format) {
        case reshade::api::format::r8_typeless: return "R8_TYPELESS";
        case reshade::api::format::r8_unorm: return "R8_UNORM";
        case reshade::api::format::r8_uint: return "R8_UINT";
        case reshade::api::format::r8_snorm: return "R8_SNORM";
        case reshade::api::format::r8_sint: return "R8_SINT";
        case reshade::api::format::r8g8_typeless: return "R8G8_TYPELESS";
        case reshade::api::format::r8g8_unorm: return "R8G8_UNORM";
        case reshade::api::format::r8g8_uint: return "R8G8_UINT";
        case reshade::api::format::r8g8_snorm: return "R8G8_SNORM";
        case reshade::api::format::r8g8_sint: return "R8G8_SINT";
        case reshade::api::format::r8g8b8a8_typeless: return "R8G8B8A8_TYPELESS";
        case reshade::api::format::r8g8b8a8_unorm: return "R8G8B8A8_UNORM";
        case reshade::api::format::r8g8b8a8_unorm_srgb: return "R8G8B8A8_UNORM_SRGB";
        case reshade::api::format::r8g8b8a8_uint: return "R8G8B8A8_UINT";
        case reshade::api::format::r8g8b8a8_snorm: return "R8G8B8A8_SNORM";
        case reshade::api::format::r8g8b8a8_sint: return "R8G8B8A8_SINT";
        case reshade::api::format::b8g8r8a8_typeless: return "B8G8R8A8_TYPELESS";
        case reshade::api::format::b8g8r8a8_unorm: return "B8G8R8A8_UNORM";
        case reshade::api::format::b8g8r8a8_unorm_srgb: return "B8G8R8A8_UNORM_SRGB";
        case reshade::api::format::r10g10b10a2_typeless: return "R10G10B10A2_TYPELESS";
        case reshade::api::format::r10g10b10a2_unorm: return "R10G10B10A2_UNORM";
        case reshade::api::format::b10g10r10a2_typeless: return "B10G10R10A2_TYPELESS";
        case reshade::api::format::b10g10r10a2_unorm: return "B10G10R10A2_UNORM";
        case reshade::api::format::r11g11b10_float: return "R11G11B10_FLOAT";
        case reshade::api::format::r16_typeless: return "R16_TYPELESS";
        case reshade::api::format::r16_float: return "R16_FLOAT";
        case reshade::api::format::r16_unorm: return "R16_UNORM";
        case reshade::api::format::r16_uint: return "R16_UINT";
        case reshade::api::format::r16_snorm: return "R16_SNORM";
        case reshade::api::format::r16_sint: return "R16_SINT";
        case reshade::api::format::r16g16_typeless: return "R16G16_TYPELESS";
        case reshade::api::format::r16g16_float: return "R16G16_FLOAT";
        case reshade::api::format::r16g16_unorm: return "R16G16_UNORM";
        case reshade::api::format::r16g16_uint: return "R16G16_UINT";
        case reshade::api::format::r16g16_snorm: return "R16G16_SNORM";
        case reshade::api::format::r16g16_sint: return "R16G16_SINT";
        case reshade::api::format::r16g16b16a16_typeless: return "R16G16B16A16_TYPELESS";
        case reshade::api::format::r16g16b16a16_float: return "R16G16B16A16_FLOAT";
        case reshade::api::format::r16g16b16a16_unorm: return "R16G16B16A16_UNORM";
        case reshade::api::format::r16g16b16a16_uint: return "R16G16B16A16_UINT";
        case reshade::api::format::r16g16b16a16_snorm: return "R16G16B16A16_SNORM";
        case reshade::api::format::r16g16b16a16_sint: return "R16G16B16A16_SINT";
        case reshade::api::format::r32_typeless: return "R32_TYPELESS";
        case reshade::api::format::r32_float: return "R32_FLOAT";
        case reshade::api::format::r32_uint: return "R32_UINT";
        case reshade::api::format::r32_sint: return "R32_SINT";
        case reshade::api::format::r32g32_typeless: return "R32G32_TYPELESS";
        case reshade::api::format::r32g32_float: return "R32G32_FLOAT";
        case reshade::api::format::r32g32_uint: return "R32G32_UINT";
        case reshade::api::format::r32g32_sint: return "R32G32_SINT";
        case reshade::api::format::r32g32b32a32_typeless: return "R32G32B32A32_TYPELESS";
        case reshade::api::format::r32g32b32a32_float: return "R32G32B32A32_FLOAT";
        case reshade::api::format::r32g32b32a32_uint: return "R32G32B32A32_UINT";
        case reshade::api::format::r32g32b32a32_sint: return "R32G32B32A32_SINT";
        case reshade::api::format::unknown: return "UNKNOWN";
        default: return "Other";
    }
}

[[nodiscard]] bool IsExtendedRangeFormat(const reshade::api::format format) {
    switch (format) {
        case reshade::api::format::r16_float:
        case reshade::api::format::r16g16_float:
        case reshade::api::format::r16g16b16_float:
        case reshade::api::format::r16g16b16a16_float:
        case reshade::api::format::r32_float:
        case reshade::api::format::r32g32_float:
        case reshade::api::format::r32g32b32_float:
        case reshade::api::format::r32g32b32a32_float:
        case reshade::api::format::r11g11b10_float:
            return true;
        default:
            return false;
    }
}

[[nodiscard]] bool TryParseShaderHash(std::string_view text, uint32_t& value) {
    if (text.size() != 10u
            || text[0] != '0'
            || (text[1] != 'x' && text[1] != 'X')) {
        return false;
    }

    value = 0u;
    const auto result = std::from_chars(text.data() + 2u, text.data() + text.size(), value, 16);
    return result.ec == std::errc() && result.ptr == text.data() + text.size();
}

void SetShaderHashText(uint32_t shader_hash) {
    const auto value = std::format("0x{:08X}", shader_hash);
    std::ranges::copy(value, effect_insertion_shader_hash_text.begin());
    effect_insertion_shader_hash_text[value.size()] = '\0';
}

[[nodiscard]] std::string ReadConfigString(const char* key) {
    size_t value_size = 0u;
    if (!reshade::get_config_value(
                    nullptr,
                    CONFIG_SECTION,
                    key,
                    nullptr,
                    &value_size)
            || value_size <= 1u) {
        return {};
    }

    std::string value(value_size, '\0');
    if (!reshade::get_config_value(
                nullptr,
                CONFIG_SECTION,
                key,
                value.data(),
                &value_size)
            || value_size == 0u) {
        return {};
    }
    value.resize(value_size - 1u);
    return value;
}

[[nodiscard]] bool ReadLengthPrefixedString(
        std::string_view serialized,
        size_t& offset,
        std::string& value) {
    const size_t separator = serialized.find(':', offset);
    if (separator == std::string_view::npos || separator == offset) return false;

    size_t length = 0u;
    const auto result = std::from_chars(
            serialized.data() + offset,
            serialized.data() + separator,
            length);
    if (result.ec != std::errc()
            || result.ptr != serialized.data() + separator
            || length > serialized.size() - separator - 1u) {
        return false;
    }

    offset = separator + 1u;
    value.assign(serialized.substr(offset, length));
    offset += length;
    return true;
}

[[nodiscard]] std::vector<EffectInsertionTechnique> LoadEffectInsertionTechniques() {
    const auto serialized = ReadConfigString("EffectInsertTechniques");
    std::vector<EffectInsertionTechnique> techniques;
    size_t offset = 0u;
    while (offset < serialized.size()) {
        EffectInsertionTechnique technique;
        if (!ReadLengthPrefixedString(serialized, offset, technique.effect_name)
                || !ReadLengthPrefixedString(serialized, offset, technique.technique_name)
                || technique.effect_name.empty()
                || technique.technique_name.empty()) {
            reshade::log::message(
                    reshade::log::level::warning,
                    "RenoDX Upgrade: EffectInsertTechniques is malformed; no insertion techniques were loaded.");
            return {};
        }
        if (std::ranges::find(techniques, technique) == techniques.end()) {
            techniques.push_back(std::move(technique));
        }
    }
    return techniques;
}

void SaveEffectInsertionTechniques(const std::vector<EffectInsertionTechnique>& techniques) {
    std::string serialized;
    for (const auto& technique : techniques) {
        serialized += std::to_string(technique.effect_name.size());
        serialized += ':';
        serialized += technique.effect_name;
        serialized += std::to_string(technique.technique_name.size());
        serialized += ':';
        serialized += technique.technique_name;
    }
    reshade::set_config_value(
            nullptr,
            CONFIG_SECTION,
            "EffectInsertTechniques",
            serialized.c_str());
}

EffectInsertionRule LoadEffectInsertionRule() {
    EffectInsertionRule rule = {};
    reshade::get_config_value(nullptr, CONFIG_SECTION, "EffectInsertEnabled", rule.enabled);
    reshade::get_config_value(nullptr, CONFIG_SECTION, "EffectInsertMatchFormat", rule.match_format);
    reshade::get_config_value(nullptr, CONFIG_SECTION, "EffectInsertMatchDimensions", rule.match_dimensions);
    reshade::get_config_value(nullptr, CONFIG_SECTION, "EffectInsertRTVSlot", rule.rtv_index);
    reshade::get_config_value(nullptr, CONFIG_SECTION, "EffectInsertOccurrence", rule.occurrence);
    reshade::get_config_value(nullptr, CONFIG_SECTION, "EffectInsertWidth", rule.width);
    reshade::get_config_value(nullptr, CONFIG_SECTION, "EffectInsertHeight", rule.height);

    uint32_t format = static_cast<uint32_t>(reshade::api::format::unknown);
    reshade::get_config_value(nullptr, CONFIG_SECTION, "EffectInsertFormat", format);
    rule.format = static_cast<reshade::api::format>(format);
    rule.occurrence = std::max(rule.occurrence, 1u);

    const auto shader_hash = ReadConfigString("EffectInsertShaderHash");
    if (!shader_hash.empty() && !TryParseShaderHash(shader_hash, rule.shader_hash)) {
        reshade::log::message(
                reshade::log::level::warning,
                "RenoDX Upgrade: EffectInsertShaderHash must use exact 0xXXXXXXXX notation; insertion is disabled for this run.");
        rule.enabled = false;
    }

    return rule;
}

[[nodiscard]] bool ReadEffectInsertionRuleField(
        std::string_view serialized,
        size_t& offset,
        uint32_t& value) {
    const size_t separator = serialized.find_first_of(",;", offset);
    const size_t end = separator == std::string_view::npos ? serialized.size() : separator;
    if (end == offset) return false;

    const auto result = std::from_chars(
            serialized.data() + offset,
            serialized.data() + end,
            value);
    if (result.ec != std::errc() || result.ptr != serialized.data() + end) return false;
    offset = separator == std::string_view::npos ? end : end + 1u;
    return true;
}

[[nodiscard]] std::vector<EffectInsertionRule> LoadEffectInsertionRules(
        const EffectInsertionRule& legacy_rule) {
    const auto serialized = ReadConfigString("EffectInsertRules");
    if (serialized.empty()) {
        return legacy_rule.enabled ? std::vector<EffectInsertionRule>{legacy_rule}
                                   : std::vector<EffectInsertionRule>{};
    }

    std::vector<EffectInsertionRule> rules;
    size_t offset = 0u;
    while (offset < serialized.size()) {
        std::array<uint32_t, 9u> fields = {};
        for (auto& field : fields) {
            if (!ReadEffectInsertionRuleField(serialized, offset, field)) {
                reshade::log::message(
                        reshade::log::level::warning,
                        "RenoDX Upgrade: EffectInsertRules is malformed; manual insertion points were ignored.");
                return {};
            }
        }
        if (offset < serialized.size() && serialized[offset - 1u] != ';') {
            reshade::log::message(
                    reshade::log::level::warning,
                    "RenoDX Upgrade: EffectInsertRules is malformed; manual insertion points were ignored.");
            return {};
        }

        EffectInsertionRule rule = {
                .enabled = fields[0] != 0u,
                .match_format = fields[1] != 0u,
                .match_dimensions = fields[2] != 0u,
                .shader_hash = fields[3],
                .rtv_index = fields[4],
                .occurrence = std::max(fields[5], 1u),
                .format = static_cast<reshade::api::format>(fields[6]),
                .width = fields[7],
                .height = fields[8],
        };
        if (rule.enabled && rule.shader_hash != 0u
                && rule.rtv_index < MAX_SIMULTANEOUS_RENDER_TARGETS) {
            rules.push_back(rule);
        }
    }
    return rules;
}

void SaveEffectInsertionRule(const EffectInsertionRule& rule) {
    reshade::set_config_value(nullptr, CONFIG_SECTION, "EffectInsertEnabled", rule.enabled);
    reshade::set_config_value(nullptr, CONFIG_SECTION, "EffectInsertMatchFormat", rule.match_format);
    reshade::set_config_value(nullptr, CONFIG_SECTION, "EffectInsertMatchDimensions", rule.match_dimensions);
    reshade::set_config_value(nullptr, CONFIG_SECTION, "EffectInsertRTVSlot", rule.rtv_index);
    reshade::set_config_value(nullptr, CONFIG_SECTION, "EffectInsertOccurrence", rule.occurrence);
    reshade::set_config_value(nullptr, CONFIG_SECTION, "EffectInsertFormat", static_cast<uint32_t>(rule.format));
    reshade::set_config_value(nullptr, CONFIG_SECTION, "EffectInsertWidth", rule.width);
    reshade::set_config_value(nullptr, CONFIG_SECTION, "EffectInsertHeight", rule.height);
    const auto shader_hash = std::format("0x{:08X}", rule.shader_hash);
    reshade::set_config_value(nullptr, CONFIG_SECTION, "EffectInsertShaderHash", shader_hash.c_str());
}

void SaveEffectInsertionRules(const std::vector<EffectInsertionRule>& rules) {
    std::string serialized;
    for (const auto& rule : rules) {
        serialized += std::format(
                "{},{},{},{},{},{},{},{},{};",
                rule.enabled ? 1u : 0u,
                rule.match_format ? 1u : 0u,
                rule.match_dimensions ? 1u : 0u,
                rule.shader_hash,
                rule.rtv_index,
                rule.occurrence,
                static_cast<uint32_t>(rule.format),
                rule.width,
                rule.height);
    }
    reshade::set_config_value(nullptr, CONFIG_SECTION, "EffectInsertRules", serialized.c_str());
    if (rules.empty()) {
        reshade::set_config_value(nullptr, CONFIG_SECTION, "EffectInsertEnabled", false);
    }
}

[[nodiscard]] bool IsEffectInsertionSupportedCommandList(reshade::api::command_list* cmd_list) {
    if (cmd_list == nullptr) return false;

    const auto* device = cmd_list->get_device();
    if (device == nullptr) return false;

    switch (device->get_api()) {
        case reshade::api::device_api::d3d11: {
            auto* native_context = reinterpret_cast<ID3D11DeviceContext*>(
                    static_cast<uintptr_t>(cmd_list->get_native()));  // NOLINT(performance-no-int-to-ptr)
            return native_context != nullptr
                   && native_context->GetType() == D3D11_DEVICE_CONTEXT_IMMEDIATE;
        }
        case reshade::api::device_api::d3d12: {
            auto* native_command_list = reinterpret_cast<ID3D12GraphicsCommandList*>(
                    static_cast<uintptr_t>(cmd_list->get_native()));  // NOLINT(performance-no-int-to-ptr)
            return native_command_list != nullptr
                   && native_command_list->GetType() == D3D12_COMMAND_LIST_TYPE_DIRECT;
        }
        case reshade::api::device_api::d3d9:
        case reshade::api::device_api::d3d10:
        case reshade::api::device_api::vulkan:
            return true;
        default:
            return false;
    }
}

[[nodiscard]] bool IsEffectInsertionOutsideRenderPass(reshade::api::command_list* cmd_list) {
    if (cmd_list == nullptr) return false;

    const auto* device = cmd_list->get_device();
    if (device == nullptr) return false;
    if (device->get_api() != reshade::api::device_api::d3d12
        && device->get_api() != reshade::api::device_api::vulkan) {
        return true;
    }

    const auto* command_list_data = renodx::utils::swapchain::GetCurrentState(cmd_list);
    return command_list_data != nullptr && command_list_data->pass_count == 0u;
}

[[nodiscard]] bool MatchesAutomaticEffectInsertionSourceSize(
        const reshade::api::resource_desc& desc,
        uint32_t swapchain_width,
        uint32_t swapchain_height,
        AutomaticEffectInsertionSourceSize source_size) {
    if (desc.type != reshade::api::resource_type::texture_2d) return false;

    switch (source_size) {
        case AutomaticEffectInsertionSourceSize::swapchain: {
            if (swapchain_width == 0u || swapchain_height == 0u) return false;
            const float width_error = std::abs(
                static_cast<float>(desc.texture.width) / static_cast<float>(swapchain_width) - 1.f);
            const float height_error = std::abs(
                static_cast<float>(desc.texture.height) / static_cast<float>(swapchain_height) - 1.f);
            return width_error <= AUTOMATIC_SOURCE_SIZE_TOLERANCE
                   && height_error <= AUTOMATIC_SOURCE_SIZE_TOLERANCE;
        }
        case AutomaticEffectInsertionSourceSize::aspect_ratio_16_9:
            return static_cast<uint64_t>(desc.texture.width) * 9u
                   == static_cast<uint64_t>(desc.texture.height) * 16u;
        default:
            return false;
    }
}

[[nodiscard]] reshade::api::resource GetLogicalResourceFromView(
        reshade::api::device* device,
        reshade::api::resource_view view) {
    if (view.handle == 0u) return {0u};

    reshade::api::resource resource = {0u};
    if (renodx::utils::resource::GetLiveResourceViewInfo(
                view,
                [&resource](const renodx::utils::resource::ResourceViewInfo& info) {
                    resource = info.original_resource;
                })
            && resource.handle != 0u) {
        return resource;
    }
    return renodx::utils::resource::GetResourceFromView(device, view);
}

[[nodiscard]] renodx::addons::upgrade::automatic_detection::ShaderSourceClassification HasReflectedMatchingPixelShaderResource(
        reshade::api::command_list* cmd_list,
        uint32_t shader_hash,
        uint32_t width,
        uint32_t height,
        AutomaticEffectInsertionSourceSize source_size,
        std::vector<reshade::api::resource>* matching_resources_out = nullptr) {
    using Classification = automatic_detection::ShaderSourceClassification;
    if (matching_resources_out != nullptr) {
      matching_resources_out->clear();
    }
    const auto* local_state = renodx::utils::data::Get<EffectInsertionCommandListData>(cmd_list);
    if (local_state == nullptr) return Classification::NO_TEXTURE2D;
    std::array<reshade::api::descriptor_table, 256u> bound_tables;
    size_t table_count = 0u;
    reshade::api::pipeline_layout pipeline_layout = {};
    {
        const std::shared_lock lock(local_state->mutex);
        table_count = local_state->graphics_descriptor_tables.size();
        if (table_count == 0u) return Classification::NO_TEXTURE2D;
        std::ranges::copy(local_state->graphics_descriptor_tables, bound_tables.begin());
        pipeline_layout = local_state->graphics_pipeline_layout;
    }
    const auto tables = std::span(bound_tables).first(table_count);

    auto* device = cmd_list->get_device();
    auto* insertion_data = renodx::utils::data::Get<EffectInsertionDeviceData>(device);
    if (insertion_data == nullptr) {
        reshade::log::message(
            reshade::log::level::warning,
            "RenoDX Upgrade (reflections): insertion device data is unavailable.");
        if (matching_resources_out != nullptr) *matching_resources_out = {};
        return renodx::addons::upgrade::automatic_detection::ShaderSourceClassification::NO_TEXTURE2D;
    }
    const EffectInsertionDeviceData::ReflectedShaderBindings* reflected = nullptr;
    {
        const std::shared_lock lock(insertion_data->reflected_shader_bindings_mutex);
        const auto found = insertion_data->reflected_shader_bindings.find(shader_hash);
        if (found != insertion_data->reflected_shader_bindings.end() && found->second.scanned) {
            reflected = &found->second;
        }
    }
    if (reflected == nullptr) {
        EffectInsertionDeviceData::ReflectedShaderBindings scanned = {.scanned = true};
        const auto pipeline = renodx::utils::state::GetBoundShaderPipeline(cmd_list, reshade::api::pipeline_stage::pixel_shader);
        if (pipeline.handle == 0u) return Classification::NO_TEXTURE2D;
        try {
            auto shader_data = renodx::utils::shader::GetShaderData(pipeline, shader_hash);
            if (!shader_data.has_value()) {
                reshade::log::message(
                    reshade::log::level::warning,
                    std::format(
                        "RenoDX Upgrade (reflections): shader 0x{:08X}, pipeline 0x{:X}: bytecode unavailable.",
                        shader_hash,
                        pipeline.handle)
                        .c_str());
            } else {
                if (device->get_api() == reshade::api::device_api::vulkan) {
                    scanned.srvs = renodx::addons::upgrade::utils::reflection::ParseSpirvSrvBindings(
                        shader_data.value());
                } else {
                    const auto version = renodx::utils::shader::compiler::directx::DecodeShaderVersion(
                        shader_data.value());
                    if (version.GetMajor() >= 6u) {
                        scanned.srvs = renodx::addons::upgrade::utils::reflection::ParseDxilSrvBindings(
                            renodx::utils::shader::compiler::directx::DisassembleShader(shader_data.value()));
                    } else if (version.GetMajor() >= 4u) {
                        scanned.srvs = renodx::addons::upgrade::utils::reflection::ParseDxbcSrvBindings(
                            renodx::utils::shader::compiler::directx::DisassembleShader(shader_data.value()));
                    }
                }
            }
        } catch (const std::exception& exception) {
            scanned.srvs.clear();
            reshade::log::message(
                reshade::log::level::error,
                std::format(
                    "RenoDX Upgrade (reflections): shader 0x{:08X}, pipeline 0x{:X}: {}",
                    shader_hash,
                    pipeline.handle,
                    exception.what())
                    .c_str());
        }
        const std::unique_lock lock(insertion_data->reflected_shader_bindings_mutex);
        auto& cached = insertion_data->reflected_shader_bindings[shader_hash];
        if (!cached.scanned) {
            cached = std::move(scanned);
        }
        reflected = &cached;
    }
    if (reflected->srvs.empty()) return Classification::NO_TEXTURE2D;

    auto* descriptor_data = renodx::utils::data::Get<renodx::utils::descriptor::DeviceData>(device);
    if (descriptor_data == nullptr) return Classification::NO_TEXTURE2D;

    struct HeapBinding {
        reshade::api::descriptor_heap heap = {};
        uint32_t offset = 0u;
    };
    std::vector<HeapBinding> bindings;
    bindings.reserve(reflected->srvs.size());
    const auto resolve_binding = [&](size_t index, uint32_t binding) {
        if (index >= tables.size() || tables[index].handle == 0u) return;
        auto& resolved = bindings.emplace_back();
        device->get_descriptor_heap_offset(tables[index], binding, 0u, &resolved.heap, &resolved.offset);
    };
    if (device->get_api() == reshade::api::device_api::vulkan) {
        for (const auto& srv : reflected->srvs) {
            resolve_binding(srv.space, srv.slot);
        }
    } else {
        renodx::utils::pipeline_layout::GetPipelineLayoutData(pipeline_layout, [&](const auto* layout) {
            for (const auto& srv : reflected->srvs) {
                for (size_t i = 0; i < tables.size() && i < layout->params.size(); ++i) {
                    if (tables[i].handle == 0u) continue;
                    const auto match = [&](const auto& table) {
                        for (uint32_t j = 0; j < table.count; ++j) {
                            const auto& range = table.ranges[j];
                            if (range.type != reshade::api::descriptor_type::shader_resource_view
                                    || (range.visibility & reshade::api::shader_stage::pixel) == 0
                                    || range.dx_register_space != srv.space || srv.slot < range.dx_register_index) continue;
                            const uint32_t offset = srv.slot - range.dx_register_index;
                            if (offset >= range.count || offset > UINT32_MAX - range.binding) continue;
                            resolve_binding(i, range.binding + offset);
                            return true;
                        }
                        return false;
                    };
                    const auto& param = layout->params[i];
                    using Type = reshade::api::pipeline_layout_param_type;
                    if (param.type == Type::descriptor_table) {
                        if (match(param.descriptor_table)) break;
#if RESHADE_API_VERSION >= 20
                    } else if (param.type == Type::descriptor_table_with_flags) {
                        if (match(param.descriptor_table_with_flags)) break;
#else
                    } else if (param.type == Type::descriptor_table_with_static_samplers) {
                        if (match(param.descriptor_table_with_static_samplers)) break;
#endif
                    }
                }
            }
        });
    }

    std::vector<reshade::api::resource_view> views;
    views.reserve(bindings.size());
    {
        const std::shared_lock lock(descriptor_data->mutex);
        for (const auto& [heap, offset] : bindings) {
            const auto found = descriptor_data->heaps.find(heap.handle);
            if (found == descriptor_data->heaps.end() || offset >= found->second.size()) continue;
            const auto& descriptor = found->second[offset];
            if (descriptor.HasResourceView() && descriptor.resource_view.handle != 0u) {
                views.push_back(descriptor.resource_view);
            }
        }
    }

    auto classification = Classification::NO_TEXTURE2D;
    for (const auto resource_view : views) {
        reshade::api::resource resource = {};
        renodx::utils::resource::GetLiveResourceViewInfo(resource_view, [&](const auto& info) { resource = info.original_resource; });
        if (resource.handle == 0u) continue;
        reshade::api::resource_desc desc = {};
        renodx::utils::resource::GetLiveResourceInfo(resource, [&](const auto& info) { desc = info.desc; });
        if (desc.type != reshade::api::resource_type::texture_2d) continue;
        if (MatchesAutomaticEffectInsertionSourceSize(desc, width, height, source_size)) {
          classification = Classification::MATCHING;
          if (matching_resources_out == nullptr) break;
          if (std::ranges::find(*matching_resources_out, resource) == matching_resources_out->end()) {
            matching_resources_out->push_back(resource);
          }
        } else if (classification != Classification::MATCHING) {
          classification = Classification::OTHER;
        }
    }
    return classification;
}

[[nodiscard]] renodx::addons::upgrade::automatic_detection::ShaderSourceClassification GetMatchingPixelShaderResources(
        reshade::api::command_list* cmd_list,
        uint32_t shader_hash,
        uint32_t width,
        uint32_t height,
        AutomaticEffectInsertionSourceSize source_size,
        std::vector<reshade::api::resource>* matching_resources_out = nullptr) {
    using Api = reshade::api::device_api;
    using Classification = automatic_detection::ShaderSourceClassification;
    auto* device = cmd_list->get_device();
    const auto api = device->get_api();
    if (api == Api::d3d12 || api == Api::vulkan) {
        return HasReflectedMatchingPixelShaderResource(cmd_list, shader_hash, width, height, source_size, matching_resources_out);
    }

    if (matching_resources_out != nullptr) {
        matching_resources_out->clear();
    }
    auto classification = Classification::NO_TEXTURE2D;
    const auto inspect = [&](reshade::api::resource resource) {
        if (resource.handle == 0u) return;
        const auto desc = renodx::utils::resource::GetResourceDesc(device, resource);
        if (desc.type != reshade::api::resource_type::texture_2d) return;
        if (MatchesAutomaticEffectInsertionSourceSize(desc, width, height, source_size)) {
            classification = Classification::MATCHING;
            if (matching_resources_out != nullptr && std::ranges::find(*matching_resources_out, resource) == matching_resources_out->end()) {
                matching_resources_out->push_back(resource);
            }
        } else if (classification != Classification::MATCHING) {
            classification = Classification::OTHER;
        }
    };
    const auto inspect_views = [&]<typename View, size_t SlotCount>(auto* context) {
        if (context == nullptr) return;
        std::array<View*, SlotCount> views = {};
        context->PSGetShaderResources(0, static_cast<UINT>(views.size()), views.data());
        std::array<Microsoft::WRL::ComPtr<View>, SlotCount> owned;
        for (size_t i = 0; i < views.size(); ++i) {
            owned[i].Attach(views[i]);
        }
        for (auto* view : views) {
            if (view == nullptr) continue;
            inspect(GetLogicalResourceFromView(device, {reinterpret_cast<uintptr_t>(view)}));
            if (matching_resources_out == nullptr && classification == Classification::MATCHING) break;
        }
    };
    switch (api) {
        case Api::d3d9: {
            auto* native = reinterpret_cast<IDirect3DDevice9*>(device->get_native());
            if (native == nullptr) break;
            for (DWORD slot = 0; slot < 16; ++slot) {
                Microsoft::WRL::ComPtr<IDirect3DBaseTexture9> texture;
                if (FAILED(native->GetTexture(slot, &texture)) || texture.Get() == nullptr || texture->GetType() != D3DRTYPE_TEXTURE) continue;
                inspect({reinterpret_cast<uintptr_t>(texture.Get())});
                if (matching_resources_out == nullptr && classification == Classification::MATCHING) break;
            }
            break;
        }
        case Api::d3d10:
            inspect_views.operator()<ID3D10ShaderResourceView, D3D10_COMMONSHADER_INPUT_RESOURCE_SLOT_COUNT>(reinterpret_cast<ID3D10Device*>(device->get_native()));
            break;
        case Api::d3d11:
            inspect_views.operator()<ID3D11ShaderResourceView, D3D11_COMMONSHADER_INPUT_RESOURCE_SLOT_COUNT>(reinterpret_cast<ID3D11DeviceContext*>(cmd_list->get_native()));
            break;
        default: break;
    }
    return classification;
}

[[nodiscard]] bool FindSwapchainEffectInsertionRule(
    reshade::api::command_list* cmd_list,
    EffectInsertionRule& rule,
    reshade::api::resource* target_resource = nullptr) {
    auto* device = cmd_list->get_device();
    const auto* command_list_data = renodx::utils::swapchain::GetCurrentState(cmd_list);
    if (command_list_data == nullptr) return false;

    for (uint32_t rtv_index = 0u; rtv_index < command_list_data->current_render_targets.size(); ++rtv_index) {
        const auto render_target = command_list_data->current_render_targets[rtv_index];
        bool is_swapchain = false;
        reshade::api::resource resource = {0u};
        renodx::utils::resource::GetResourceViewInfo(
                render_target,
                [&is_swapchain, &resource](const renodx::utils::resource::ResourceViewInfo& info) {
                    is_swapchain = info.is_swap_chain;
                    resource = info.original_resource;
                });
        if (!is_swapchain) continue;

        rule = {
                .enabled = true,
                .match_format = false,
                .match_dimensions = false,
                .rtv_index = rtv_index,
        };
        if (target_resource != nullptr) {
            *target_resource = resource.handle != 0u
                                   ? resource
                                   : GetLogicalResourceFromView(device, render_target);
        }
        return true;
    }
    return false;
}

[[nodiscard]] bool FindEffectInsertionRuleForResource(
        reshade::api::command_list* cmd_list,
        uint64_t target_resource,
        EffectInsertionRule& rule) {
    auto* device = cmd_list->get_device();
    const auto* command_list_data = renodx::utils::swapchain::GetCurrentState(cmd_list);
    if (command_list_data == nullptr) return false;

    for (uint32_t rtv_index = 0u; rtv_index < command_list_data->current_render_targets.size(); ++rtv_index) {
        const auto render_target = command_list_data->current_render_targets[rtv_index];
        if (GetLogicalResourceFromView(device, render_target).handle != target_resource) continue;

        rule = {
                .enabled = true,
                .match_format = false,
                .match_dimensions = false,
                .rtv_index = rtv_index,
        };
        return true;
    }
    return false;
}

[[nodiscard]] bool IsInsertionTarget(const reshade::api::resource_desc& desc) {
    return (desc.type == reshade::api::resource_type::texture_2d || desc.type == reshade::api::resource_type::surface)
                 && desc.texture.samples == 1u && desc.texture.width != 0u && desc.texture.height != 0u;
}

[[nodiscard]] bool ResolveEffectRenderTarget(
        reshade::api::command_list* cmd_list,
    const EffectInsertionRule& rule,
        reshade::api::resource_view& render_target) {
    if (cmd_list == nullptr) return false;

    auto* device = cmd_list->get_device();
    if (device == nullptr) return false;

    auto* command_list_data =
            renodx::utils::data::Get<renodx::utils::swapchain::CommandListData>(cmd_list);
    if (command_list_data == nullptr
            || rule.rtv_index >= command_list_data->current_render_targets.size()) {
        return false;
    }

    render_target = command_list_data->current_render_targets[rule.rtv_index];
    if (render_target.handle == 0u) return false;

    const auto resource = renodx::utils::resource::GetResourceFromView(device, render_target);
    if (resource.handle == 0u) return false;
    const auto resource_desc = renodx::utils::resource::GetResourceDesc(device, resource);
    if (!IsInsertionTarget(resource_desc)
            || (rule.match_format && resource_desc.texture.format != rule.format)
            || (rule.match_dimensions
                && (resource_desc.texture.width != rule.width
                    || resource_desc.texture.height != rule.height))) {
        return false;
    }

    const auto original_view = render_target;
    renodx::utils::resource::GetResourceViewInfo(
            render_target,
            [&render_target](const renodx::utils::resource::ResourceViewInfo& info) {
                if (!info.destroyed && info.clone.handle != 0u) {
                    render_target = info.clone;
                }
            });

    if (render_target == original_view) return true;
    const auto effect_resource = renodx::utils::resource::GetResourceFromView(device, render_target);
    if (effect_resource.handle == 0u) return false;
    const auto effect_resource_desc = renodx::utils::resource::GetResourceDesc(device, effect_resource);
    return IsInsertionTarget(effect_resource_desc);
}

[[nodiscard]] std::string GetEffectTechniqueName(
        reshade::api::effect_runtime* runtime,
        reshade::api::effect_technique technique) {
    size_t name_size = 0u;
    runtime->get_technique_name(technique, nullptr, &name_size);
    if (name_size <= 1u) return {};

    std::string name(name_size, '\0');
    runtime->get_technique_name(technique, name.data(), &name_size);
    name.resize(name_size);
    return name;
}

[[nodiscard]] std::string GetEffectTechniqueEffectName(
        reshade::api::effect_runtime* runtime,
        reshade::api::effect_technique technique) {
    size_t name_size = 0u;
    runtime->get_technique_effect_name(technique, nullptr, &name_size);
    if (name_size <= 1u) return {};

    std::string name(name_size, '\0');
    runtime->get_technique_effect_name(technique, name.data(), &name_size);
    name.resize(name_size);
    return name;
}

[[nodiscard]] bool IsLegacyTruncatedTechnique(
        const EffectInsertionTechnique& configured,
        const EffectInsertionTechnique& available) {
    return configured.effect_name.size() + 1u == available.effect_name.size()
           && configured.technique_name.size() + 1u == available.technique_name.size()
           && available.effect_name.starts_with(configured.effect_name)
           && available.technique_name.starts_with(configured.technique_name);
}

// Observe only this add-on's calls. Leave fatal faults to the host crash handler.
int ReportRenderFault(const EXCEPTION_POINTERS* fault, const char* stage, uint32_t shader_hash) {
    const auto* record = fault->ExceptionRecord;
    if (record->ExceptionCode == EXCEPTION_ACCESS_VIOLATION || record->ExceptionCode == EXCEPTION_IN_PAGE_ERROR
            || record->ExceptionCode == EXCEPTION_ILLEGAL_INSTRUCTION) {
        char message[256];
        std::snprintf(message, sizeof(message), "RenoDX Upgrade: %s shader=0x%08X exception=0x%08lX address=%p thread=%lu",
                                    stage, shader_hash, record->ExceptionCode, record->ExceptionAddress, GetCurrentThreadId());
        OutputDebugStringA(message);
        reshade::log::message(reshade::log::level::error, message);
    }
    return EXCEPTION_CONTINUE_SEARCH;
}

template <typename Callback>
void ObserveRenderFaults(const char* stage, uint32_t shader_hash, const Callback& callback) {
    __try {
        callback();
    } __except (ReportRenderFault(GetExceptionInformation(), stage, shader_hash)) {
        // Unreachable: the filter always continues the exception search.
    }
}

// A collision only causes an extra exact check. Resource handles are often aligned.
constexpr uint64_t TargetBit(uint64_t handle) {
    return uint64_t{1} << ((handle * 0x9E3779B97F4A7C15ull) >> 58u);
}

struct EffectInsertionCallback {
    template <typename Context>
    static void RenderTechniques(Context& context, const void* post_data) {
        auto* insertion_data = static_cast<EffectInsertionDeviceData*>(const_cast<void*>(post_data));
        if (insertion_data == nullptr) return;
        reshade::api::resource_view target = {};
        const auto revision = pending_rule_revision;
        if (ResolveEffectRenderTarget(context.cmd_list, pending_rule, target)
                && Render(context.cmd_list, insertion_data, pending_rule, target, revision)) return;
        const std::lock_guard lock(insertion_data->mutex);
        if (insertion_data->rule_revision == revision) {
            insertion_data->rendered = false;
        }
    }

    static bool Render(reshade::api::command_list* cmd_list, EffectInsertionDeviceData* insertion_data,
                       EffectInsertionRule rule, reshade::api::resource_view render_target, uint64_t revision) {
        const std::unique_lock runtime_lock(insertion_data->effect_runtime_mutex, std::try_to_lock);
        if (!runtime_lock || insertion_data->present_in_progress || insertion_data->insertion_failed
                || insertion_data->rule_revision != revision) return false;

        std::vector<EffectInsertionTechnique> techniques;
        {
            const std::shared_lock lock(active_effect_insertion_rule_mutex);
            if (active_effect_insertion_rule_revision.load(std::memory_order_relaxed) != revision) return false;
            techniques = active_effect_insertion_techniques;
        }
        if (techniques.empty()) return false;
        if (!IsEffectInsertionOutsideRenderPass(cmd_list)) return false;

        struct EffectRenderingScope {
            EffectRenderingScope() { is_rendering_inserted_effects = true; }
            ~EffectRenderingScope() { is_rendering_inserted_effects = false; }
        } effect_rendering_scope;

        bool rendered = false;
                try {
                    for (auto* runtime : insertion_data->runtimes) {
            if (runtime == nullptr) continue;
                        const auto index = runtime->get_current_back_buffer_index();
                        if (index >= runtime->get_back_buffer_count()) continue;
                        const auto buffer = runtime->get_back_buffer(index);
                        if (!insertion_data->swapchain_rtvs.contains(buffer.handle)) continue;
                        if (insertion_data->runtimes.size() > 1u
                                && GetLogicalResourceFromView(runtime->get_device(), render_target) != buffer) continue;
            struct TechniqueState {
                reshade::api::effect_technique handle = {0u};
                bool enabled = false;
                bool selected = false;
            };
            std::vector<TechniqueState> technique_states;
            runtime->enumerate_techniques(
                    nullptr,
                    [&technique_states, &techniques](
                            reshade::api::effect_runtime* effect_runtime,
                            reshade::api::effect_technique handle) {
                        const EffectInsertionTechnique identifier = {
                                .effect_name = GetEffectTechniqueEffectName(effect_runtime, handle),
                                .technique_name = GetEffectTechniqueName(effect_runtime, handle),
                        };
                        technique_states.push_back({
                                .handle = handle,
                                .enabled = effect_runtime->get_technique_state(handle),
                            .selected = std::ranges::any_of(
                                techniques,
                                [&identifier](const EffectInsertionTechnique& configured) {
                                    return configured == identifier
                                       || IsLegacyTruncatedTechnique(configured, identifier);
                                }),
                        });
                    });

            const bool has_selected_technique = std::ranges::any_of(
                    technique_states,
                    [](const TechniqueState& state) { return state.selected; });
            if (!has_selected_technique) continue;

                        const auto snapshot = renodx::utils::state::GetSnapshot(cmd_list);
                        if (!snapshot) return rendered;
                        struct Restore {
                            const renodx::utils::state::CommandListSnapshot& snapshot;
                            reshade::api::effect_runtime* runtime;
                            const std::vector<TechniqueState>& states;
                            ~Restore() {
                                for (const auto& state : states) {
                                    if (state.enabled != state.selected) {
                                        runtime->set_technique_state(state.handle, state.enabled);
                                    }
                                }
                                snapshot.Apply();
                            }
                        } restore{.snapshot = *snapshot, .runtime = runtime, .states = technique_states};
                        ObserveRenderFaults("insertion", rule.shader_hash, [&] {
                            for (const auto& state : technique_states) {
                                if (state.enabled != state.selected) {
                                    runtime->set_technique_state(state.handle, state.selected);
                                }
                            }
                            // ReShade transitions the target for its initial copy.
                            if (runtime->get_device()->get_api() == reshade::api::device_api::d3d12) {
                                cmd_list->bind_render_targets_and_depth_stencil(0u, nullptr, {0u});
                            }
                            runtime->render_effects(cmd_list, render_target, render_target);
                        });
                        rendered = true;
                        insertion_data->final_effect_runtimes_pending.insert(runtime);
                    }
                } catch (const std::exception& error) {
                    insertion_data->insertion_failed = true;
                    reshade::log::message(reshade::log::level::error,
                            std::format("RenoDX Upgrade: disabled insertion on api={:#x}, shader=0x{:08X}, RTV {}: {}",
                                                    static_cast<uint32_t>(cmd_list->get_device()->get_api()), rule.shader_hash,
                                                    rule.rtv_index, error.what()).c_str());
        }
        return rendered;
    }

    template <typename Context>
    [[nodiscard]] renodx::utils::command_action::CallbackResult<Context> operator()(Context& context) const {
        if (is_rendering_inserted_effects || context.IsDispatch() || context.cmd_list == nullptr) return {};

        struct DrawConfig {
          uint64_t revision = 0;
          EffectInsertionMode mode = EffectInsertionMode::automatic;
          AutomaticEffectInsertionSourceSize source_size = AutomaticEffectInsertionSourceSize::swapchain;
          std::vector<EffectInsertionRule> rules;
          bool has_techniques = false;
        };
        static thread_local DrawConfig config;
        if (config.revision != active_effect_insertion_rule_revision.load(std::memory_order_acquire)) {
            const std::shared_lock lock(active_effect_insertion_rule_mutex);
            config.mode = active_effect_insertion_mode;
            config.source_size = active_automatic_effect_insertion_source_size;
            config.rules = active_effect_insertion_rules;
            config.has_techniques = !active_effect_insertion_techniques.empty();
            config.revision = active_effect_insertion_rule_revision.load(std::memory_order_relaxed);
        }
        const auto& [rule_revision, mode, automatic_source_size, rules, has_techniques] = config;
        if (mode == EffectInsertionMode::manual && (!has_techniques || rules.empty())) return {};
        auto* device = context.cmd_list->get_device();
        if (device == nullptr) return {};
        auto* insertion_data = renodx::utils::data::Get<EffectInsertionDeviceData>(device);
        if (insertion_data == nullptr || insertion_data->insertion_failed.load(std::memory_order_relaxed)) return {};
                const bool explicit_api = device->get_api() == reshade::api::device_api::d3d12
                                                                    || device->get_api() == reshade::api::device_api::vulkan;
                auto* recording = (explicit_api ? renodx::utils::data::Get<EffectInsertionCommandListData>(context.cmd_list) : nullptr);
                if (recording != nullptr) {
                    // A later draw may already contain UI. Never insert late over it.
                    const std::lock_guard command_lock(recording->mutex);
                    recording->deferred.reset();
                }
        // Initialize new revisions even for copy-only output topologies.
        if (mode == EffectInsertionMode::automatic && insertion_data->rule_revision.load(std::memory_order_relaxed) == rule_revision
                        && !renodx::utils::swapchain::HasBackBufferRenderTarget(context.cmd_list)) {
                    const auto mask = insertion_data->final_target_mask.load(std::memory_order_acquire);
                    if (mask == 0u) return {};
                    const auto* state = renodx::utils::command_action::GetSwapchainState(&context);
                    if (state == nullptr || std::ranges::none_of(state->current_render_targets, [&](auto view) {
                                const auto resource = GetLogicalResourceFromView(device, view);
                                return resource.handle != 0u && (mask & TargetBit(resource.handle)) != 0u;
                            })) return {};
                }
        const uint32_t shader_hash = renodx::utils::state::GetCurrentShaderHash(
            context.cmd_list, reshade::api::pipeline_stage::pixel_shader, &context.bound_state_cache);
        if (shader_hash == 0u) return {};
        size_t rule_index = 0u;
        if (mode == EffectInsertionMode::manual) {
          while (rule_index < rules.size() && (!rules[rule_index].enabled || rules[rule_index].shader_hash != shader_hash)) {
            ++rule_index;
          }
          if (rule_index == rules.size()) return {};
        }
        if (!IsEffectInsertionSupportedCommandList(context.cmd_list)) return {};
        const bool outside_pass = IsEffectInsertionOutsideRenderPass(context.cmd_list);
        EffectInsertionRule rule = {};
        {
            std::unique_lock lock(insertion_data->mutex);
            if (rule_revision != active_effect_insertion_rule_revision.load(std::memory_order_relaxed)) return {};
            if (insertion_data->rule_revision != rule_revision) {
                LogAutomaticOutputModeTransition(
                    insertion_data->automatic_output_mode,
                    AutomaticOutputMode::undecided,
                    "effect insertion configuration changed");
                insertion_data->rule_revision = rule_revision;
                insertion_data->occurrences.assign(rules.size(), 0u);
                insertion_data->automatic_detector.Reset();
                insertion_data->automatic_output_mode = AutomaticOutputMode::undecided;
                insertion_data->automatic_final_target_active = false;
                insertion_data->final_target_mask = 0u;
                insertion_data->automatic_true_output_shader_hash = 0u;
                insertion_data->automatic_true_output_resource = 0u;
                insertion_data->automatic_final_target_resources.clear();
                insertion_data->automatic_current_final_target_resources.clear();
                insertion_data->automatic_swapchain_copies.clear();
                insertion_data->automatic_final_target_detector.Reset();
                insertion_data->rendered = false;
            }
            if (mode == EffectInsertionMode::automatic) {
                if (explicit_api && recording == nullptr) return {};
                const auto output_mode = insertion_data->automatic_output_mode;
                const auto final_targets = (insertion_data->automatic_final_target_active
                        ? insertion_data->automatic_final_target_resources
                        : std::vector<uint64_t>{});
                lock.unlock();

                struct ClassifiedTarget {
                    EffectInsertionRule rule;
                    automatic_detection::SwapchainWriter writer;
                };
                std::vector<ClassifiedTarget> final_writers;
                for (const uint64_t target_resource : final_targets) {
                    EffectInsertionRule target_rule = {};
                    if (!FindEffectInsertionRuleForResource(context.cmd_list, target_resource, target_rule)) continue;
                    const auto desc = renodx::utils::resource::GetResourceDesc(device, {target_resource});
                    if (desc.texture.width == 0u || desc.texture.height == 0u) continue;
                    final_writers.push_back({
                        .rule = target_rule,
                        .writer = {
                            .shader_hash = shader_hash,
                            .rtv_index = target_rule.rtv_index,
                            .target_resource = target_resource,
                            .classification = GetMatchingPixelShaderResources(
                                context.cmd_list, shader_hash, desc.texture.width, desc.texture.height, automatic_source_size),
                        },
                    });
                }

                static thread_local std::vector<reshade::api::resource> matching_resources;
                matching_resources.clear();
                EffectInsertionRule swapchain_rule = {};
                reshade::api::resource swapchain_resource = {};
                std::optional<automatic_detection::SwapchainWriter> swapchain_writer;
                if (FindSwapchainEffectInsertionRule(context.cmd_list, swapchain_rule, &swapchain_resource)) {
                    const auto desc = renodx::utils::resource::GetResourceDesc(device, swapchain_resource);
                    if (desc.texture.width != 0u && desc.texture.height != 0u) {
                        const bool collect_sources = output_mode != AutomaticOutputMode::swapchain
                                                     && output_mode != AutomaticOutputMode::copy;
                        swapchain_writer = {
                            .shader_hash = shader_hash,
                            .rtv_index = swapchain_rule.rtv_index,
                            .target_resource = swapchain_resource.handle,
                            .classification = GetMatchingPixelShaderResources(
                                context.cmd_list, shader_hash, desc.texture.width, desc.texture.height,
                                automatic_source_size, collect_sources ? &matching_resources : nullptr),
                        };
                    }
                }
                if (final_writers.empty() && !swapchain_writer) return {};

                lock.lock();
                if (insertion_data->rule_revision != rule_revision
                        || active_effect_insertion_rule_revision.load(std::memory_order_relaxed) != rule_revision
                        || insertion_data->automatic_output_mode != output_mode) return {};

                std::unique_lock<std::shared_mutex> command_lock;
                if (recording != nullptr) {
                    command_lock = std::unique_lock(recording->mutex);
                    if (recording->automatic_revision != rule_revision) {
                        recording->ResetWriters(rule_revision);
                    }
                }
                bool learned_final_target = false;
                for (const auto& [target_rule, writer] : final_writers) {
                    if (!insertion_data->automatic_final_target_active
                            || std::ranges::find(insertion_data->automatic_final_target_resources, writer.target_resource)
                                == insertion_data->automatic_final_target_resources.end()) continue;
                    if (insertion_data->automatic_final_target_detector.IsLearned(shader_hash)) {
                        rule = target_rule;
                        learned_final_target = true;
                    }
                    if (recording != nullptr) {
                        recording->automatic_final_target_writers.push_back(writer);
                        recording->has_automatic_records.store(true, std::memory_order_release);
                    } else {
                        insertion_data->automatic_final_target_detector.Record(writer);
                    }
                }
                bool learned_swapchain = false;
                if (swapchain_writer) {
                    learned_swapchain = !insertion_data->automatic_final_target_active
                                        && insertion_data->automatic_detector.IsLearned(shader_hash);
                    if (learned_swapchain) {
                        rule = swapchain_rule;
                    }
                    if (recording != nullptr) {
                        recording->automatic_writers.push_back(*swapchain_writer);
                        if (recording->automatic_writers.size() == 1u) {
                            for (const auto resource : matching_resources) {
                                recording->first_writer_sources.push_back(resource.handle);
                            }
                        }
                        recording->has_automatic_records.store(true, std::memory_order_release);
                    } else {
                        insertion_data->automatic_detector.Record(*swapchain_writer);
                        if (insertion_data->automatic_detector.GetFrameWriterCount() == 1u) {
                            insertion_data->automatic_current_final_target_resources.clear();
                            for (const auto resource : matching_resources) {
                                insertion_data->automatic_current_final_target_resources.push_back(resource.handle);
                            }
                        }
                    }
                }
                if (!has_techniques || insertion_data->rendered || (!learned_final_target && !learned_swapchain)) {
                    return {};
                }
            } else {
                if (insertion_data->occurrences.size() != rules.size()) {
                    insertion_data->occurrences.assign(rules.size(), 0u);
                }
                bool found = false;
                for (; rule_index < rules.size(); ++rule_index) {
                    const auto& candidate = rules[rule_index];
                    if (!candidate.enabled || candidate.shader_hash != shader_hash) continue;
                    reshade::api::resource_view render_target = {0u};
                    if (!ResolveEffectRenderTarget(context.cmd_list, candidate, render_target)) continue;
                    if (++insertion_data->occurrences[rule_index] != candidate.occurrence || found) continue;
                    rule = candidate;
                    found = true;
                }
                if (!found || insertion_data->rendered) return {};
            }
            rule.shader_hash = shader_hash;
            if (!outside_pass) {
                reshade::api::resource_view view = {};
                if (recording == nullptr || !ResolveEffectRenderTarget(context.cmd_list, rule, view)) return {};
                const auto resource = device->get_resource_from_view(view);
                if (resource.handle == 0u) return {};
                const auto desc = renodx::utils::resource::GetResourceDesc(device, resource);
                if (desc.texture.levels > 1u || desc.texture.depth_or_layers > 1u) return {};
                const std::lock_guard command_lock(recording->mutex);
                recording->deferred = EffectInsertionCommandListData::DeferredDraw{
                    .rule = rule,
                    .view = view,
                    .resource = resource,
                    .revision = rule_revision,
                };
                return {};
            }
            insertion_data->rendered = true;
            pending_rule = rule;
            pending_rule_revision = rule_revision;
        }
        return {
                .post_callback = RenderTechniques<Context>,
                .post_data = insertion_data,
        };
    }
};

struct EffectInsertionDrawCaptureCallback {
    template <typename Context>
    [[nodiscard]] renodx::utils::command_action::CallbackResult<Context> operator()(Context& context) const {
        if (is_rendering_inserted_effects || context.IsDispatch() || context.cmd_list == nullptr) return {};

        auto* device = context.cmd_list->get_device();
        if (device == nullptr || effect_insertion_capture_device.load(std::memory_order_relaxed) != device) return {};
        if (!IsEffectInsertionSupportedCommandList(context.cmd_list)) return {};

        auto* insertion_data = renodx::utils::data::Get<EffectInsertionDeviceData>(device);
        if (insertion_data == nullptr) return {};

        const uint32_t shader_hash = renodx::utils::state::GetCurrentShaderHash(
            context.cmd_list,
            reshade::api::pipeline_stage::pixel_shader,
            &context.bound_state_cache);
        if (shader_hash == 0u) return {};

        auto* swapchain_state = renodx::utils::command_action::GetSwapchainState(&context);
        if (swapchain_state == nullptr) return {};
        const auto& render_targets = swapchain_state->current_render_targets;

        const std::lock_guard lock(insertion_data->mutex);
        if (!insertion_data->capturing || insertion_data->working_capture_truncated) return {};
        EffectInsertionDraw draw = {
            .draw_index = ++insertion_data->capture_draw_index,
            .shader_hash = shader_hash,
        };
        draw.targets.reserve(render_targets.size());
        for (uint32_t rtv_index = 0u; rtv_index < render_targets.size(); ++rtv_index) {
            const auto render_target = render_targets[rtv_index];
            if (render_target.handle == 0u) continue;

            const auto resource = renodx::utils::resource::GetResourceFromView(device, render_target);
            if (resource.handle == 0u) continue;
            const auto resource_desc = renodx::utils::resource::GetResourceDesc(device, resource);
            const auto view_desc = renodx::utils::resource::GetResourceViewDesc(device, render_target);
                if (!IsInsertionTarget(resource_desc)) {
                continue;
            }

            const EffectInsertionDrawKey key = {
                    .shader_hash = shader_hash,
                    .rtv_index = rtv_index,
                    .format = resource_desc.texture.format,
                    .width = resource_desc.texture.width,
                    .height = resource_desc.texture.height,
            };
            const uint32_t occurrence = ++insertion_data->capture_occurrences[key];
            draw.targets.push_back({
                    .key = key,
                    .resource_type = resource_desc.type,
                    .view_format = view_desc.format,
                    .view = render_target,
                    .occurrence = occurrence,
            });
        }
        if (draw.targets.empty()) return {};
        if (insertion_data->working_draws.size() == MAX_CAPTURED_EFFECT_INSERTION_DRAWS) {
            insertion_data->working_capture_truncated = true;
            return {};
        }
        insertion_data->working_draws.push_back(std::move(draw));
        return {};
    }
};

Setting* AddGlobalSetting(Setting* setting) {
  setting->is_global = true;
    setting->ReadFromConfig(renodx::utils::settings::global_name);
  settings.push_back(setting);
  return setting;
}

void AddStartupNotice() {
  settings.push_back(new Setting{
      .value_type = SettingValueType::TEXT,
            .label = "Swapchain, device proxy, and resource upgrade changes are applied the next time the game starts.",
      .section = "Startup",
  });
}

void ApplyEffectInsertionConfiguration(
        EffectInsertionMode mode,
        const std::vector<EffectInsertionRule>& rules) {
    reshade::set_config_value(
            nullptr,
            CONFIG_SECTION,
            "EffectInsertMode",
            static_cast<uint32_t>(mode));
    SaveEffectInsertionRules(rules);
    saved_effect_insertion_mode = mode;
    saved_effect_insertion_rules = rules;
    {
        const std::lock_guard lock(active_effect_insertion_rule_mutex);
        active_effect_insertion_mode = mode;
        active_effect_insertion_rules = rules;
        ++active_effect_insertion_rule_revision;
        active_effect_insertion_mode_atomic.store(static_cast<uint32_t>(mode), std::memory_order_release);
    }
    effect_insertion_config_dirty = false;
}

void ApplyAutomaticEffectInsertionSourceSize(AutomaticEffectInsertionSourceSize source_size) {
    reshade::set_config_value(
            nullptr,
            CONFIG_SECTION,
            "EffectInsertAutomaticSourceSize",
            static_cast<uint32_t>(source_size));
    saved_automatic_effect_insertion_source_size = source_size;
    const std::lock_guard lock(active_effect_insertion_rule_mutex);
    active_automatic_effect_insertion_source_size = source_size;
    ++active_effect_insertion_rule_revision;
}

void ApplyEffectInsertionTechniques(const std::vector<EffectInsertionTechnique>& techniques) {
    SaveEffectInsertionTechniques(techniques);
    selected_effect_insertion_techniques = techniques;
    const std::lock_guard lock(active_effect_insertion_rule_mutex);
    active_effect_insertion_techniques = techniques;
    ++active_effect_insertion_rule_revision;
}

void SelectEffectInsertionTarget(
        const EffectInsertionDraw& draw,
        const EffectInsertionDraw::Target& target) {
    draft_effect_insertion_rule = {
            .enabled = true,
            .match_format = true,
            .match_dimensions = true,
            .shader_hash = draw.shader_hash,
            .rtv_index = target.key.rtv_index,
            .occurrence = target.occurrence,
            .format = target.key.format,
            .width = target.key.width,
            .height = target.key.height,
    };
    selected_effect_insertion_shader_hash = draw.shader_hash;
    SetShaderHashText(draw.shader_hash);
    auto rules = draft_effect_insertion_rules;
    const auto existing = std::ranges::find(rules, draft_effect_insertion_rule);
    if (existing == rules.end()) {
        rules.push_back(draft_effect_insertion_rule);
        selected_effect_insertion_rule_index = rules.size() - 1u;
    } else {
        selected_effect_insertion_rule_index = static_cast<size_t>(existing - rules.begin());
    }
    draft_effect_insertion_rules = std::move(rules);
    manual_effect_insertion_rules_dirty = true;
}

void RenderEffectInsertionResourcePreview(
        reshade::api::device* device,
        EffectInsertionDeviceData* insertion_data,
        reshade::api::resource_view render_target) {
    if (device->get_api() == reshade::api::device_api::d3d12 || device->get_api() == reshade::api::device_api::vulkan) {
        ImGui::TextDisabled("Live previews are disabled for explicit APIs because captured resource states may have changed.");
        return;
    }

    reshade::api::resource_view preview_view = render_target;
    bool destroyed = false;
    const bool found_view = renodx::utils::resource::GetResourceViewInfo(
            render_target,
            [&](const renodx::utils::resource::ResourceViewInfo& info) {
                destroyed = info.destroyed;
                if (!destroyed && info.clone.handle != 0u) {
                    preview_view = info.clone;
                }
            });
    if (!found_view || destroyed || preview_view.handle == 0u) {
        ImGui::TextDisabled("The selected render target is no longer available.");
        return;
    }

    const auto preview_resource = renodx::utils::resource::GetResourceFromView(device, preview_view);
    if (preview_resource.handle == 0u) {
        ImGui::TextDisabled("The selected render-target view is no longer available.");
        return;
    }

    const auto desc = renodx::utils::resource::GetResourceDesc(device, preview_resource);

    if (desc.type != reshade::api::resource_type::texture_2d || desc.texture.samples != 1u
        || (desc.usage & reshade::api::resource_usage::shader_resource) == 0) {
        ImGui::TextDisabled("The selected resource type cannot be previewed.");
        return;
    }

    auto format = reshade::api::format_to_default_typed(desc.texture.format);
    switch (desc.texture.format) {
        case reshade::api::format::b10g10r10a2_typeless:
            format = reshade::api::format::b10g10r10a2_unorm;
            break;
        case reshade::api::format::r8g8b8a8_typeless:
            format = reshade::api::format::r8g8b8a8_unorm;
            break;
        case reshade::api::format::r16g16b16a16_typeless:
            format = reshade::api::format::r16g16b16a16_float;
            break;
        default:
            break;
    }
    if (format == reshade::api::format::unknown) {
        ImGui::TextDisabled("The selected resource format cannot be previewed.");
        return;
    }

    const auto target_view_desc = renodx::utils::resource::GetResourceViewDesc(device, preview_view);
    if (target_view_desc.type == reshade::api::resource_view_type::unknown) {
        ImGui::TextDisabled("The selected render-target view cannot be previewed.");
        return;
    }

    reshade::api::resource_view srv = {0u};
    {
        const std::lock_guard lock(insertion_data->mutex);
        const auto pair = insertion_data->preview_srvs.find(preview_view.handle);
        if (pair != insertion_data->preview_srvs.end()) {
            srv = pair->second.view;
        } else if (device->create_resource_view(
                           preview_resource,
                           reshade::api::resource_usage::shader_resource,
                           reshade::api::resource_view_desc(
                                   reshade::api::resource_view_type::texture_2d,
                                   format,
                                   target_view_desc.texture.first_level,
                                   1u,
                                   target_view_desc.texture.first_layer,
                                   1u),
                           &srv)) {
            insertion_data->preview_srvs.emplace(
                    preview_view.handle,
                    EffectInsertionPreviewSRV{
                            .resource = preview_resource,
                            .view = srv,
                    });
        }
    }
    if (srv.handle == 0u) {
        ImGui::TextDisabled("No shader-readable preview view could be created for this target.");
        return;
    }

    const auto available_size = ImGui::GetContentRegionAvail();
    ImVec2 output_size = {
        static_cast<float>(std::max(desc.texture.width >> target_view_desc.texture.first_level, 1u)),
        static_cast<float>(std::max(desc.texture.height >> target_view_desc.texture.first_level, 1u)),
    };
    if (output_size.x > available_size.x && available_size.x > 0.f) {
        const float scale = available_size.x / output_size.x;
        output_size.x *= scale;
        output_size.y *= scale;
    }
    constexpr float max_preview_height = 420.f;
    if (output_size.y > max_preview_height) {
        const float scale = max_preview_height / output_size.y;
        output_size.x *= scale;
        output_size.y *= scale;
    }
    ImGui::Image(srv.handle, output_size, ImVec2(0.f, 0.f), ImVec2(1.f, 1.f));
}

void RenderEffectInsertionDrawView(reshade::api::device* device) {
    auto* insertion_data = renodx::utils::data::Get<EffectInsertionDeviceData>(device);
    if (insertion_data == nullptr) {
        ImGui::TextDisabled("Waiting for a supported game device.");
        return;
    }

    bool capture_requested = false;
    bool capturing = false;
    bool captured_frame_truncated = false;
    std::shared_ptr<const std::vector<EffectInsertionDraw>> captured_draws;
    {
        const std::shared_lock lock(insertion_data->mutex);
        capture_requested = insertion_data->capture_requested;
        capturing = insertion_data->capturing;
        captured_frame_truncated = insertion_data->captured_frame_truncated;
        captured_draws = insertion_data->captured_draws;
    }

    ImGui::BeginDisabled(capture_requested || capturing);
    if (ImGui::Button("Capture next frame")) {
        const std::lock_guard lock(insertion_data->mutex);
        insertion_data->capture_requested = true;
    }
    ImGui::EndDisabled();
    ImGui::SameLine();
    if (capturing) {
        ImGui::TextDisabled("Capturing...");
    } else if (capture_requested) {
        ImGui::TextDisabled("Capture queued...");
    } else {
        ImGui::TextDisabled("%zu shaders captured", captured_draws ? captured_draws->size() : size_t{0});
    }

    if (captured_frame_truncated) {
        ImGui::TextColored(
                ImVec4(1.f, 0.75f, 0.25f, 1.f),
            "Capture reached the %zu-draw limit before shader deduplication.",
                MAX_CAPTURED_EFFECT_INSERTION_DRAWS);
    }

    if (!captured_draws || captured_draws->empty()) return;

    ImGui::TextDisabled("Only the last known draw for each pixel shader is shown. Selection updates the draft manual point.");
    constexpr ImGuiTableFlags table_flags = ImGuiTableFlags_Borders
                                            | ImGuiTableFlags_RowBg
                                            | ImGuiTableFlags_Resizable
                                            | ImGuiTableFlags_ScrollY
                                            | ImGuiTableFlags_SizingFixedFit;
    if (!ImGui::BeginTable("EffectInsertionDrawView", 5, table_flags, ImVec2(0.f, 300.f))) return;

    ImGui::TableSetupScrollFreeze(0, 1);
    ImGui::TableSetupColumn("Draw");
    ImGui::TableSetupColumn("Pixel shader");
    ImGui::TableSetupColumn("Targets");
    ImGui::TableSetupColumn("RTV HDR range");
    ImGui::TableSetupColumn("Manual point");
    ImGui::TableHeadersRow();

    for (const auto& draw : *captured_draws) {
            ImGui::PushID(static_cast<int>(draw.draw_index));
            ImGui::TableNextRow();
            ImGui::TableSetColumnIndex(0);
            const bool selected = selected_effect_insertion_shader_hash == draw.shader_hash;
            const auto select_draw = [&draw]() {
                const auto current_target = std::ranges::find_if(
                        draw.targets,
                        [](const EffectInsertionDraw::Target& target) {
                            return target.key.rtv_index == draft_effect_insertion_rule.rtv_index;
                        });
                SelectEffectInsertionTarget(
                        draw,
                        current_target != draw.targets.end() ? *current_target : draw.targets.front());
            };
            if (ImGui::Selectable(
                        std::format("{}##select", draw.draw_index).c_str(),
                        selected,
                        ImGuiSelectableFlags_SpanAllColumns | ImGuiSelectableFlags_AllowOverlap)) {
                select_draw();
            }
            ImGui::TableSetColumnIndex(1);
            ImGui::Text("0x%08X", draw.shader_hash);
            ImGui::TableSetColumnIndex(2);
            ImGui::Text("%zu", draw.targets.size());
            ImGui::TableSetColumnIndex(3);
            for (const auto& target : draw.targets) {
                const bool extended_range = IsExtendedRangeFormat(target.view_format);
                ImGui::TextColored(
                        extended_range ? ImVec4(0.4f, 0.9f, 0.5f, 1.f) : ImVec4(1.f, 0.4f, 0.4f, 1.f),
                        "RTV %u: %s%s",
                        target.key.rtv_index,
                        GetFormatName(target.view_format),
                        extended_range ? "" : " (blocker)");
            }
            ImGui::TableSetColumnIndex(4);
            const bool saved = std::ranges::any_of(
                    saved_effect_insertion_rules,
                    [&draw](const EffectInsertionRule& rule) {
                        return rule.shader_hash == draw.shader_hash;
                    });
            if (saved) {
                ImGui::PushStyleColor(ImGuiCol_Button, ImVec4(0.15f, 0.55f, 0.25f, 1.f));
                ImGui::PushStyleColor(ImGuiCol_ButtonHovered, ImVec4(0.2f, 0.7f, 0.3f, 1.f));
                ImGui::PushStyleColor(ImGuiCol_ButtonActive, ImVec4(0.1f, 0.45f, 0.2f, 1.f));
                if (ImGui::SmallButton("Unsave")) {
                    auto rules = saved_effect_insertion_rules;
                    std::erase_if(
                            rules,
                            [&draw](const EffectInsertionRule& rule) {
                                return rule.shader_hash == draw.shader_hash;
                            });
                    ApplyEffectInsertionConfiguration(
                            EffectInsertionMode::manual,
                            rules);
                    draft_effect_insertion_rules = std::move(rules);
                    manual_effect_insertion_rules_dirty = false;
                    if (selected) {
                        draft_effect_insertion_rule = {};
                        selected_effect_insertion_rule_index = SIZE_MAX;
                        selected_effect_insertion_shader_hash = 0u;
                        SetShaderHashText(0u);
                    } else {
                        const auto selected_rule = std::ranges::find(
                                draft_effect_insertion_rules,
                                draft_effect_insertion_rule);
                        selected_effect_insertion_rule_index = selected_rule == draft_effect_insertion_rules.end()
                                                                   ? SIZE_MAX
                                                                   : static_cast<size_t>(selected_rule - draft_effect_insertion_rules.begin());
                    }
                }
                ImGui::PopStyleColor(3);
                ImGui::SetItemTooltip("Remove this shader's manual insertion points and save the change.");
            } else {
                if (ImGui::SmallButton("Save")) {
                    select_draw();
                    auto rules = saved_effect_insertion_rules;
                    std::erase_if(
                        rules,
                        [&draw](const EffectInsertionRule& rule) {
                        return rule.shader_hash == draw.shader_hash;
                        });
                    std::ranges::copy_if(
                        draft_effect_insertion_rules,
                        std::back_inserter(rules),
                        [&draw](const EffectInsertionRule& rule) {
                        return rule.shader_hash == draw.shader_hash;
                        });
                    ApplyEffectInsertionConfiguration(
                            EffectInsertionMode::manual,
                        rules);
                    draft_effect_insertion_rules = std::move(rules);
                    const auto selected_rule = std::ranges::find(
                        draft_effect_insertion_rules,
                        draft_effect_insertion_rule);
                    selected_effect_insertion_rule_index = selected_rule == draft_effect_insertion_rules.end()
                                           ? SIZE_MAX
                                           : static_cast<size_t>(selected_rule - draft_effect_insertion_rules.begin());
                    manual_effect_insertion_rules_dirty = false;
                }
                ImGui::SetItemTooltip("Save all draft manual points and activate manual mode.");
            }
            ImGui::PopID();
    }
    ImGui::EndTable();

    const auto selected_draw = std::ranges::find_if(
            *captured_draws,
            [](const EffectInsertionDraw& draw) {
                return draw.shader_hash == selected_effect_insertion_shader_hash;
            });
    if (selected_draw == captured_draws->end()) return;

    const auto selected_target = std::ranges::find_if(
            selected_draw->targets,
            [](const EffectInsertionDraw::Target& target) {
                return target.key.rtv_index == draft_effect_insertion_rule.rtv_index;
            });
    const auto& target = selected_target != selected_draw->targets.end()
                             ? *selected_target
                             : selected_draw->targets.front();
    const auto target_label = std::format(
                            "RTV {} | {}x{} | {} | resource {} | RTV {} | {} | occurrence {}",
            target.key.rtv_index,
            target.key.width,
            target.key.height,
                        GetResourceTypeName(target.resource_type),
                        GetFormatName(target.key.format),
                        GetFormatName(target.view_format),
            IsExtendedRangeFormat(target.view_format) ? "preserves > 1" : "blocker: clamps > 1",
            target.occurrence);
    if (ImGui::BeginCombo("Render target", target_label.c_str())) {
        for (const auto& candidate : selected_draw->targets) {
            const auto candidate_label = std::format(
                        "RTV {} | {}x{} | {} | resource {} | RTV {} | {} | occurrence {}",
                    candidate.key.rtv_index,
                    candidate.key.width,
                    candidate.key.height,
                            GetResourceTypeName(candidate.resource_type),
                            GetFormatName(candidate.key.format),
                            GetFormatName(candidate.view_format),
                    IsExtendedRangeFormat(candidate.view_format) ? "preserves > 1" : "blocker: clamps > 1",
                    candidate.occurrence);
            if (ImGui::Selectable(
                        candidate_label.c_str(),
                        candidate.key.rtv_index == target.key.rtv_index)) {
                SelectEffectInsertionTarget(*selected_draw, candidate);
            }
        }
        ImGui::EndCombo();
    }

    ImGui::SeparatorText("Resource Preview");
    RenderEffectInsertionResourcePreview(
            device,
            insertion_data,
            target.view);
}

void RenderEffectInsertionTechniqueSettings(reshade::api::effect_runtime* runtime) {
    ImGui::SeparatorText("Inserted ReShade Techniques");
    ImGui::TextWrapped(
            "Selected techniques render at the custom insert point regardless of their normal ReShade enabled state.");
    ImGui::TextWrapped(
            "While insertion runs, ReShade's normal end-of-frame effect render is suppressed for that frame; only the selected techniques render.");

    if (runtime == nullptr) {
        ImGui::TextDisabled("No ReShade effect runtime is available.");
        return;
    }
    auto* insertion_data = renodx::utils::data::Get<EffectInsertionDeviceData>(runtime->get_device());
    if (insertion_data == nullptr) {
        ImGui::TextDisabled("No insertion state is available for this effect runtime.");
        return;
    }
    const std::lock_guard runtime_lock(insertion_data->effect_runtime_mutex);

    struct AvailableTechnique {
        EffectInsertionTechnique identifier;
        reshade::api::effect_technique handle = {0u};
        bool enabled = false;
    };
    std::vector<AvailableTechnique> available_techniques;
    runtime->enumerate_techniques(
            nullptr,
            [&available_techniques](
                    reshade::api::effect_runtime* effect_runtime,
                    reshade::api::effect_technique technique) {
                EffectInsertionTechnique identifier = {
                        .effect_name = GetEffectTechniqueEffectName(effect_runtime, technique),
                        .technique_name = GetEffectTechniqueName(effect_runtime, technique),
                };
                if (identifier.effect_name.empty() || identifier.technique_name.empty()) return;
                available_techniques.push_back({
                        .identifier = std::move(identifier),
                    .handle = technique,
                        .enabled = effect_runtime->get_technique_state(technique),
                });
            });
    std::ranges::sort(
            available_techniques,
            [](const AvailableTechnique& left, const AvailableTechnique& right) {
                if (left.identifier.effect_name != right.identifier.effect_name) {
                    return left.identifier.effect_name < right.identifier.effect_name;
                }
                return left.identifier.technique_name < right.identifier.technique_name;
            });

    auto updated_techniques = selected_effect_insertion_techniques;
    bool changed = false;
    for (auto& selected : updated_techniques) {
        const auto replacement = std::ranges::find_if(
                available_techniques,
                [&selected](const AvailableTechnique& available) {
                    return IsLegacyTruncatedTechnique(selected, available.identifier);
                });
        if (replacement != available_techniques.end()) {
            selected = replacement->identifier;
            changed = true;
        }
    }
    if (changed) {
        std::vector<EffectInsertionTechnique> unique_techniques;
        unique_techniques.reserve(updated_techniques.size());
        for (auto& technique : updated_techniques) {
            if (std::ranges::find(unique_techniques, technique) == unique_techniques.end()) {
                unique_techniques.push_back(std::move(technique));
            }
        }
        updated_techniques = std::move(unique_techniques);
    }
    constexpr ImGuiTableFlags table_flags = ImGuiTableFlags_Borders
                                            | ImGuiTableFlags_RowBg
                                            | ImGuiTableFlags_Resizable
                                            | ImGuiTableFlags_ScrollY
                                            | ImGuiTableFlags_SizingStretchProp;
    if (ImGui::BeginTable("EffectInsertionTechniques", 3, table_flags, ImVec2(0.f, 240.f))) {
        ImGui::TableSetupScrollFreeze(0, 1);
        ImGui::TableSetupColumn("Insert", ImGuiTableColumnFlags_WidthFixed);
        ImGui::TableSetupColumn("Effect / technique");
        ImGui::TableSetupColumn("Normal end-of-frame state");
        ImGui::TableHeadersRow();
        for (auto& available : available_techniques) {
            ImGui::PushID(available.identifier.effect_name.c_str());
            ImGui::PushID(available.identifier.technique_name.c_str());
            ImGui::TableNextRow();
            ImGui::TableSetColumnIndex(0);
            auto selected = std::ranges::find(updated_techniques, available.identifier);
            bool insert = selected != updated_techniques.end();
            if (ImGui::Checkbox("##insert", &insert)) {
                if (insert) {
                    updated_techniques.push_back(available.identifier);
                } else {
                    updated_techniques.erase(selected);
                }
                changed = true;
            }
            ImGui::TableSetColumnIndex(1);
            ImGui::TextUnformatted(available.identifier.effect_name.c_str());
            ImGui::SameLine();
            ImGui::TextDisabled("/ %s", available.identifier.technique_name.c_str());
            ImGui::TableSetColumnIndex(2);
            ImGui::TextDisabled(available.enabled ? "Enabled" : "Disabled");
            ImGui::PopID();
            ImGui::PopID();
        }
        ImGui::EndTable();
    }

    const auto configured_techniques = updated_techniques;
    for (const auto& selected : configured_techniques) {
        const bool available = std::ranges::any_of(
                available_techniques,
                [&selected](const AvailableTechnique& candidate) {
                    return candidate.identifier == selected;
                });
        if (available) continue;

        ImGui::PushID(selected.effect_name.c_str());
        ImGui::PushID(selected.technique_name.c_str());
        bool keep = true;
        if (ImGui::Checkbox("##unavailable-insert", &keep)) {
            const auto configured = std::ranges::find(updated_techniques, selected);
            if (configured != updated_techniques.end()) updated_techniques.erase(configured);
            changed = true;
        }
        ImGui::SameLine();
        ImGui::TextDisabled(
                "%s / %s (not currently loaded)",
                selected.effect_name.c_str(),
                selected.technique_name.c_str());
        ImGui::PopID();
        ImGui::PopID();
    }

    if (changed) ApplyEffectInsertionTechniques(updated_techniques);
    ImGui::TextDisabled(
            "%zu technique%s selected for insertion.",
            selected_effect_insertion_techniques.size(),
            selected_effect_insertion_techniques.size() == 1u ? "" : "s");
}

void RenderAutomaticDebugInfo(reshade::api::device* device) {
    ImGui::SeparatorText("Automatic Status");
    auto* insertion_data = renodx::utils::data::Get<EffectInsertionDeviceData>(device);
    if (insertion_data == nullptr) {
        ImGui::TextDisabled("Waiting for automatic detection.");
        return;
    }

    bool final_target_active = false;
    AutomaticOutputMode output_mode = AutomaticOutputMode::undecided;
    uint32_t true_output_shader_hash = 0u;
    uint64_t true_output_resource = 0u;
    std::vector<uint64_t> current_final_target_resources;
    std::vector<uint64_t> final_target_resources;
    std::vector<automatic_detection::LearnedCandidate> learned_candidates;
    std::optional<automatic_detection::Promotion> last_promotion;
    std::vector<automatic_detection::SwapchainWriter> last_frame_writers;
    std::vector<automatic_detection::LearnedCandidate> learned_final_target_candidates;
    std::optional<automatic_detection::Promotion> last_final_target_promotion;
    std::vector<automatic_detection::SwapchainWriter> last_final_target_writers;
    {
        const std::shared_lock lock(insertion_data->mutex);
        output_mode = insertion_data->automatic_output_mode;
        final_target_active = insertion_data->automatic_final_target_active;
        true_output_shader_hash = insertion_data->automatic_true_output_shader_hash;
        true_output_resource = insertion_data->automatic_true_output_resource;
        current_final_target_resources = insertion_data->automatic_current_final_target_resources;
        final_target_resources = insertion_data->automatic_final_target_resources;
        learned_candidates = insertion_data->automatic_detector.GetLearnedCandidates();
        last_promotion = insertion_data->automatic_detector.GetLastPromotion();
        last_frame_writers = insertion_data->automatic_detector.GetLastFrameWriters();
        learned_final_target_candidates =
            insertion_data->automatic_final_target_detector.GetLearnedCandidates();
        last_final_target_promotion =
            insertion_data->automatic_final_target_detector.GetLastPromotion();
        last_final_target_writers =
            insertion_data->automatic_final_target_detector.GetLastFrameWriters();
    }

    if (learned_candidates.empty()) {
        ImGui::TextDisabled("Learned swapchain writer: none");
    } else {
        ImGui::Text("Learned swapchain writer: 0x%08X", learned_candidates.front().shader_hash);
    }
    if (last_promotion.has_value()) {
        ImGui::Text(
                "Last promoted writer: #%u 0x%08X",
                last_promotion->writer_index,
                last_promotion->shader_hash);
    }
    if (ImGui::TreeNode("Last swapchain writer order")) {
        if (last_frame_writers.empty()) {
            ImGui::TextDisabled("No promoted multi-writer frame recorded.");
        }
        for (uint32_t index = 0u; index < last_frame_writers.size(); ++index) {
            const auto& writer = last_frame_writers[index];
            ImGui::Text(
                    "#%u  hash 0x%08X  submit %u  RTV %u  resource 0x%llX  SRV %s%s",
                    index,
                    writer.shader_hash,
                    writer.submission_order,
                    writer.rtv_index,
                    static_cast<unsigned long long>(writer.target_resource),
                    [&writer]() {
                        switch (writer.classification) {
                            case automatic_detection::ShaderSourceClassification::MATCHING:
                                return "MATCH";
                            case automatic_detection::ShaderSourceClassification::OTHER:
                                return "OTHER";
                            default:
                                return "NO_TEXTURE2D";
                        }
                    }(),
                    last_promotion.has_value() && last_promotion->writer_index == index
                            ? "  PROMOTED"
                            : "");
        }
        ImGui::TreePop();
    }
    if (ImGui::TreeNode("Discovered swapchain-writer SRVs")) {
        if (current_final_target_resources.empty()) {
            ImGui::TextDisabled("No matching SRVs discovered on the current swapchain writer.");
        }
        for (uint32_t index = 0u; index < current_final_target_resources.size(); ++index) {
            ImGui::Text(
                    "#%u  resource 0x%llX",
                    index,
                    static_cast<unsigned long long>(current_final_target_resources[index]));
        }
        ImGui::TreePop();
    }
    if (ImGui::TreeNode("Tracked final-target resources")) {
        if (final_target_resources.empty()) {
            ImGui::TextDisabled("No final-target resources are active.");
        }
        for (uint32_t index = 0u; index < final_target_resources.size(); ++index) {
            ImGui::Text(
                    "#%u  resource 0x%llX",
                    index,
                    static_cast<unsigned long long>(final_target_resources[index]));
        }
        ImGui::TreePop();
    }
    if (learned_final_target_candidates.empty()) {
        ImGui::TextDisabled("Current true-output writer: none");
    } else {
        ImGui::Text(
                "Current true-output writer: 0x%08X",
                learned_final_target_candidates.front().shader_hash);
    }
    if (last_final_target_promotion.has_value()) {
        ImGui::Text(
                "Last promoted true-output writer: #%u 0x%08X",
                last_final_target_promotion->writer_index,
                last_final_target_promotion->shader_hash);
    }
    if (ImGui::TreeNode("Last final-target writer order")) {
        if (last_final_target_writers.empty()) {
            ImGui::TextDisabled("No final-target writer frame recorded.");
        }
        for (uint32_t index = 0u; index < last_final_target_writers.size(); ++index) {
            const auto& writer = last_final_target_writers[index];
            ImGui::Text(
                    "#%u  hash 0x%08X  submit %u  RTV %u  resource 0x%llX  SRV %s%s",
                    index,
                    writer.shader_hash,
                    writer.submission_order,
                    writer.rtv_index,
                    static_cast<unsigned long long>(writer.target_resource),
                    [&writer]() {
                        switch (writer.classification) {
                            case automatic_detection::ShaderSourceClassification::MATCHING:
                                return "MATCH";
                            case automatic_detection::ShaderSourceClassification::OTHER:
                                return "OTHER";
                            default:
                                return "NO_TEXTURE2D";
                        }
                    }(),
                    last_final_target_promotion.has_value()
                            && last_final_target_promotion->writer_index == index
                        ? "  PROMOTED"
                        : "");
        }
        ImGui::TreePop();
    }
    if (output_mode == AutomaticOutputMode::copy) {
        ImGui::TextColored(ImVec4(0.4f, 0.9f, 0.5f, 1.f), "Copy final-target mode active.");
    } else if (!final_target_active) {
        ImGui::TextDisabled("Swapchain mode active.");
        return;
    } else {
        ImGui::TextColored(ImVec4(0.4f, 0.9f, 0.5f, 1.f), "Final-target mode active.");
    }
    ImGui::Text("Final swapchain shader: 0x%08X", true_output_shader_hash);
    ImGui::Text(
            "Swapchain resource: 0x%llX",
            static_cast<unsigned long long>(true_output_resource));
}

void RenderEffectInsertionSettings(reshade::api::effect_runtime* runtime) {
    bool changed = false;
    RenderEffectInsertionDrawView(runtime->get_device());
    RenderEffectInsertionTechniqueSettings(runtime);
    ImGui::SeparatorText("Insertion Mode");

    int mode_value = static_cast<int>(saved_effect_insertion_mode);
    if (ImGui::RadioButton("Automatic", &mode_value, static_cast<int>(EffectInsertionMode::automatic))) {
        ApplyEffectInsertionConfiguration(EffectInsertionMode::automatic, saved_effect_insertion_rules);
    }
    ImGui::SameLine();
    if (ImGui::RadioButton("Manual", &mode_value, static_cast<int>(EffectInsertionMode::manual))) {
        ApplyEffectInsertionConfiguration(EffectInsertionMode::manual, saved_effect_insertion_rules);
    }
    if (saved_effect_insertion_mode == EffectInsertionMode::automatic) {
        int source_size_value = static_cast<int>(saved_automatic_effect_insertion_source_size);
        ImGui::TextUnformatted("Automatic source SRV size");
        if (ImGui::RadioButton(
                "Match swapchain size",
                &source_size_value,
                static_cast<int>(AutomaticEffectInsertionSourceSize::swapchain))) {
            ApplyAutomaticEffectInsertionSourceSize(AutomaticEffectInsertionSourceSize::swapchain);
        }
        ImGui::SameLine();
        if (ImGui::RadioButton(
                "Match 16:9 aspect ratio",
                &source_size_value,
                static_cast<int>(AutomaticEffectInsertionSourceSize::aspect_ratio_16_9))) {
            ApplyAutomaticEffectInsertionSourceSize(AutomaticEffectInsertionSourceSize::aspect_ratio_16_9);
        }
        ImGui::TextWrapped(
                "Learns the post-process draw before UI-like work. Games with multiple swapchain writers use "
                "swapchain mode; games with one stable true-output writer use its matching source texture in final mode.");
        RenderAutomaticDebugInfo(runtime->get_device());
        ImGui::TextDisabled("Automatic matching inspects pixel-shader texture bindings. Native render passes are not interrupted.");
        return;
    }

    ImGui::SeparatorText("Manual Insertion Points");

    changed |= ImGui::Checkbox("Enable insert point", &draft_effect_insertion_rule.enabled);
    changed |= ImGui::InputText(
            "Pixel shader hash",
            effect_insertion_shader_hash_text.data(),
            effect_insertion_shader_hash_text.size());
    changed |= ImGui::InputScalar(
            "RTV slot",
            ImGuiDataType_U32,
            &draft_effect_insertion_rule.rtv_index);
    changed |= ImGui::InputScalar(
            "Occurrence",
            ImGuiDataType_U32,
            &draft_effect_insertion_rule.occurrence);

    changed |= ImGui::Checkbox("Match target format", &draft_effect_insertion_rule.match_format);
    if (draft_effect_insertion_rule.match_format) {
        uint32_t format = static_cast<uint32_t>(draft_effect_insertion_rule.format);
        if (ImGui::InputScalar("ReShade format ID", ImGuiDataType_U32, &format)) {
            draft_effect_insertion_rule.format = static_cast<reshade::api::format>(format);
            changed = true;
        }
    }

    changed |= ImGui::Checkbox("Match target dimensions", &draft_effect_insertion_rule.match_dimensions);
    if (draft_effect_insertion_rule.match_dimensions) {
        changed |= ImGui::InputScalar("Target width", ImGuiDataType_U32, &draft_effect_insertion_rule.width);
        changed |= ImGui::InputScalar("Target height", ImGuiDataType_U32, &draft_effect_insertion_rule.height);
    }

    if (changed) {
        effect_insertion_config_dirty = true;
    }

    uint32_t parsed_shader_hash = 0u;
    const bool valid_hash = TryParseShaderHash(effect_insertion_shader_hash_text.data(), parsed_shader_hash);
    const bool valid_rule = valid_hash
                            && draft_effect_insertion_rule.rtv_index < MAX_SIMULTANEOUS_RENDER_TARGETS
                            && draft_effect_insertion_rule.occurrence != 0u
                            && (!draft_effect_insertion_rule.enabled || parsed_shader_hash != 0u)
                            && (!draft_effect_insertion_rule.enabled
                                || !draft_effect_insertion_rule.match_format
                                || draft_effect_insertion_rule.format != reshade::api::format::unknown)
                            && (!draft_effect_insertion_rule.enabled
                                || !draft_effect_insertion_rule.match_dimensions
                                || (draft_effect_insertion_rule.width != 0u
                                    && draft_effect_insertion_rule.height != 0u));

    if (!valid_hash) {
        ImGui::TextColored(ImVec4(1.f, 0.4f, 0.4f, 1.f), "Use exact 0xXXXXXXXX notation.");
    } else if (draft_effect_insertion_rule.rtv_index >= MAX_SIMULTANEOUS_RENDER_TARGETS) {
        ImGui::TextColored(ImVec4(1.f, 0.4f, 0.4f, 1.f), "RTV slots range from 0 to 7.");
    } else if (draft_effect_insertion_rule.occurrence == 0u) {
        ImGui::TextColored(ImVec4(1.f, 0.4f, 0.4f, 1.f), "Occurrence starts at 1.");
    } else if (draft_effect_insertion_rule.enabled && parsed_shader_hash == 0u) {
        ImGui::TextColored(ImVec4(1.f, 0.4f, 0.4f, 1.f), "An enabled rule requires a non-zero shader hash.");
    } else if (draft_effect_insertion_rule.enabled
                         && draft_effect_insertion_rule.match_format
                         && draft_effect_insertion_rule.format == reshade::api::format::unknown) {
        ImGui::TextColored(ImVec4(1.f, 0.4f, 0.4f, 1.f), "A matched target format cannot be unknown.");
    } else if (draft_effect_insertion_rule.enabled
                         && draft_effect_insertion_rule.match_dimensions
                         && (draft_effect_insertion_rule.width == 0u
                                 || draft_effect_insertion_rule.height == 0u)) {
        ImGui::TextColored(ImVec4(1.f, 0.4f, 0.4f, 1.f), "Matched dimensions must be non-zero.");
    }

    if (valid_rule && effect_insertion_config_dirty) {
        draft_effect_insertion_rule.shader_hash = parsed_shader_hash;
        auto rules = draft_effect_insertion_rules;
        if (selected_effect_insertion_rule_index < rules.size()) {
            rules[selected_effect_insertion_rule_index] = draft_effect_insertion_rule;
        } else {
            rules.push_back(draft_effect_insertion_rule);
            selected_effect_insertion_rule_index = rules.size() - 1u;
        }
        draft_effect_insertion_rules = std::move(rules);
        manual_effect_insertion_rules_dirty = true;
        effect_insertion_config_dirty = false;
        SetShaderHashText(draft_effect_insertion_rule.shader_hash);
    }

    if (ImGui::Button("Clear manual points")) {
        selected_effect_insertion_rule_index = SIZE_MAX;
        draft_effect_insertion_rules.clear();
        manual_effect_insertion_rules_dirty = true;
    }
    ImGui::SameLine();
    if (ImGui::Button("Reset fields")) {
        draft_effect_insertion_rule = {};
        SetShaderHashText(0u);
        selected_effect_insertion_shader_hash = 0u;
    }

    if (!draft_effect_insertion_rules.empty()) {
        ImGui::TextDisabled("Manual points (first matching point wins each frame):");
        for (size_t index = 0u; index < draft_effect_insertion_rules.size(); ++index) {
            const auto& rule = draft_effect_insertion_rules[index];
            ImGui::PushID(static_cast<int>(index));
            ImGui::Text("0x%08X | RTV %u | occurrence %u", rule.shader_hash, rule.rtv_index, rule.occurrence);
            ImGui::SameLine();
            if (ImGui::SmallButton("Edit")) {
                draft_effect_insertion_rule = rule;
                selected_effect_insertion_rule_index = index;
                selected_effect_insertion_shader_hash = rule.shader_hash;
                SetShaderHashText(rule.shader_hash);
            }
            ImGui::SameLine();
            if (ImGui::SmallButton("Remove")) {
                auto rules = draft_effect_insertion_rules;
                rules.erase(rules.begin() + static_cast<ptrdiff_t>(index));
                if (selected_effect_insertion_rule_index == index) {
                    selected_effect_insertion_rule_index = SIZE_MAX;
                } else if (selected_effect_insertion_rule_index > index
                           && selected_effect_insertion_rule_index < rules.size() + 1u) {
                    --selected_effect_insertion_rule_index;
                }
                draft_effect_insertion_rules = std::move(rules);
                manual_effect_insertion_rules_dirty = true;
                ImGui::PopID();
                break;
            }
            ImGui::PopID();
        }
        if (!draft_effect_insertion_rules.empty()
                && manual_effect_insertion_rules_dirty && ImGui::Button("Save manual points")) {
            ApplyEffectInsertionConfiguration(EffectInsertionMode::manual, draft_effect_insertion_rules);
            manual_effect_insertion_rules_dirty = false;
        }
    }
    if (draft_effect_insertion_rules.empty()
            && manual_effect_insertion_rules_dirty && ImGui::Button("Save cleared points")) {
        ApplyEffectInsertionConfiguration(EffectInsertionMode::manual, draft_effect_insertion_rules);
        manual_effect_insertion_rules_dirty = false;
    }
    if (manual_effect_insertion_rules_dirty) {
        ImGui::TextColored(ImVec4(1.f, 0.75f, 0.25f, 1.f), "Unsaved changes");
    }

    ImGui::TextDisabled(
            saved_effect_insertion_rules.empty()
            ? "No saved manual insertion points are active."
            : "Saved manual points are active after you select Save manual points.");
        if (!draft_effect_insertion_rules.empty() && selected_effect_insertion_techniques.empty()) {
        ImGui::TextColored(
            ImVec4(1.f, 0.75f, 0.25f, 1.f),
            "Select at least one ReShade technique for the active insert point.");
        }
    ImGui::TextDisabled("Renders only the selected ReShade techniques once per frame after the selected draw.");
    ImGui::TextDisabled("D3D11 immediate contexts, D3D12 direct lists outside render passes, and Vulkan graphics lists are supported.");
    ImGui::TextDisabled("D3D12 occurrence selection follows recording order and is intended for serially recorded passes.");
}

void OnRegisterPipelineInsertOverlay(reshade::api::effect_runtime* runtime) {
    RenderEffectInsertionSettings(runtime);
}

void ConfigureEffectInsertion() {
    const auto legacy_rule = LoadEffectInsertionRule();
    uint32_t mode = static_cast<uint32_t>(EffectInsertionMode::automatic);
    reshade::get_config_value(nullptr, CONFIG_SECTION, "EffectInsertMode", mode);
    if (mode == static_cast<uint32_t>(EffectInsertionMode::manual)) {
        saved_effect_insertion_mode = EffectInsertionMode::manual;
    } else {
        saved_effect_insertion_mode = EffectInsertionMode::automatic;
    }
    saved_effect_insertion_rules = LoadEffectInsertionRules(legacy_rule);
        uint32_t automatic_source_size = static_cast<uint32_t>(AutomaticEffectInsertionSourceSize::swapchain);
        reshade::get_config_value(
            nullptr,
            CONFIG_SECTION,
            "EffectInsertAutomaticSourceSize",
            automatic_source_size);
        saved_automatic_effect_insertion_source_size =
            automatic_source_size == static_cast<uint32_t>(AutomaticEffectInsertionSourceSize::aspect_ratio_16_9)
            ? AutomaticEffectInsertionSourceSize::aspect_ratio_16_9
            : AutomaticEffectInsertionSourceSize::swapchain;
    draft_effect_insertion_rules = saved_effect_insertion_rules;
    manual_effect_insertion_rules_dirty = false;
    selected_effect_insertion_techniques = LoadEffectInsertionTechniques();
    active_effect_insertion_mode = saved_effect_insertion_mode;
    active_effect_insertion_mode_atomic.store(static_cast<uint32_t>(saved_effect_insertion_mode), std::memory_order_release);
    active_automatic_effect_insertion_source_size = saved_automatic_effect_insertion_source_size;
    active_effect_insertion_rules = saved_effect_insertion_rules;
    active_effect_insertion_techniques = selected_effect_insertion_techniques;
    draft_effect_insertion_rule = saved_effect_insertion_rules.empty()
                                      ? EffectInsertionRule{}
                                      : saved_effect_insertion_rules.front();
    selected_effect_insertion_rule_index = saved_effect_insertion_rules.empty() ? SIZE_MAX : 0u;
    selected_effect_insertion_shader_hash = draft_effect_insertion_rule.shader_hash;
    SetShaderHashText(draft_effect_insertion_rule.shader_hash);

        if (active_effect_insertion_mode == EffectInsertionMode::manual && !active_effect_insertion_rules.empty()) {
        reshade::log::message(
                reshade::log::level::info,
                std::format(
            "RenoDX Upgrade: {} manual ReShade insertion point(s) configured.",
                active_effect_insertion_rules.size())
                        .c_str());
    }
}

void ConfigureEffectInsertionFeature() {
    effect_insertion_enabled = AddGlobalSetting(new Setting{
            .key = "EnableEffectInsertion",
            .value_type = SettingValueType::BOOLEAN,
            .default_value = 0.f,
            .label = "Enable Shader Insertion",
            .section = "Shader Insertion",
            .tooltip = "Enables shader, pipeline, descriptor, command-state, frame-capture, and ReShade effect-insertion tracking. Requires a game restart.",
    })->GetValue() == 1.f;

    if (effect_insertion_enabled) ConfigureEffectInsertion();
}

float GetDisplayRefreshRate() {
    return display_refresh_rate.load(std::memory_order_relaxed);
}

void ApplyFPSLimit(float limiter_enabled, float limit_value) {
    if (limiter_enabled == 0.f) {
        renodx::utils::swapchain::fps_limit = 0.f;
        return;
    }

    // The limiter receives both source and proxy presents when the device proxy
    // is active, so compensate to retain the user-facing frame limit.
    const float proxy_multiplier =
            renodx::utils::device_proxy::UseProxyRequested() ? 2.f : 1.f;
    renodx::utils::swapchain::fps_limit = limit_value * proxy_multiplier;
}

void SetFPSLimit(float fps_limit) {
    if (fps_limit <= 0.f) return;
    renodx::utils::settings::UpdateSetting("FPSLimiterEnabled", 1.f);
    renodx::utils::settings::UpdateSetting("FPSLimit", fps_limit);
}

void SetFPSLimitToRefreshRateDivisor(float divisor) {
    if (divisor <= 0.f) return;

    const float refresh_rate = GetDisplayRefreshRate();
    if (refresh_rate <= 0.f) return;

    SetFPSLimit(refresh_rate / divisor);
}

void SetFPSLimitToVRR() {
    const float refresh_rate = GetDisplayRefreshRate();
    if (refresh_rate <= 0.f) return;

    SetFPSLimit(refresh_rate * (1.f - (refresh_rate / 3600.f)));
}

void OnInitSwapchain(reshade::api::swapchain* swapchain, bool resize) {
    auto* device = swapchain->get_device();
    const auto count = swapchain->get_back_buffer_count();
    if (count == 0u) {
        reshade::log::message(
                reshade::log::level::warning,
                "RenoDX Upgrade: swapchain has no backbuffers; skipping initialization.");
        return;
    }
        const auto first_buffer = swapchain->get_back_buffer(0);
        if (first_buffer.handle == 0u) {
            reshade::log::message(reshade::log::level::warning, "RenoDX Upgrade: invalid backbuffer; skipping initialization.");
            return;
        }
        const auto format = device->get_resource_desc(first_buffer).texture.format;
    reshade::log::message(
            reshade::log::level::info,
            std::format(
                    "RenoDX Upgrade: api={:#x} resize={} buffers={} format={} proxy_device={}",
                    static_cast<uint32_t>(device->get_api()),
                    resize,
                    count,
                    static_cast<uint32_t>(format),
                    renodx::utils::device_proxy::IsProxyDevice(device))
                    .c_str());
    const auto display = renodx::utils::swapchain::GetDisplayInfo(swapchain);
    if (display.display_config.has_value()) {
        const auto rate = display.display_config->targetInfo.refreshRate;
        if (rate.Denominator != 0u) {
            display_refresh_rate.store(
                    static_cast<float>(rate.Numerator) / static_cast<float>(rate.Denominator),
                    std::memory_order_relaxed);
        }
    }
    if (!effect_insertion_enabled || renodx::utils::device_proxy::IsProxyDevice(device)) return;
    auto* data = renodx::utils::data::Get<EffectInsertionDeviceData>(device);
    if (data == nullptr) return;

    const std::lock_guard runtime_lock(data->effect_runtime_mutex);
    for (uint32_t index = 0u; index < count; ++index) {
        const auto resource = swapchain->get_back_buffer(index);
        if (resource.handle == 0u || data->swapchain_rtvs.contains(resource.handle)) continue;
        const auto desc = device->get_resource_desc(resource);
        if (desc.texture.samples != 1u) continue;
        reshade::api::resource_view view = {0u};
        if (!device->create_resource_view(
                resource,
                reshade::api::resource_usage::render_target,
                reshade::api::resource_view_desc(
                        reshade::api::resource_view_type::texture_2d,
                        reshade::api::format_to_default_typed(desc.texture.format),
                        0u,
                        1u,
                        0u,
                        1u),
                &view) || view.handle == 0u) {
              reshade::log::message(reshade::log::level::warning,
                  std::format("RenoDX Upgrade: failed to create final RTV {} (format={}); skipping this buffer.",
                      index, static_cast<uint32_t>(desc.texture.format)).c_str());
              continue;
            }
            data->swapchain_rtvs.emplace(resource.handle, EffectInsertionDeviceData::OutputView{.owner = swapchain, .view = view});
    }
}

void OnDestroySwapchain(reshade::api::swapchain* swapchain, bool resize) {
    auto* device = swapchain->get_device();
    auto* data = renodx::utils::data::Get<EffectInsertionDeviceData>(device);
        if (data == nullptr) return;
        const std::lock_guard runtime_lock(data->effect_runtime_mutex);
        for (auto it = data->swapchain_rtvs.begin(); it != data->swapchain_rtvs.end();) {
            if (it->second.owner != swapchain) {
                ++it;
                continue;
            }
            const auto view = it->second.view;
            it = data->swapchain_rtvs.erase(it);
            device->destroy_resource_view(view);
        }
        if (data->swapchain_rtvs.empty()) {
            const std::lock_guard lock(data->mutex);
            data->rule_revision = 0u;
            data->captured_draws.reset();
            data->working_draws.clear();
            data->final_effect_runtimes_pending.clear();
            data->capturing = false;
            effect_insertion_capture_device.compare_exchange_strong(device, nullptr);
    }
}

void OnInitRuntime(reshade::api::effect_runtime* runtime) {
    auto* data = renodx::utils::data::Get<EffectInsertionDeviceData>(runtime->get_device());
    if (data == nullptr) return;
    const std::lock_guard lock(data->effect_runtime_mutex);
    data->runtimes.insert(runtime);
}

void OnDestroyRuntime(reshade::api::effect_runtime* runtime) {
    auto* data = renodx::utils::data::Get<EffectInsertionDeviceData>(runtime->get_device());
    if (data == nullptr) return;
    const std::lock_guard lock(data->effect_runtime_mutex);
    data->runtimes.erase(runtime);
    data->final_effect_runtimes_pending.erase(runtime);
}

void OnInitCommandList(reshade::api::command_list* cmd_list) {
    renodx::utils::data::Create<EffectInsertionCommandListData>(cmd_list);
}

void OnDestroyCommandList(reshade::api::command_list* cmd_list) {
    renodx::utils::data::Delete<EffectInsertionCommandListData>(cmd_list);
}

void OnResetCommandList(reshade::api::command_list* cmd_list) {
    auto* data = renodx::utils::data::Get<EffectInsertionCommandListData>(cmd_list);
    if (data == nullptr) return;

    const std::lock_guard lock(data->mutex);
    data->ResetWriters(0u);
    data->deferred.reset();
    data->graphics_pipeline_layout = {0u};
    data->graphics_descriptor_tables.clear();
}

// end_render_pass fires *before* the native pass ends. A later barrier is the
// first point where both pass completion and the new target state are known.
void OnBarrier(reshade::api::command_list* cmd_list, uint32_t count, const reshade::api::resource* resources,
                             const reshade::api::resource_usage* before, const reshade::api::resource_usage* after) {
    if (is_rendering_inserted_effects || count == 0u || resources == nullptr || before == nullptr || after == nullptr) return;
    auto* recording = renodx::utils::data::Get<EffectInsertionCommandListData>(cmd_list);
    if (recording == nullptr) return;
    using Usage = reshade::api::resource_usage;
    uint32_t i = 0u;
    const auto deferred = [&] {
        const std::lock_guard lock(recording->mutex);
        if (recording->deferred) {
            for (; i < count; ++i) {
                if (resources[i] == recording->deferred->resource) {
                    return std::exchange(recording->deferred, std::nullopt);
                }
            }
        }
        return std::optional<EffectInsertionCommandListData::DeferredDraw>{};
    }();
    if (!deferred) return;
    const auto& draw = *deferred;
    if (before[i] != Usage::render_target || !IsEffectInsertionOutsideRenderPass(cmd_list)
            || draw.revision != active_effect_insertion_rule_revision.load()) return;
    const auto state = after[i];
    if (state != Usage::render_target && state != Usage::shader_resource && state != Usage::copy_source
            && state != Usage::present) return;
    for (uint32_t j = i + 1; j < count; ++j) {
        if (resources[j] == draw.resource) return;
    }
    auto* device = cmd_list->get_device();
    auto* data = renodx::utils::data::Get<EffectInsertionDeviceData>(device);
    if (data == nullptr || !renodx::utils::resource::IsKnownResourceView(draw.view)
            || device->get_resource_from_view(draw.view) != draw.resource) return;
    {
        const std::lock_guard lock(data->mutex);
        if (data->rule_revision != draw.revision || data->rendered) return;
        data->rendered = true;
    }
    constexpr auto target = Usage::render_target;
    if (state != target) {
        cmd_list->barrier(1, &draw.resource, &state, &target);
    }
    const bool rendered = EffectInsertionCallback::Render(cmd_list, data, draw.rule, draw.view, draw.revision);
    if (state != target) {
        cmd_list->barrier(1, &draw.resource, &target, &state);
    }
    if (!rendered) {
        const std::lock_guard lock(data->mutex);
        if (data->rule_revision == draw.revision) {
            data->rendered = false;
        }
    }
}

void OnBindDescriptorTables(
        reshade::api::command_list* cmd_list,
        reshade::api::shader_stage stages,
        reshade::api::pipeline_layout layout,
        uint32_t first,
        uint32_t count,
    const reshade::api::descriptor_table* tables) {
        const auto api = cmd_list->get_device()->get_api();
        if ((api != reshade::api::device_api::vulkan && api != reshade::api::device_api::d3d12)
            || (static_cast<uint32_t>(stages)
                & static_cast<uint32_t>(reshade::api::shader_stage::pixel)) == 0u) return;
    auto* data = renodx::utils::data::Get<EffectInsertionCommandListData>(cmd_list);
    if (data == nullptr) return;
    const std::lock_guard lock(data->mutex);
    if (data->graphics_pipeline_layout != layout) {
        data->graphics_descriptor_tables.clear();
        data->graphics_pipeline_layout = layout;
    }
    if (count == 0u || tables == nullptr || first >= 256u || count > 256u - first) return;
    if (data->graphics_descriptor_tables.size() < first + count) {
        data->graphics_descriptor_tables.resize(first + count);
    }
    for (uint32_t index = 0u; index < count; ++index) {
        data->graphics_descriptor_tables[first + index] = tables[index];
    }
}

void RecordSwapchainCopy(
        reshade::api::command_list* cmd_list,
        const automatic_detection::SwapchainCopy& copy) {
    const uint64_t rule_revision = active_effect_insertion_rule_revision.load();
    if (cmd_list->get_device()->get_api() == reshade::api::device_api::d3d12
        || cmd_list->get_device()->get_api() == reshade::api::device_api::vulkan) {
        auto* command_list_data = renodx::utils::data::Get<EffectInsertionCommandListData>(cmd_list);
        if (command_list_data == nullptr) return;

        const std::lock_guard lock(command_list_data->mutex);
        if (command_list_data->automatic_revision != rule_revision) {
            command_list_data->ResetWriters(rule_revision);
        }
        command_list_data->automatic_swapchain_copies.push_back(copy);
        command_list_data->has_automatic_records.store(true, std::memory_order_release);
    } else {
        auto* data = renodx::utils::data::Get<EffectInsertionDeviceData>(cmd_list->get_device());
        if (data == nullptr) return;
        const std::lock_guard lock(data->mutex);
        if (data->rule_revision == rule_revision) {
            data->automatic_swapchain_copies.push_back(copy);
        }
    }
}

bool OnCopyResource(
        reshade::api::command_list* cmd_list,
        reshade::api::resource source,
        reshade::api::resource dest) {
    if (active_effect_insertion_mode_atomic.load(std::memory_order_acquire)
            == static_cast<uint32_t>(EffectInsertionMode::manual)) return false;
    bool targets_swapchain = false;
    renodx::utils::resource::GetLiveResourceInfo(
            dest,
            [&targets_swapchain](const auto& info) {
                targets_swapchain = info.is_swap_chain;
            });
    if (!targets_swapchain) return false;

    RecordSwapchainCopy(cmd_list, {
        .source_resource = source.handle,
        .target_resource = dest.handle,
        .operation = automatic_detection::SwapchainCopy::Operation::copy_resource,
    });
    return false;
}

bool OnCopyTextureRegion(
        reshade::api::command_list* cmd_list,
        reshade::api::resource source,
        uint32_t source_subresource,
        const reshade::api::subresource_box* source_box,
        reshade::api::resource dest,
        uint32_t dest_subresource,
        const reshade::api::subresource_box* dest_box,
        reshade::api::filter_mode filter) {
    if (active_effect_insertion_mode_atomic.load(std::memory_order_acquire)
            == static_cast<uint32_t>(EffectInsertionMode::manual)) return false;
    reshade::api::resource_desc back_buffer_desc = {};
    renodx::utils::resource::GetLiveResourceInfo(
            dest,
            [&back_buffer_desc](const auto& info) {
                if (info.is_swap_chain) back_buffer_desc = info.desc;
            });
    if (!IsInsertionTarget(back_buffer_desc) || dest_subresource != 0u) return false;
    const auto get_region_size = [cmd_list](
                                         reshade::api::resource resource,
                                         uint32_t subresource,
                                         const reshade::api::subresource_box* box) {
        if (box != nullptr) {
            return std::pair{box->right - box->left, box->bottom - box->top};
        }
        const auto desc = renodx::utils::resource::GetResourceDesc(cmd_list->get_device(), resource);
        const uint32_t levels = std::max(static_cast<uint32_t>(desc.texture.levels), 1u);
        const uint32_t mip = std::min(subresource % levels, 31u);
        return std::pair{
            std::max(desc.texture.width >> mip, 1u),
            std::max(desc.texture.height >> mip, 1u),
        };
    };
    const auto source_size = get_region_size(source, source_subresource, source_box);
    const auto dest_size = (dest_box == nullptr
            ? std::pair{back_buffer_desc.texture.width, back_buffer_desc.texture.height}
            : get_region_size(dest, dest_subresource, dest_box));
    if (source_size.first != back_buffer_desc.texture.width
            || source_size.second != back_buffer_desc.texture.height
            || dest_size.first != back_buffer_desc.texture.width
            || dest_size.second != back_buffer_desc.texture.height) {
        return false;
    }

    RecordSwapchainCopy(cmd_list, {
        .source_resource = source.handle,
        .target_resource = dest.handle,
        .operation = automatic_detection::SwapchainCopy::Operation::copy_texture_region,
    });
    return false;
}

void OnExecuteCommandList(
        reshade::api::command_queue* queue,
        reshade::api::command_list* cmd_list) {
    if (queue->get_device()->get_api() != reshade::api::device_api::d3d12
        && queue->get_device()->get_api() != reshade::api::device_api::vulkan) return;

    auto* command_list_data = renodx::utils::data::Get<EffectInsertionCommandListData>(cmd_list);
    if (command_list_data == nullptr || !command_list_data->has_automatic_records.load(std::memory_order_acquire)) return;

    auto* data = renodx::utils::data::Get<EffectInsertionDeviceData>(queue->get_device());
    if (data == nullptr) return;
        const std::lock_guard lock(data->mutex);
        const std::shared_lock command_lock(command_list_data->mutex);
        if (command_list_data->automatic_revision == 0u
                || command_list_data->automatic_revision != data->rule_revision
                || command_list_data->automatic_revision != active_effect_insertion_rule_revision.load()) return;
        const auto order = automatic_submission_counter.fetch_add(1u, std::memory_order_relaxed) + 1u;
        if (!command_list_data->automatic_writers.empty() && data->automatic_detector.GetFrameWriterCount() == 0u) {
            data->automatic_current_final_target_resources = command_list_data->first_writer_sources;
        }
        for (auto writer : command_list_data->automatic_writers) {
            writer.submission_order = order;
            data->automatic_detector.Record(writer);
        }
        for (auto writer : command_list_data->automatic_final_target_writers) {
            writer.submission_order = order;
            data->automatic_final_target_detector.Record(writer);
        }
        for (auto copy : command_list_data->automatic_swapchain_copies) {
            copy.submission_order = order;
            data->automatic_swapchain_copies.push_back(copy);
    }
}

void OnInitDevice(reshade::api::device* device) {
    if (renodx::utils::device_proxy::IsCreatingProxyDevice() || renodx::utils::device_proxy::IsProxyDevice(device)) return;
    if (device->get_api() != reshade::api::device_api::d3d9
            && device->get_api() != reshade::api::device_api::d3d10
            && device->get_api() != reshade::api::device_api::d3d11
            && device->get_api() != reshade::api::device_api::d3d12
            && device->get_api() != reshade::api::device_api::vulkan) {
        return;
    }
    renodx::utils::data::Create<EffectInsertionDeviceData>(device);
}

void OnDestroyDevice(reshade::api::device* device) {
    auto* capture_device = device;
    effect_insertion_capture_device.compare_exchange_strong(capture_device, nullptr);
    auto* data = renodx::utils::data::Get<EffectInsertionDeviceData>(device);
    if (data == nullptr) return;
        auto previews = std::move(data->preview_srvs);
        auto outputs = std::move(data->swapchain_rtvs);
    renodx::utils::data::Delete(device, data);
        for (const auto& [handle, preview] : previews) {
            if (preview.view.handle != 0u) {
                device->destroy_resource_view(preview.view);
            }
        }
        for (const auto& [handle, output] : outputs) {
            device->destroy_resource_view(output.view);
        }
}

void OnDestroyResource(reshade::api::device* device, reshade::api::resource resource) {
    auto* data = renodx::utils::data::Get<EffectInsertionDeviceData>(device);
    if (data == nullptr) return;

    std::vector<reshade::api::resource_view> retired;
    std::unique_lock lock(data->mutex);
    std::erase(data->automatic_final_target_resources, resource.handle);
    std::erase(data->automatic_current_final_target_resources, resource.handle);
    for (auto pair = data->preview_srvs.begin(); pair != data->preview_srvs.end();) {
        if (pair->second.resource.handle != resource.handle) {
            ++pair;
            continue;
        }
        if (pair->second.view.handle != 0u) {
            retired.push_back(pair->second.view);
        }
        pair = data->preview_srvs.erase(pair);
    }
        lock.unlock();
        for (const auto view : retired) {
            device->destroy_resource_view(view);
        }
}

void OnReshadeOverlay(reshade::api::effect_runtime* runtime) {
    if (runtime == nullptr) return;

    auto* device = runtime->get_device();
    auto* data = renodx::utils::data::Get<EffectInsertionDeviceData>(device);
    if (data == nullptr) return;

    const std::lock_guard runtime_lock(data->effect_runtime_mutex);
    if (data->insertion_failed || !data->runtimes.contains(runtime)) return;
    const bool insertion_rendered = data->final_effect_runtimes_pending.erase(runtime) != 0u;
    if (runtime->get_current_back_buffer_index() >= runtime->get_back_buffer_count()) return;
    const auto resource = runtime->get_current_back_buffer();
    const auto output = data->swapchain_rtvs.find(resource.handle);
    if (output == data->swapchain_rtvs.end()) return;
    const auto render_target = output->second.view;

    EffectInsertionMode mode = EffectInsertionMode::automatic;
    std::vector<EffectInsertionTechnique> inserted_techniques;
    {
        const std::shared_lock lock(active_effect_insertion_rule_mutex);
        mode = active_effect_insertion_mode;
        inserted_techniques = active_effect_insertion_techniques;
    }
        const bool render_automatic_mode_fallback =
            mode == EffectInsertionMode::automatic && !insertion_rendered;
        if (!insertion_rendered && !render_automatic_mode_fallback) return;

    std::vector<reshade::api::effect_technique> techniques_to_render;
    if (!insertion_rendered && inserted_techniques.empty()) return;
    runtime->enumerate_techniques(
            nullptr,
            [&techniques_to_render, &inserted_techniques, insertion_rendered](
                    reshade::api::effect_runtime* effect_runtime,
                    reshade::api::effect_technique handle) {
                const EffectInsertionTechnique identifier = {
                        .effect_name = GetEffectTechniqueEffectName(effect_runtime, handle),
                        .technique_name = GetEffectTechniqueName(effect_runtime, handle),
                };
                const bool inserted = std::ranges::any_of(
                        inserted_techniques,
                        [&identifier](const EffectInsertionTechnique& configured) {
                            return configured == identifier
                                   || IsLegacyTruncatedTechnique(configured, identifier);
                        });
                if (insertion_rendered) {
                    if (effect_runtime->get_technique_state(handle) && !inserted) {
                        techniques_to_render.push_back(handle);
                    }
                } else if (inserted && !effect_runtime->get_technique_state(handle)) {
                    // Enabled techniques already ran through ReShade's normal
                    // end-of-frame pass. Explicitly render disabled selected
                    // techniques when no mid-frame insertion completed.
                    techniques_to_render.push_back(handle);
                }
            });
    if (techniques_to_render.empty()) return;

    auto* cmd_list = runtime->get_command_queue()->get_immediate_command_list();
    if (cmd_list == nullptr) return;
    const bool needs_barriers = device->get_api() == reshade::api::device_api::d3d12
                                || device->get_api() == reshade::api::device_api::vulkan;
    if (needs_barriers) {
        const auto state_present = reshade::api::resource_usage::present;
        const auto state_render_target = reshade::api::resource_usage::render_target;
        cmd_list->barrier(1u, &resource, &state_present, &state_render_target);
    }

    struct EffectRenderingScope {
        EffectRenderingScope() { is_rendering_inserted_effects = true; }
        ~EffectRenderingScope() { is_rendering_inserted_effects = false; }
    } effect_rendering_scope;
        try {
            ObserveRenderFaults("final effects", 0u, [&] {
                for (const auto technique : techniques_to_render) {
                    runtime->render_technique(technique, cmd_list, render_target, render_target);
                }
            });
        } catch (const std::exception& error) {
            data->insertion_failed = true;
            reshade::log::message(reshade::log::level::error,
                    std::format("RenoDX Upgrade: disabled insertion after final effects failed: {}", error.what()).c_str());
    }

    if (needs_barriers) {
        const auto state_render_target = reshade::api::resource_usage::render_target;
        const auto state_present = reshade::api::resource_usage::present;
        cmd_list->barrier(1u, &resource, &state_render_target, &state_present);
    }
}

void OnPresent(
        reshade::api::command_queue* queue,
        reshade::api::swapchain* swapchain,
        const reshade::api::rect* source_rect,
        const reshade::api::rect* dest_rect,
        uint32_t dirty_rect_count,
        const reshade::api::rect* dirty_rects) {
    auto* data = renodx::utils::data::Get<EffectInsertionDeviceData>(swapchain->get_device());
    if (data == nullptr) return;

    {
        const std::lock_guard runtime_lock(data->effect_runtime_mutex);
        data->present_in_progress = true;
    }

    bool use_automatic_insertion = false;
    {
        const std::shared_lock lock(active_effect_insertion_rule_mutex);
        use_automatic_insertion = active_effect_insertion_mode == EffectInsertionMode::automatic;
    }
    const std::lock_guard lock(data->mutex);
    if (use_automatic_insertion) {
        const uint32_t current_back_buffer_index = swapchain->get_current_back_buffer_index();
        const uint64_t current_back_buffer_resource = current_back_buffer_index < swapchain->get_back_buffer_count()
                                  ? swapchain->get_back_buffer(current_back_buffer_index).handle
                                  : 0u;
        const uint32_t swapchain_writer_count = static_cast<uint32_t>(
            data->automatic_detector.GetFrameWriterCount(current_back_buffer_resource));
        uint32_t current_swapchain_copy_count = 0u;
        const automatic_detection::SwapchainCopy* matching_copy = nullptr;
        for (const auto& copy : data->automatic_swapchain_copies) {
            if (copy.target_resource != current_back_buffer_resource) continue;
            matching_copy = &copy;
            if (++current_swapchain_copy_count > 1u) break;
        }
        const bool swapchain_mode_learned =
            data->automatic_detector.HasLearnedCandidate();
        const AutomaticOutputMode previous_output_mode = data->automatic_output_mode;
        std::string transition_reason;
        if (data->automatic_output_mode == AutomaticOutputMode::copy) {
            if (current_swapchain_copy_count == 1u) {
                data->automatic_current_final_target_resources = {matching_copy->source_resource};
                if (std::ranges::find(
                            data->automatic_final_target_resources,
                            matching_copy->source_resource)
                        == data->automatic_final_target_resources.end()) {
                    data->automatic_final_target_resources.push_back(matching_copy->source_resource);
                }
            }
            data->automatic_true_output_shader_hash = 0u;
            data->automatic_true_output_resource = current_back_buffer_resource;
            data->automatic_final_target_active = !data->automatic_final_target_resources.empty();
            data->automatic_detector.ClearFrame();
        } else if (swapchain_writer_count == 0u && current_swapchain_copy_count == 1u) {
            data->automatic_output_mode = AutomaticOutputMode::copy;
            transition_reason = std::format(
                "no swapchain draw writer and one swapchain-sized {} to the current backbuffer",
                GetCopyOperationName(matching_copy->operation));
            data->automatic_true_output_shader_hash = 0u;
            data->automatic_true_output_resource = current_back_buffer_resource;
            data->automatic_detector.ClearFrame();
            data->automatic_current_final_target_resources = {matching_copy->source_resource};
            data->automatic_final_target_active = true;
            data->automatic_final_target_resources =
                data->automatic_current_final_target_resources;
        } else if (data->automatic_output_mode == AutomaticOutputMode::swapchain
                || swapchain_mode_learned) {
            data->automatic_output_mode = AutomaticOutputMode::swapchain;
            transition_reason = previous_output_mode == AutomaticOutputMode::swapchain
                                  ? "swapchain mode remained latched"
                                  : "a swapchain writer candidate was learned";
            data->automatic_final_target_active = false;
            data->automatic_true_output_shader_hash = 0u;
            data->automatic_true_output_resource = 0u;
            data->automatic_final_target_resources.clear();
            data->automatic_current_final_target_resources.clear();
            data->automatic_final_target_detector.Reset();
                (void)data->automatic_detector.PromoteFirstFrameCandidate(
                    current_back_buffer_resource,
                    true);
        } else if (swapchain_writer_count == 1u && current_swapchain_copy_count == 0u) {
            const auto writer_iterator = std::ranges::find(
                data->automatic_detector.GetFrameWriters(),
                current_back_buffer_resource,
                &automatic_detection::SwapchainWriter::target_resource);
            if (writer_iterator == data->automatic_detector.GetFrameWriters().end()) {
                data->automatic_detector.ClearFrame();
                return;
            }
            const auto& writer = *writer_iterator;
            data->automatic_true_output_shader_hash = writer.shader_hash;
            data->automatic_true_output_resource = writer.target_resource;
            data->automatic_detector.ClearFrame();
            if (!data->automatic_current_final_target_resources.empty()) {
                data->automatic_output_mode = AutomaticOutputMode::final_target;
                transition_reason = "one swapchain writer sampled a swapchain-sized final target";
                data->automatic_final_target_active = true;
                data->automatic_final_target_resources =
                        data->automatic_current_final_target_resources;
            } else {
                data->automatic_final_target_active = false;
                data->automatic_final_target_resources.clear();
                data->automatic_final_target_detector.Reset();
            }
        } else if (swapchain_writer_count > 1u) {
            data->automatic_output_mode = AutomaticOutputMode::swapchain;
            transition_reason = "multiple draws wrote the current backbuffer";
            data->automatic_final_target_active = false;
            data->automatic_true_output_shader_hash = 0u;
            data->automatic_true_output_resource = 0u;
            data->automatic_final_target_resources.clear();
            data->automatic_current_final_target_resources.clear();
            data->automatic_final_target_detector.Reset();
                (void)data->automatic_detector.PromoteFirstFrameCandidate(
                    current_back_buffer_resource,
                    true);
        } else {
            data->automatic_final_target_active = false;
            data->automatic_true_output_shader_hash = 0u;
            data->automatic_true_output_resource = 0u;
            data->automatic_final_target_resources.clear();
            data->automatic_current_final_target_resources.clear();
            data->automatic_final_target_detector.Reset();
            data->automatic_detector.ClearFrame();
        }

        LogAutomaticOutputModeTransition(
            previous_output_mode,
            data->automatic_output_mode,
            transition_reason.empty() ? "Automatic topology changed" : transition_reason);

                uint64_t mask = 0u;
                if (data->automatic_final_target_active) {
                        for (const auto handle : data->automatic_final_target_resources) {
                            mask |= TargetBit(handle);
                        }
            (void)data->automatic_final_target_detector.PromoteFirstFrameCandidate(
                    0u,
                    true);
        }
                data->final_target_mask.store(mask, std::memory_order_release);
        data->automatic_swapchain_copies.clear();
    }
    std::ranges::fill(data->occurrences, 0u);
    data->rendered = false;
    if (data->capturing) {
        effect_insertion_capture_device = nullptr;
        std::unordered_map<uint32_t, size_t> last_draw_index_by_shader_hash;
        for (size_t draw_index = 0u; draw_index < data->working_draws.size(); ++draw_index) {
            last_draw_index_by_shader_hash[data->working_draws[draw_index].shader_hash] = draw_index;
        }
        std::vector<EffectInsertionDraw> last_draws;
        last_draws.reserve(last_draw_index_by_shader_hash.size());
        for (size_t draw_index = 0u; draw_index < data->working_draws.size(); ++draw_index) {
            auto& draw = data->working_draws[draw_index];
            if (last_draw_index_by_shader_hash[draw.shader_hash] == draw_index) {
                last_draws.push_back(std::move(draw));
            }
        }
        data->captured_draws = std::make_shared<const std::vector<EffectInsertionDraw>>(std::move(last_draws));
        data->captured_frame_truncated = data->working_capture_truncated;
        data->working_draws.clear();
        data->capture_occurrences.clear();
        data->capturing = false;
    } else if (data->capture_requested) {
        data->capture_requested = false;
        data->capturing = true;
        data->working_capture_truncated = false;
        data->capture_draw_index = 0u;
        data->working_draws.clear();
        data->capture_occurrences.clear();
        effect_insertion_capture_device = swapchain->get_device();
    }
}

void OnFinishPresent(
        reshade::api::command_queue* queue,
        reshade::api::swapchain* swapchain) {
    auto* data = renodx::utils::data::Get<EffectInsertionDeviceData>(swapchain->get_device());
    if (data == nullptr) return;

    const std::lock_guard runtime_lock(data->effect_runtime_mutex);
    {
        const std::lock_guard lock(data->mutex);
        // OnPresent promotes and clears the game writers, but ReShade's normal
        // presentation work executes afterward. Discard those late writers at
        // the true presentation boundary so they cannot lead the next frame.
        data->automatic_detector.ClearFrame();
        data->automatic_final_target_detector.ClearFrame();
        data->automatic_swapchain_copies.clear();
    }
    data->present_in_progress = false;
}

void ConfigureSwapchain() {
  renodx::mods::swapchain::use_resource_cloning = true;
  renodx::mods::swapchain::use_auto_cloning = true;
  renodx::mods::swapchain::use_resize_buffer = false;
  // Avoid the compatibility copy-back sequence on D3D12.
  renodx::mods::swapchain::swapchain_proxy_compatibility_mode = false;
  renodx::mods::swapchain::swap_chain_proxy_shaders = {
      {reshade::api::device_api::d3d9, {
          // The destination device, not the D3D9 source, runs the pass.
          .vertex_shader = __swap_chain_proxy_vertex_shader_dx11,
          .pixel_shader = __swap_chain_proxy_pixel_shader_dx11,
      }},
      {reshade::api::device_api::d3d10, {
          .vertex_shader = __proxy_dx10_vs,
          .pixel_shader = __proxy_dx10_ps,
      }},
      {reshade::api::device_api::vulkan, {
          .vertex_shader = __swap_chain_proxy_vertex_shader,
          .pixel_shader = __swap_chain_proxy_pixel_shader,
      }},
      {reshade::api::device_api::d3d11, {
          .vertex_shader = __swap_chain_proxy_vertex_shader_dx11,
          .pixel_shader = __swap_chain_proxy_pixel_shader_dx11,
      }},
      {reshade::api::device_api::d3d12, {
          .vertex_shader = __swap_chain_proxy_vertex_shader_dx12,
          .pixel_shader = __swap_chain_proxy_pixel_shader_dx12,
      }},
  };

  auto* output_setting = AddGlobalSetting(new Setting{
      .key = "OutputFormat",
      .value_type = SettingValueType::INTEGER,
    .default_value = 1.f,
      .label = "Output Format",
      .section = "Swapchain Upgrade",
            .tooltip = "Select the format and color space expected by your output effect. D3D9 uses a D3D11 proxy automatically. Requires restart.",
            .labels = {"None", "scRGB (RGBA16F)", "HDR10 (RGB10A2)"},
  });

    const float output = output_setting->GetValue();
    upgrade_output = output == 1.f || output == 2.f;
    if (!upgrade_output) return;
    renodx::mods::swapchain::SetUseHDR10(output == 2.f);
  renodx::utils::device_proxy::SetIntermediateFormat(
      reshade::api::format::r16g16b16a16_float);

  auto* force_borderless_setting = AddGlobalSetting(new Setting{
      .key = "ForceBorderless",
      .value_type = SettingValueType::BOOLEAN,
      .default_value = 0.f,
      .label = "Force Borderless",
      .section = "Swapchain Upgrade",
      .tooltip = "Removes the game window border when exclusive fullscreen would interfere with the upgraded output.",
  });
  renodx::mods::swapchain::force_borderless =
      force_borderless_setting->GetValue() == 1.f;

  auto* prevent_fullscreen_setting = AddGlobalSetting(new Setting{
      .key = "PreventExclusiveFullscreen",
      .value_type = SettingValueType::BOOLEAN,
      .default_value = 0.f,
      .label = "Prevent Exclusive Fullscreen",
      .section = "Swapchain Upgrade",
      .tooltip = "Virtualizes exclusive fullscreen as borderless fullscreen for output compatibility.",
  });
  renodx::mods::swapchain::prevent_full_screen =
      prevent_fullscreen_setting->GetValue() == 1.f;

  auto* allow_tearing_setting = AddGlobalSetting(new Setting{
      .key = "AllowTearing",
      .value_type = SettingValueType::BOOLEAN,
      .default_value = 1.f,
      .label = "Allow Tearing",
      .section = "Swapchain Upgrade",
      .tooltip = "Adds DXGI tearing support when the swapchain is converted to a flip presentation model.",
  });
  renodx::mods::swapchain::force_screen_tearing =
      allow_tearing_setting->GetValue() == 1.f;

  auto* restore_state_setting = AddGlobalSetting(new Setting{
      .key = "SwapchainProxyRevertState",
      .value_type = SettingValueType::BOOLEAN,
      .default_value = 1.f,
      .label = "Restore Graphics State",
      .section = "Swapchain Upgrade",
      .tooltip = "Restores the game's render targets, pipelines, descriptors, viewport, and scissor after the swapchain proxy pass. Disable only to troubleshoot compatibility or performance issues.",
  });
  renodx::mods::swapchain::swapchain_proxy_revert_state =
      restore_state_setting->GetValue() == 1.f;
}

bool OnCreateDevice(reshade::api::device_api api, [[maybe_unused]] uint32_t& api_version) {
    if (api == reshade::api::device_api::d3d9 && !renodx::utils::device_proxy::UseProxyRequested()) {
        renodx::utils::device_proxy::SetProxyEnabled(true);
        renodx::mods::swapchain::set_color_space = false;
        ApplyFPSLimit(fps_limiter_enabled, fps_limit_value);
        reshade::log::message(reshade::log::level::info, "RenoDX Upgrade: D3D9Ex source, D3D11 presentation proxy enabled.");
    }
    return false;
}

void ConfigureDeviceProxy() {
  auto* source_wait_setting = AddGlobalSetting(new Setting{
      .key = "DeviceProxySourceWaitIdle",
      .value_type = SettingValueType::BOOLEAN,
      .default_value = 0.f,
      .label = "Wait for Source Device",
      .section = "Device Proxy",
      .tooltip = "Waits for the game's device before transferring each frame. Enable only to troubleshoot synchronization issues.",
      .is_visible = []() {
        return renodx::utils::device_proxy::UseProxyRequested();
      },
  });
  renodx::mods::swapchain::device_proxy_wait_idle_source =
      source_wait_setting->GetValue() == 1.f;

  auto* destination_wait_setting = AddGlobalSetting(new Setting{
      .key = "DeviceProxyDestinationWaitIdle",
      .value_type = SettingValueType::BOOLEAN,
      .default_value = 0.f,
      .label = "Wait for Proxy Device",
      .section = "Device Proxy",
      .tooltip = "Waits for the proxy device before presenting each frame. Enable only to troubleshoot synchronization issues.",
      .is_visible = []() {
        return renodx::utils::device_proxy::UseProxyRequested();
      },
  });
  renodx::mods::swapchain::device_proxy_wait_idle_destination =
      destination_wait_setting->GetValue() == 1.f;
}

void ConfigureResourceUpgrades() {
    auto* resource_cloning_setting = AddGlobalSetting(new Setting{
            .key = "UseResourceCloning",
            .value_type = SettingValueType::BOOLEAN,
            .default_value = 1.f,
            .label = "Use Resource Cloning",
            .section = "Resource Upgrades",
            .tooltip = "Creates upgraded resource clones and redirects resource views to them. Disable to upgrade matching resources directly during creation, which may reduce overhead but can be less compatible.",
    });
    const bool use_resource_cloning = resource_cloning_setting->GetValue() == 1.f;

    auto* copy_destinations_setting = AddGlobalSetting(new Setting{
        .key = "Upgrade_CopyDestinations",
        .value_type = SettingValueType::BOOLEAN,
        .default_value = 0.f,
        .label = "Upgrade Copy Destinations",
        .section = "Resource Upgrades",
        .tooltip = "Also upgrades matching copy-destination-only textures so extended values survive resource copies.",
    });
    const auto usage_include = static_cast<reshade::api::resource_usage>(
        static_cast<uint32_t>(reshade::api::resource_usage::render_target)
        | (copy_destinations_setting->GetValue() == 1.f
               ? static_cast<uint32_t>(reshade::api::resource_usage::copy_dest)
               : 0u));

  for (const auto& [name, format] : UPGRADE_TARGETS) {
    auto* setting = AddGlobalSetting(new Setting{
        .key = std::string("Upgrade_") + name,
        .value_type = SettingValueType::INTEGER,
        .default_value = 0.f,
        .label = name,
        .section = "Resource Upgrades",
                .tooltip = "Upgrades matching render targets to RGBA16F using the selected resource upgrade strategy.",
        .labels = {"Off", "Output Size", "Output Aspect Ratio", "Any Size"},
    });

    const float value = setting->GetValue();
    if (value != UPGRADE_TYPE_OUTPUT_SIZE && value != UPGRADE_TYPE_OUTPUT_RATIO && value != UPGRADE_TYPE_ANY_SIZE) continue;

    renodx::mods::swapchain::resource_upgrade_infos.push_back({
        .old_format = format,
        .new_format = reshade::api::format::r16g16b16a16_float,
        .ignore_size = value == UPGRADE_TYPE_ANY_SIZE,
        .use_resource_view_cloning = use_resource_cloning,
        .aspect_ratio = static_cast<float>(
            value == UPGRADE_TYPE_OUTPUT_RATIO
                ? renodx::mods::swapchain::ResourceUpgradeInfo::BACK_BUFFER
                : renodx::mods::swapchain::ResourceUpgradeInfo::ANY),
        .usage_include = usage_include,
        .usage_exclude = reshade::api::resource_usage::depth_stencil,
    });

    std::stringstream message;
    message << "RenoDX Upgrade: enabling " << name << " resource upgrades (mode="
            << value << ")";
    reshade::log::message(
        reshade::log::level::info,
        message.str().c_str());
  }
}

void ConfigureFPSLimiter() {
    AddGlobalSetting(new Setting{
            .key = "FPSLimiterEnabled",
            .binding = &fps_limiter_enabled,
            .value_type = SettingValueType::BOOLEAN,
            .default_value = 0.f,
            .can_reset = false,
            .label = "FPS Limiter",
            .section = "Frame Limiter",
            .tooltip = "Enables the built-in presentation limiter. Device proxy presentation is compensated automatically.",
            .labels = {"Off", "On"},
            .parse = [](float value) {
                ApplyFPSLimit(value, fps_limit_value);
                return value;
            },
    });

    AddGlobalSetting(new Setting{
            .key = "FPSLimit",
            .binding = &fps_limit_value,
            .default_value = 60.f,
            .can_reset = false,
            .label = "FPS Limit",
            .section = "Frame Limiter",
            .tooltip = "Limits the displayed frame rate.",
            .min = 30.f,
            .max = 480.f,
            .is_enabled = []() { return fps_limiter_enabled != 0.f; },
            .parse = [](float value) {
                ApplyFPSLimit(fps_limiter_enabled, value);
                return value;
            },
    });

    settings.push_back(new Setting{
            .value_type = SettingValueType::BUTTON,
            .label = "VRR Limit",
            .section = "Frame Limiter",
            .group = "refresh-rate-presets",
            .tooltip = "Sets the limit to refresh rate * (1 - refresh rate / 3600).",
            .on_change = []() { SetFPSLimitToVRR(); },
    });
    settings.push_back(new Setting{
            .value_type = SettingValueType::BUTTON,
            .label = "1/1 VSync",
            .section = "Frame Limiter",
            .group = "refresh-rate-presets",
            .tooltip = "Sets the limit to the current display refresh rate.",
            .on_change = []() { SetFPSLimitToRefreshRateDivisor(1.f); },
    });
    settings.push_back(new Setting{
            .value_type = SettingValueType::BUTTON,
            .label = "1/2 VSync",
            .section = "Frame Limiter",
            .group = "refresh-rate-presets",
            .tooltip = "Sets the limit to half the current display refresh rate.",
            .on_change = []() { SetFPSLimitToRefreshRateDivisor(2.f); },
    });
    settings.push_back(new Setting{
            .value_type = SettingValueType::BUTTON,
            .label = "1/3 VSync",
            .section = "Frame Limiter",
            .group = "refresh-rate-presets",
            .tooltip = "Sets the limit to one third of the current display refresh rate.",
            .on_change = []() { SetFPSLimitToRefreshRateDivisor(3.f); },
    });
}

void OnInitResourceDevice(reshade::api::device* device) {
    if (!renodx::utils::resource::upgrade::SetUpgradeInfos(
                device,
                renodx::mods::swapchain::resource_upgrade_infos)) {
        reshade::log::message(
                reshade::log::level::error,
                "RenoDX Upgrade: resource tracking unavailable; skipping upgrade rules.");
    }
}

void Initialize() {
  renodx::utils::settings::overlay_title = "RenoDX Upgrade";
  renodx::utils::settings::global_name = "renodx-upgrade";
  renodx::utils::settings::use_presets = false;

  AddStartupNotice();
    ConfigureEffectInsertionFeature();
  ConfigureSwapchain();
    const char* output_name = "off";
    if (upgrade_output) {
        ConfigureDeviceProxy();
        output_name = renodx::mods::swapchain::target_format == reshade::api::format::r16g16b16a16_float ? "scRGB" : "HDR10";
    }
  ConfigureResourceUpgrades();
    ConfigureFPSLimiter();
    reshade::log::message(
            reshade::log::level::info,
            std::format("RenoDX Upgrade: output={} resource_rules={} insertion={} techniques={}",
                                    output_name, renodx::mods::swapchain::resource_upgrade_infos.size(),
                                    effect_insertion_enabled, active_effect_insertion_techniques.size()).c_str());
}

}  // namespace

extern "C" __declspec(dllexport) constexpr const char* NAME = "RenoDX Upgrade";
extern "C" __declspec(dllexport) constexpr const char* DESCRIPTION =
    "Generic resource and swapchain upgrade utility with frame limiter and ReShade insert point";

BOOL APIENTRY DllMain(HMODULE h_module, DWORD reason, LPVOID reserved) {
    using Event = reshade::addon_event;
    const auto insertion_events = [reason] {
        const auto bind = [reason]<Event event>(auto callback) {
            if (reason == DLL_PROCESS_ATTACH) {
                reshade::register_event<event>(callback);
            } else {
                reshade::unregister_event<event>(callback);
            }
        };
        bind.operator()<Event::init_device>(OnInitDevice);
        bind.operator()<Event::destroy_device>(OnDestroyDevice);
        bind.operator()<Event::init_effect_runtime>(OnInitRuntime);
        bind.operator()<Event::destroy_effect_runtime>(OnDestroyRuntime);
        bind.operator()<Event::init_command_list>(OnInitCommandList);
        bind.operator()<Event::destroy_command_list>(OnDestroyCommandList);
        bind.operator()<Event::reset_command_list>(OnResetCommandList);
        bind.operator()<Event::bind_descriptor_tables>(OnBindDescriptorTables);
        bind.operator()<Event::barrier>(OnBarrier);
        bind.operator()<Event::execute_command_list>(OnExecuteCommandList);
        bind.operator()<Event::copy_resource>(OnCopyResource);
        bind.operator()<Event::copy_texture_region>(OnCopyTextureRegion);
        bind.operator()<Event::destroy_swapchain>(OnDestroySwapchain);
        bind.operator()<Event::present>(OnPresent);
        bind.operator()<Event::finish_present>(OnFinishPresent);
        bind.operator()<Event::destroy_resource>(OnDestroyResource);
        bind.operator()<Event::reshade_overlay>(OnReshadeOverlay);
    };
  switch (reason) {
    case DLL_PROCESS_ATTACH:
      if (!reshade::register_addon(h_module)) return FALSE;
            try {
        Initialize();
        initialized = true;
            } catch (const std::exception& error) {
                reshade::log::message(reshade::log::level::error, "RenoDX Upgrade: configuration failed; aborting attach.");
                reshade::log::message(reshade::log::level::error, error.what());
                reshade::unregister_addon(h_module);
                return FALSE;
      }

            renodx::utils::settings::Use(reason, &settings);
            if (effect_insertion_enabled) {
                insertion_events();
                reshade::register_overlay("RenoDX Pipeline Insert", OnRegisterPipelineInsertOverlay);
                renodx::utils::descriptor::trace_descriptor_tables = true;
                renodx::utils::descriptor::Use(reason);
                renodx::utils::pipeline_layout::Use(reason);
                renodx::utils::shader::use_shader_cache = true;
                renodx::utils::shader::Use(reason);
                renodx::utils::state::use_snapshot = true;
                renodx::utils::state::Use(reason);
                renodx::utils::command_action::Register(
                        EffectInsertionCallback{},
                        {
                                .command_types = renodx::utils::command_action::COMMAND_TYPE_DIRECT_DRAW
                                                 | renodx::utils::command_action::COMMAND_TYPE_INDIRECT,
                        });
                renodx::utils::command_action::Register(
                        EffectInsertionDrawCaptureCallback{},
                        {
                                .command_types = renodx::utils::command_action::COMMAND_TYPE_DIRECT_DRAW
                                                 | renodx::utils::command_action::COMMAND_TYPE_INDIRECT,
                        });
                renodx::utils::command_action::Use(reason);
            }
            if (upgrade_output) {
                // Register before the DX9Ex callback, which can consume create_device.
                reshade::register_event<Event::create_device>(OnCreateDevice);
                renodx::utils::device_upgrade::use_dx9ex_upgrade = true;
                renodx::utils::device_proxy::Use(reason);
                renodx::mods::swapchain::Use(reason);
            } else {
                renodx::utils::swapchain::Use(reason);
                if (!renodx::mods::swapchain::resource_upgrade_infos.empty()) {
                    renodx::utils::resource::upgrade::Use(reason);
                    reshade::register_event<Event::init_device>(OnInitResourceDevice);
                }
            }
            reshade::register_event<Event::init_swapchain>(OnInitSwapchain);
      break;
    case DLL_PROCESS_DETACH:
            if (!initialized) break;
            reshade::unregister_event<Event::init_swapchain>(OnInitSwapchain);
            if (upgrade_output) {
                // The swapchain module detaches the proxy only when it was activated.
                const bool proxy_active = renodx::utils::device_proxy::UseProxyRequested();
                renodx::mods::swapchain::Use(reason);
                if (!proxy_active) {
                    renodx::utils::device_proxy::Use(reason);
                }
                reshade::unregister_event<Event::create_device>(OnCreateDevice);
            } else {
                if (!renodx::mods::swapchain::resource_upgrade_infos.empty()) {
                    reshade::unregister_event<Event::init_device>(OnInitResourceDevice);
                    renodx::utils::resource::upgrade::Use(reason);
                }
                renodx::utils::swapchain::Use(reason);
            }
            if (effect_insertion_enabled) {
                reshade::unregister_overlay("RenoDX Pipeline Insert", OnRegisterPipelineInsertOverlay);
                insertion_events();
                renodx::utils::command_action::Unregister(EffectInsertionCallback{});
                renodx::utils::command_action::Unregister(EffectInsertionDrawCaptureCallback{});
                renodx::utils::command_action::Use(reason);
                renodx::utils::state::Use(reason);
                renodx::utils::shader::Use(reason);
                renodx::utils::pipeline_layout::Use(reason);
                renodx::utils::descriptor::Use(reason);
            }
            renodx::utils::settings::Use(reason, &settings);
      reshade::unregister_addon(h_module);
      break;
  }

  return TRUE;
}
