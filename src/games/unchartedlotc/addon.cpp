/*
 * Copyright (C) 2024 Musa Haji
 * Copyright (C) 2024 Carlos Lopez
 * SPDX-License-Identifier: MIT
 */

#define ImTextureID ImU64

#include <algorithm>
#include <array>
#include <cmath>
#include <mutex>
#include <optional>
#include <shared_mutex>
#include <string>
#include <vector>

#include <windows.h>

#include <deps/imgui/imgui.h>
#include <embed/shaders.h>

#include <include/reshade.hpp>
#include "../../mods/shader.hpp"
#include "../../utils/platform.hpp"
#include "../../utils/random.hpp"
#include "../../utils/resource_upgrade.hpp"
#include "../../utils/settings.hpp"
#include "../../utils/swapchain.hpp"
#include "../../utils/windowing.hpp"
#include "./shared.h"

namespace {

ShaderInjectData shader_injection = {};

bool UseCustomToneMap() {
  return shader_injection.tone_map_type == 1.f || shader_injection.tone_map_type == 2.f;
}

renodx::mods::shader::CustomShaders custom_shaders = {__ALL_CUSTOM_SHADERS};

using renodx::utils::settings::Setting;
using renodx::utils::settings::SettingValueType;

constexpr float AUTO_PEAK = 47.f;
Setting* peak_setting = nullptr;
std::optional<float> detected_peak_nits;

struct SleepPrevention {
  std::shared_mutex mutex;
  HWND window = nullptr;
  HANDLE request = INVALID_HANDLE_VALUE;
  bool enabled = true;
  bool focused = false;

  // PowerSetRequest increments a count. Hold one pair only while focused.
  void UpdateLocked() {
    const bool active = enabled && focused && window != nullptr && GetForegroundWindow() == window && !IsIconic(window);
    if (active == (request != INVALID_HANDLE_VALUE)) return;
    if (!active) {
      PowerClearRequest(request, PowerRequestDisplayRequired);
      PowerClearRequest(request, PowerRequestSystemRequired);
      CloseHandle(request);
      request = INVALID_HANDLE_VALUE;
      return;
    }

    wchar_t reason[] = L"Uncharted is active, including during cutscenes.";
    REASON_CONTEXT context = {};
    context.Version = POWER_REQUEST_CONTEXT_VERSION;
    context.Flags = POWER_REQUEST_CONTEXT_SIMPLE_STRING;
    context.Reason.SimpleReasonString = reason;
    HANDLE handle = PowerCreateRequest(&context);
    if (handle == INVALID_HANDLE_VALUE) return;
    if (PowerSetRequest(handle, PowerRequestSystemRequired)) {
      if (PowerSetRequest(handle, PowerRequestDisplayRequired)) {
        request = handle;
        return;
      }
      PowerClearRequest(handle, PowerRequestSystemRequired);
    }
    CloseHandle(handle);
  }
} sleep_prevention;

void StopSleepPrevention(HWND window) {
  const std::unique_lock lock(sleep_prevention.mutex);
  if (sleep_prevention.window == nullptr || (window != nullptr && window != sleep_prevention.window)) return;
  sleep_prevention.focused = false;
  sleep_prevention.UpdateLocked();
  renodx::utils::windowing::UnhookSwapchainWindowProc(sleep_prevention.window);
  sleep_prevention.window = nullptr;
}

bool OnWindowMessage(HWND window, UINT message, WPARAM wparam, LPARAM, LRESULT*, void*) {
  if (message == WM_DESTROY) {
    StopSleepPrevention(window);
    return false;
  }
  if (message != WM_SETFOCUS && message != WM_KILLFOCUS && message != WM_ACTIVATE && message != WM_SIZE) return false;
  const std::unique_lock lock(sleep_prevention.mutex);
  if (window != sleep_prevention.window) return false;
  sleep_prevention.focused = message != WM_KILLFOCUS && GetFocus() == window
                             && !(message == WM_ACTIVATE && LOWORD(wparam) == WA_INACTIVE)
                             && !(message == WM_SIZE && wparam == SIZE_MINIMIZED);
  sleep_prevention.UpdateLocked();
  return false;
}

void OnDestroySwapchain(reshade::api::swapchain* swapchain, bool resize) {
  if (resize) return;
  if (auto* window = static_cast<HWND>(swapchain->get_hwnd()); window != nullptr) {
    StopSleepPrevention(window);
  }
}

float prevent_sleep = 1.f;
float upgrade_resources = 1.f;
float settings_mode = 0.f;

renodx::utils::settings::Settings settings = [] {
  const auto is_advanced = [] { return settings_mode >= 1.f; };
  const auto prism_enabled = [] { return shader_injection.tone_map_type == 2.f; };
  const auto grade = [prism_enabled, is_advanced](const char* key, float* binding, const char* label, float default_value = 50.f) {
    return new Setting{
        .key = key,
        .binding = binding,
        .default_value = default_value,
        .label = label,
        .section = "Color Grading",
        .is_enabled = prism_enabled,
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = is_advanced,
    };
  };
  const auto gamut = [prism_enabled, is_advanced](const char* key, float* binding, const char* label, float default_value) {
    return new Setting{
        .key = key,
        .binding = binding,
        .value_type = SettingValueType::INTEGER,
        .default_value = default_value,
        .label = label,
        .section = "Tone Mapper",
        .labels = {"BT.709", "Display P3", "BT.2020"},
        .is_enabled = prism_enabled,
        .is_visible = is_advanced,
    };
  };
  return renodx::utils::settings::Settings{
      new Setting{
          .key = "SettingsMode",
          .binding = &settings_mode,
          .value_type = SettingValueType::INTEGER,
          .default_value = 0.f,
          .can_reset = false,
          .label = "Settings Mode",
          .labels = {"Simple", "Advanced"},
          .is_global = true,
      },
      new Setting{
          .key = "ToneMapType",
          .binding = &shader_injection.tone_map_type,
          .value_type = SettingValueType::INTEGER,
          .default_value = 2.f,
          .label = "Tone Mapper",
          .section = "Tone Mapper",
          .tooltip = "Enable HDR in-game. Vanilla+ extends the native filmic curve.",
          .labels = {"Vanilla", "Vanilla+", "Prism"},
      },
      peak_setting = new Setting{
          .key = "ToneMapPeakNits",
          .binding = &shader_injection.peak_white_nits,
          .default_value = AUTO_PEAK,
          .label = "Peak Brightness",
          .section = "Tone Mapper",
          .tooltip = "Sets the peak white in nits. Auto uses the detected display peak.",
          .min = AUTO_PEAK,
          .max = 10000.f,
          .is_enabled = UseCustomToneMap,
          .parse = [](float value) {
            if (value != AUTO_PEAK) {
              peak_setting->format = "%.0f";
              return value;
            }
            peak_setting->format = "Auto";
            if (detected_peak_nits.has_value()) {
              peak_setting->format = "Auto (" + std::to_string(static_cast<int>(*detected_peak_nits + 0.5f)) + " nits)";
            }
            return detected_peak_nits.value_or(1000.f);
          },
          .on_change = [] {
            if (peak_setting->value > AUTO_PEAK && peak_setting->value < 48.f) {
              peak_setting->value = (peak_setting->value < 47.5f ? AUTO_PEAK : 48.f);
            }
          },
          .is_logarithmic = true,
      },
      new Setting{
          .key = "ToneMapGameNits",
          .binding = &shader_injection.diffuse_white_nits,
          .default_value = 203.f,
          .label = "Game Brightness",
          .section = "Tone Mapper",
          .min = 48.f,
          .max = 500.f,
          .is_enabled = UseCustomToneMap,
      },
      new Setting{
          .key = "ToneMapUINits",
          .binding = &shader_injection.graphics_white_nits,
          .default_value = 203.f,
          .label = "UI Brightness",
          .section = "Tone Mapper",
          .tooltip = "Sets the brightness of UI and HUD elements in nits.",
          .min = 48.f,
          .max = 500.f,
          .is_enabled = UseCustomToneMap,
      },
      gamut("PrismInputGamut", &shader_injection.input_gamut, "Input Gamut Conditioning", 0.f),
        // Prism runs only in native HDR. SDR bypasses it and stays BT.709.
        gamut("PrismTargetGamut", &shader_injection.target_gamut, "Output Gamut Target", 1.f),
        new Setting{
          .key = "ColorGradeAttenuation",
          .binding = &shader_injection.attenuation,
          .default_value = 50.f,
          .label = "Attenuation",
          .section = "Tone Mapper",
          .is_enabled = prism_enabled,
          .parse = [](float value) { return value * 0.01f; },
          .is_visible = is_advanced,
        },
        new Setting{
          .key = "ColorGradeExposure",
          .binding = &shader_injection.exposure,
          .default_value = 1.f,
          .label = "Exposure",
          .section = "Color Grading",
          .max = 2.f,
          .format = "%.2f",
          .is_enabled = prism_enabled,
          .is_visible = is_advanced,
      },
      grade("ColorGradeHighlights", &shader_injection.highlights, "Highlight Intensity"),
      grade("ColorGradeHighlightContrast", &shader_injection.highlight_definition, "Highlight Definition"),
      grade("ColorGradeContrast", &shader_injection.contrast, "Contrast"),
        grade("ColorGradeShadowContrast", &shader_injection.shadow_softness, "Shadow Softness", 40.f),
        grade("ColorGradeShadows", &shader_injection.shadows, "Shadow Brightness", 35.f),
        new Setting{
          .key = "ColorGradeFlare",
          .binding = &shader_injection.deep_shadow,
          .default_value = 26.f,
          .label = "Deep Shadow",
          .section = "Color Grading",
          .is_enabled = prism_enabled,
          .parse = [](float value) { return std::pow(std::clamp(value * 0.01f, 0.f, 1.f), 5.f); },
          .is_visible = is_advanced,
        },
      grade("ColorGradeSaturation", &shader_injection.saturation, "Saturation"),
      grade("ColorGradeHighlightSaturation", &shader_injection.highlight_saturation, "Highlight Saturation"),
        new Setting{
          .key = "BloomMode",
          .binding = &shader_injection.bloom_mode,
          .value_type = SettingValueType::INTEGER,
          .default_value = 0.f,
          .label = "Bloom",
          .section = "Effects",
          .tooltip = "Energy Conserving blends the scene with a threshold-free blur instead of adding light.",
          .labels = {"Vanilla", "Energy Conserving"},
          .is_visible = is_advanced,
        },
        new Setting{
          .key = "BloomStrength",
          .binding = &shader_injection.bloom_strength,
          .default_value = 100.f,
          .label = "Bloom Strength",
          .section = "Effects",
          .tooltip = "0% disables bloom. 100% uses the original Vanilla strength or a 10% scene blend in Energy Conserving mode.",
          .max = 200.f,
          .format = "%.0f%%",
          .parse = [](float value) { return value * 0.01f; },
          .is_visible = is_advanced,
        },
      new Setting{
          .key = "FilmGrainMode",
          .binding = &shader_injection.film_grain_mode,
          .value_type = SettingValueType::INTEGER,
          .default_value = 0.f,
          .label = "Film Grain",
          .section = "Effects",
            .tooltip = "Replace the game's film grain with user-controlled RenoDX perceptual grain.",
          .labels = {"Vanilla", "RenoDX"},
          .is_visible = is_advanced,
      },
          new Setting{
            .key = "FilmGrainStrength",
            .binding = &shader_injection.film_grain_strength,
            .default_value = 50.f,
            .label = "Film Grain Strength",
            .section = "Effects",
            .tooltip = "Controls RenoDX perceptual film grain. Zero disables it.",
            .max = 100.f,
            .format = "%.0f%%",
            .is_enabled = [] { return shader_injection.film_grain_mode == 1.f; },
            .parse = [](float value) { return value * 0.01f; },
            .is_visible = is_advanced,
          },
      new Setting{
          .key = "UpgradeResources",
          .binding = &upgrade_resources,
          .value_type = SettingValueType::INTEGER,
          .default_value = 1.f,
          .label = "Resource Upgrade",
          .section = "Utility",
          .tooltip = "Upgrade full-resolution render resources for improved precision. Requires a game restart; does not change the swapchain.",
          .labels = {"Off (Vanilla)", "On"},
          .is_visible = is_advanced,
        },
        new Setting{
          .key = "PreventSleep",
          .binding = &prevent_sleep,
          .value_type = SettingValueType::INTEGER,
          .default_value = 1.f,
          .label = "Prevent Sleep",
          .section = "Utility",
          .tooltip = "Keeps the display and PC awake only while the game window has focus.",
          .labels = {"Off (Vanilla)", "On"},
          .parse = [](float value) {
            const std::unique_lock lock(sleep_prevention.mutex);
            sleep_prevention.enabled = value != 0.f;
            sleep_prevention.UpdateLocked();
            return value;
          },
          .is_visible = is_advanced,
      },
          new Setting{
            .value_type = SettingValueType::BUTTON,
            .label = "Reset All",
            .section = "Options",
            .group = "button-line-2",
            .on_change = [] { renodx::utils::settings::ResetSettings(); },
          },
          new Setting{
            .value_type = SettingValueType::BUTTON,
            .label = "RenoDX Discord",
            .section = "Links",
            .group = "button-line-3",
            .tint = 0x5865F2,
            .on_change = [] { renodx::utils::platform::Launch("https://discord.gg/QgXDCfccRy"); },
          },
          new Setting{
            .value_type = SettingValueType::BUTTON,
            .label = "More RenoDX Mods",
            .section = "Links",
            .group = "button-line-3",
            .on_change = [] { renodx::utils::platform::Launch("https://github.com/clshortfuse/renodx/wiki/Mods"); },
          },
          new Setting{
            .value_type = SettingValueType::BUTTON,
            .label = "Github",
            .section = "Links",
            .group = "button-line-3",
            .on_change = [] { renodx::utils::platform::Launch("https://github.com/clshortfuse/renodx"); },
          },
          new Setting{
            .value_type = SettingValueType::BUTTON,
            .label = "Donate (Ko-fi)",
            .section = "Links",
            .group = "button-line-3",
            .on_change = [] { renodx::utils::platform::Launch("https://ko-fi.com/kickfister"); },
          },
  };
}();

void OnPresetOff() {
  renodx::utils::settings::UpdateSettings({{"ToneMapType", 0.f}, {"BloomMode", 0.f}, {"BloomStrength", 100.f}, {"FilmGrainMode", 0.f}});
}

void OnInitDevice(reshade::api::device* device) {
  if (device->get_api() != reshade::api::device_api::d3d12) return;
  if (upgrade_resources == 0.f) return;

  const auto required_usage = reshade::api::resource_usage::render_target
                              | reshade::api::resource_usage::unordered_access
                              | reshade::api::resource_usage::shader_resource;
  const auto new_format = (device->check_format_support(reshade::api::format::r9g9b9e5, required_usage)
                               ? reshade::api::format::r9g9b9e5
                               : reshade::api::format::r16g16b16a16_float);
  std::vector<renodx::utils::resource::ResourceUpgradeInfo> upgrades = {{
      .old_format = reshade::api::format::r11g11b10_float,
      .new_format = new_format,
      .use_resource_view_cloning = true,
      .view_upgrades = (new_format == reshade::api::format::r9g9b9e5
                            ? renodx::utils::resource::VIEW_UPGRADES_R9G9B9E5
                            : renodx::utils::resource::VIEW_UPGRADES_RGBA16F),
      .dimensions = {
          .width = renodx::utils::resource::ResourceUpgradeInfo::BACK_BUFFER,
          .height = renodx::utils::resource::ResourceUpgradeInfo::BACK_BUFFER,
          .depth = 1,
      },
  }};
  renodx::utils::resource::upgrade::SetUpgradeInfos(device, upgrades);
}

void OnInitSwapchain(reshade::api::swapchain* swapchain, bool) {
  shader_injection.hdr_output = swapchain->get_color_space() == reshade::api::color_space::hdr10_st2084 ? 1.f : 0.f;
  detected_peak_nits = renodx::utils::swapchain::GetPeakNits(swapchain);
  shader_injection.peak_white_nits = peak_setting->parse(peak_setting->GetValue());

  HWND window = static_cast<HWND>(swapchain->get_hwnd());
  if (window == nullptr) return;
  const std::unique_lock lock(sleep_prevention.mutex);
  if (sleep_prevention.window != nullptr && sleep_prevention.window != window) return;
  if (!renodx::utils::windowing::HookSwapchainWindowProc(window, OnWindowMessage)) return;
  sleep_prevention.window = window;
  // Swapchain initialization can run on a different thread from the window.
  GUITHREADINFO info = {.cbSize = sizeof(GUITHREADINFO)};
  sleep_prevention.focused = GetGUIThreadInfo(GetWindowThreadProcessId(window, nullptr), &info) && info.hwndFocus == window;
  sleep_prevention.UpdateLocked();
}

}  // namespace

extern "C" __declspec(dllexport) constexpr const char* NAME = "RenoDX";
extern "C" __declspec(dllexport) constexpr const char* DESCRIPTION = "RenoDX for Uncharted: Legacy of Thieves Collection";

BOOL APIENTRY DllMain(HMODULE h_module, DWORD fdw_reason, LPVOID lpv_reserved) {
  switch (fdw_reason) {
    case DLL_PROCESS_ATTACH:
      if (!reshade::register_addon(h_module)) return FALSE;
      // PS_ApplyHdrCode's embedded root signature has no injection CBV. Root 3
      // is four constants at b0/space1; only X is used by the native shader.
      custom_shaders.at(0x545B3706).on_draw = [](reshade::api::command_list* cmd_list) {
        if (cmd_list->get_device()->get_api() != reshade::api::device_api::d3d12) return true;
        const float gamut = shader_injection.tone_map_type == 2.f ? shader_injection.target_gamut : 0.f;
        const std::array values = {
            shader_injection.graphics_white_nits,
            shader_injection.peak_white_nits,
            UseCustomToneMap() && shader_injection.hdr_output != 0.f ? gamut + 1.f : 0.f,
        };
        reinterpret_cast<ID3D12GraphicsCommandList*>(cmd_list->get_native())->SetGraphicsRoot32BitConstants(3, 3, values.data(), 1);
        return true;
      };
      renodx::mods::shader::use_root_signature_cbv = true;
      renodx::mods::shader::force_pipeline_cloning = true;
      // Post-composite and HDR output already use root constants at b1/space0 and b0/space1.
      renodx::mods::shader::allow_multiple_push_constants = true;
      renodx::mods::shader::expected_constant_buffer_space = 50;
      renodx::mods::shader::expected_constant_buffer_index = 13;
      reshade::register_event<reshade::addon_event::init_swapchain>(OnInitSwapchain);
      reshade::register_event<reshade::addon_event::destroy_swapchain>(OnDestroySwapchain);
      renodx::utils::resource::upgrade::use_resource_cloning_dx12_only = true;
      renodx::utils::resource::upgrade::Use(DLL_PROCESS_ATTACH);
      reshade::register_event<reshade::addon_event::init_device>(OnInitDevice);
      break;
    case DLL_PROCESS_DETACH:
      reshade::unregister_event<reshade::addon_event::init_device>(OnInitDevice);
      renodx::utils::resource::upgrade::Use(DLL_PROCESS_DETACH);
      reshade::unregister_event<reshade::addon_event::destroy_swapchain>(OnDestroySwapchain);
      reshade::unregister_event<reshade::addon_event::init_swapchain>(OnInitSwapchain);
      if (lpv_reserved == nullptr) {
        StopSleepPrevention(nullptr);
      }
      reshade::unregister_addon(h_module);
      break;
  }

  renodx::utils::settings::Use(fdw_reason, &settings, &OnPresetOff);
  renodx::utils::random::Use(fdw_reason, {&shader_injection.film_grain_seed});
  renodx::mods::shader::Use(fdw_reason, custom_shaders, &shader_injection);

  return TRUE;
}