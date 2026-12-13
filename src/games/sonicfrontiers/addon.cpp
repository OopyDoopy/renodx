/*
 * Copyright (C) 2023 Carlos Lopez
 * SPDX-License-Identifier: MIT
 */

#define ImTextureID ImU64

#define DEBUG_LEVEL_0

#include <atomic>
#include <bit>
#include <chrono>
#include <cstdint>
#include <mutex>
#include <optional>
#include <random>
#include <string>
#include <vector>

#include <Windows.h>
#include <d3d11_1.h>
#include <wrl/client.h>

#include <deps/imgui/imgui.h>
#include <include/reshade.hpp>

#include "../../mods/shader.hpp"
#include "../../mods/swapchain.hpp"
#include "../../utils/data.hpp"
#include "../../utils/resource_upgrade.hpp"
#include "../../utils/settings.hpp"
#include "../../utils/swapchain.hpp"
#include "./shared.h"

#include <embed/shaders.h>

namespace {

ShaderInjectData shader_injection;

float output_mode = 0.f;
float current_settings_mode = 0.f;
float developer_mode_enabled = 0.f;

renodx::utils::settings::Setting* output_mode_setting = nullptr;
renodx::utils::settings::Setting* tone_map_peak_nits_setting = nullptr;
renodx::utils::settings::Setting* tone_map_game_nits_setting = nullptr;
renodx::utils::settings::Setting* tone_map_ui_nits_setting = nullptr;
reshade::api::swapchain* tracked_swapchain = nullptr;
std::optional<reshade::api::color_space> next_color_space;
std::optional<bool> windows_hdr_enabled = std::nullopt;
std::optional<float> detected_peak_nits;

bool IsHDREnabled();

void HandleOutputModeChange() {
  const bool is_hdr = IsHDREnabled();
  next_color_space = is_hdr ? reshade::api::color_space::hdr10_st2084 : reshade::api::color_space::srgb_nonlinear;
  if (is_hdr) {
    RENODX_SWAP_CHAIN_OUTPUT_PRESET = 1.f;
    RENODX_PEAK_WHITE_NITS = tone_map_peak_nits_setting->parse(tone_map_peak_nits_setting->GetValue());
    RENODX_DIFFUSE_WHITE_NITS = tone_map_game_nits_setting->GetValue();
    RENODX_GRAPHICS_WHITE_NITS = tone_map_ui_nits_setting->GetValue();
  } else {
    RENODX_SWAP_CHAIN_OUTPUT_PRESET = 0.f;
    RENODX_PEAK_WHITE_NITS = 1.f;
    RENODX_DIFFUSE_WHITE_NITS = 1.f;
    RENODX_GRAPHICS_WHITE_NITS = 1.f;
  }
}

bool IsAutoOutputMode() {
  return output_mode_setting != nullptr && output_mode_setting->GetValue() == 0.f;
}

bool IsHDREnabled() {
  if (output_mode_setting == nullptr) {
    return RENODX_SWAP_CHAIN_OUTPUT_PRESET == 1.f;
  }

  const float selected_output_mode = output_mode_setting->GetValue();
  return selected_output_mode == 2.f
         || (selected_output_mode == 0.f && windows_hdr_enabled.value_or(false));
}

bool UpdateWindowsHDRState(reshade::api::swapchain* swapchain) {
  if (!IsAutoOutputMode() || swapchain == nullptr) return false;

  const auto display_info = renodx::utils::swapchain::GetDisplayInfo(swapchain);
  const bool is_hdr = display_info.hdr_supported && display_info.hdr_enabled;
  if (windows_hdr_enabled.has_value() && windows_hdr_enabled.value() == is_hdr) {
    return false;
  }

  windows_hdr_enabled = is_hdr;
  return true;
}

bool IsDeveloperMenuVisible() {
  return developer_mode_enabled != 0.f
         && current_settings_mode >= 2.f;
}

float SetSDR();

float SetHDR();

using Microsoft::WRL::ComPtr;

struct __declspec(uuid("1fc4e137-ac5a-4878-8938-758aa4f353c6")) BlurCamera {
  ComPtr<ID3D11Buffer> rows;
  ComPtr<ID3D11ShaderResourceView> view;
  std::atomic_bool captured = false;
};

void OnInitDevice(reshade::api::device* device) {
  if (device->get_api() != reshade::api::device_api::d3d11) return;
  auto* camera = device->create_private_data<BlurCamera>();
  auto* native = std::bit_cast<ID3D11Device*>(static_cast<std::uintptr_t>(device->get_native()));
  // cbWorld c22..c34: inverse VP, previous VP, UV reprojection and jitter.
  D3D11_BUFFER_DESC desc = {};
  desc.ByteWidth = 13 * 16;
  desc.BindFlags = D3D11_BIND_SHADER_RESOURCE;
  if (FAILED(native->CreateBuffer(&desc, nullptr, &camera->rows))) return;
  D3D11_SHADER_RESOURCE_VIEW_DESC srv = {};
  srv.Format = DXGI_FORMAT_R32G32B32A32_FLOAT;
  srv.ViewDimension = D3D11_SRV_DIMENSION_BUFFER;
  srv.Buffer.NumElements = 13;
  native->CreateShaderResourceView(camera->rows.Get(), &srv, &camera->view);
}

void OnDestroyDevice(reshade::api::device* device) {
  if (device->get_api() == reshade::api::device_api::d3d11) device->destroy_private_data<BlurCamera>();
}

bool CaptureBlurCamera(reshade::api::command_list* cmd_list) {
  if (CUSTOM_MOTION_BLUR_MODE != 2.f) return true;
  auto* camera = cmd_list->get_device()->get_private_data<BlurCamera>();
  if (camera == nullptr || camera->view.Get() == nullptr) return true;
  auto* context = std::bit_cast<ID3D11DeviceContext*>(static_cast<std::uintptr_t>(cmd_list->get_native()));
  ComPtr<ID3D11Buffer> world;
  ComPtr<ID3D11DeviceContext1> context1;
  UINT first = 0;
  UINT count = 0;
  if (SUCCEEDED(context->QueryInterface(IID_PPV_ARGS(&context1)))) {
    context1->PSGetConstantBuffers1(0, 1, &world, &first, &count);
    if (count < 35) return true;
  } else {
    context->PSGetConstantBuffers(0, 1, &world);
  }
  if (world.Get() == nullptr) return true;
  D3D11_BUFFER_DESC desc;
  world->GetDesc(&desc);
  const D3D11_BOX region = {(first + 22) * 16, 0, 0, (first + 35) * 16, 1, 1};
  if (desc.ByteWidth < region.right) return true;
  context->CopySubresourceRegion(camera->rows.Get(), 0, 0, 0, 0, world.Get(), 0, &region);
  camera->captured = true;
  return true;
}

thread_local ComPtr<ID3D11ShaderResourceView> previous_blur_srv;
thread_local bool blur_camera_bound = false;

const auto CUSTOM_SHADERS = [] {
  renodx::mods::shader::CustomShaders shaders = {__CUSTOM_SHADER_ENTRIES};
  for (auto& [hash, shader] : shaders) {
    switch (hash) {
      case 0x48593727u: case 0x4EF4F181u: case 0x5ECE6735u: case 0x65FBB96Cu:
      case 0x7D748CC2u: case 0x94D231AAu: case 0xC8F8A8DAu: case 0xDD479642u:
        break;  // TAA uses a different constant layout.
      case 0x5B61878Cu:
      case 0xB7A0C073u:
        shader.on_draw = [](reshade::api::command_list* cmd_list) {
          if (CUSTOM_MOTION_BLUR_MODE != 2.f) return true;
          auto* camera = cmd_list->get_device()->get_private_data<BlurCamera>();
          if (camera == nullptr) return true;
          auto* context = std::bit_cast<ID3D11DeviceContext*>(static_cast<std::uintptr_t>(cmd_list->get_native()));
          context->PSGetShaderResources(4, 1, &previous_blur_srv);
          auto* view = camera->captured ? camera->view.Get() : nullptr;
          context->PSSetShaderResources(4, 1, &view);
          blur_camera_bound = true;
          return true;
        };
        shader.on_drawn = [](reshade::api::command_list* cmd_list) {
          if (!blur_camera_bound) return;
          auto* context = std::bit_cast<ID3D11DeviceContext*>(static_cast<std::uintptr_t>(cmd_list->get_native()));
          context->PSSetShaderResources(4, 1, previous_blur_srv.GetAddressOf());
          previous_blur_srv.Reset();
          blur_camera_bound = false;
        };
        break;
      default:
        shader.on_draw = CaptureBlurCamera;
        break;
    }
  }
  return shaders;
}();

const std::unordered_map<std::string, float> FANTASY_HDR_VALUES = {
  {"ToneMapCurve", 0.f},
    {"ColorGradeExposure", 0.70f},
    {"ColorGradeHighlights", 74.f},
    {"ColorGradeShadows", 53.f},
    {"ColorGradeContrast", 50.f},
    {"ColorGradeSaturation", 62.f},
    {"ColorGradeHighlightSaturation", 50.f},
    {"ColorGradeBlowout", 58.f},
    {"ColorGradeFlare", 72.f},
    {"SceneGradeLutStrength", 95.f},
    {"FxChromaticAberration", 0.f},
    {"FxSunShafts", 52.f},
};

const std::unordered_map<std::string, float> FILMIC_HDR_VALUES = {
  {"ToneMapCurve", 0.f},
    {"ColorGradeExposure", 1.15f},
    {"ColorGradeHighlights", 66.f},
    {"ColorGradeShadows", 55.f},
    {"ColorGradeContrast", 50.f},
    {"ColorGradeSaturation", 55.f},
    {"ColorGradeHighlightSaturation", 50.f},
    {"ColorGradeBlowout", 75.f},
    {"ColorGradeFlare", 86.f},
    {"FxBloom", 60.f},
    {"FxSunShafts", 36.f},
};

const std::unordered_map<std::string, float> VANILLA_SDR_VALUES = {
    {"ToneMapType", 0.f},
    {"ToneMapPeakNits", 80.f},
    {"ToneMapGameNits", 80.f},
    {"ToneMapUINits", 80.f},
};

const std::unordered_map<std::string, float> VANILLA_PLUS_SDR_VALUES = {
  {"ToneMapType", 1.f},
  {"ToneMapCurve", 1.f},
    {"ToneMapPeakNits", 80.f},
    {"ToneMapGameNits", 80.f},
    {"ToneMapUINits", 80.f},
    {"ColorGradeHighlights", 70.f},
    {"ColorGradeContrast", 60.f},
    {"ColorGradeSaturation", 54.f},
    {"ColorGradeBlowout", 50.f},
    {"FxSunShafts", 44.f},
};

renodx::utils::settings::Settings settings = {

    new renodx::utils::settings::Setting{
        .key = "SettingsMode",
        .binding = &current_settings_mode,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 0.f,
        .can_reset = false,
        .label = "Settings Mode",
        .labels = {"Simple", "Advanced", "Developer"},
        .is_global = true,
    },
    new renodx::utils::settings::Setting{
        .key = "SonicFrontiersDeveloperMode",
        .binding = &developer_mode_enabled,
        .value_type = renodx::utils::settings::SettingValueType::BOOLEAN,
        .default_value = 0.f,
        .can_reset = false,
        .label = "Developer Mode",
        .is_global = true,
        .is_visible = []() { return false; },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "This menu is truly advanced and should be ignored by most people",
        .section = "Warning",
        .tint = 0xFF0000,
        .is_visible = []() { return IsDeveloperMenuVisible(); },
    },
    output_mode_setting = new renodx::utils::settings::Setting{
        .key = "OutputMode",
        .binding = &output_mode,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 0.f,
        .can_reset = false,
        .label = "Output Mode",
        .section = "Output",
        .tooltip = "Auto will match system state. SDR and HDR can be selected manually.",
        .labels = {"Auto", "SDR", "HDR"},
        .on_change_value = [](float, float current_value) {
          if (current_value == 0.f) {
            windows_hdr_enabled = std::nullopt;
          }
          HandleOutputModeChange(); },
        .is_global = true,
        .is_visible = []() { return settings[0]->GetValue() >= 1; }},
    new renodx::utils::settings::Setting{
        .key = "OutputEncoding",
        .binding = &RENODX_SDR_ENCODING,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 1.f,
        .label = "Output Encoding",
        .section = "Output",
        .tooltip = "This should match the gamma target used by your display. If unsure, 2.2 is probably correct.",
        .labels = {"sRGB", "2.2", "2.4"},
        .is_global = true,
        .is_visible = []() { return !IsHDREnabled(); },
    },
    new renodx::utils::settings::Setting{
        .key = "ToneMapType",
        .binding = &RENODX_TONE_MAP_TYPE,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 1.f,
        .can_reset = true,
        .label = "Tone Mapper",
        .section = "Tone Mapping",
        .tooltip = "Vanilla preserves the original composite. Prism extends the game curve and enables tone mapping and grading controls.",
        .labels = {"Vanilla", "Prism"},
        .parse = [](float value) { return value; },
        .is_visible = []() { return settings[0]->GetValue() >= 1; },
    },
    new renodx::utils::settings::Setting{
        .key = "ToneMapCurve",
        .binding = &CUSTOM_TONE_MAP_MODE,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 1.f,
        .label = "Tone Map Mode",
        .section = "Tone Mapping",
        .tooltip = "Vanilla+ extends the game curves in BT.709. Retuned and Custom use Prism with Reinhard. Retuned adds a base exposure, contrast and deep shadow adjustment.",
        .labels = {"Retuned", "Vanilla+", "Custom"},
        .is_visible = []() { return RENODX_TONE_MAP_TYPE != 0.f; },
    },
    new renodx::utils::settings::Setting{
      .key = "ShowToneMapMode",
      .binding = &CUSTOM_SHOW_TONE_MAP_MODE,
      .value_type = renodx::utils::settings::SettingValueType::BOOLEAN,
      .default_value = 0.f,
      .label = "Show Game Tonemap Mode",
      .section = "Tone Mapping",
      .tooltip = "Show the game's active curve and whether the shader selects it at runtime or uses a fixed mode.",
      .is_visible = []() { return IsDeveloperMenuVisible(); },
    },
    tone_map_peak_nits_setting = new renodx::utils::settings::Setting{
        .key = "ToneMapPeakNits",
        .binding = &RENODX_PEAK_WHITE_NITS,
        .default_value = 47.f,
        .can_reset = true,
        .label = "Peak Brightness",
        .section = "Tone Mapping",
        .tooltip = "Sets the peak white in nits. Auto uses the detected display peak.",
        .min = 47.f,
        .max = 10000.f,
        .is_enabled = &IsHDREnabled,
        .parse = [](float value) {
          if (value == 47.f && detected_peak_nits.has_value()) {
            tone_map_peak_nits_setting->format =
                "Auto (" + std::to_string(static_cast<int>(*detected_peak_nits + 0.5f)) + " nits)";
          } else {
            tone_map_peak_nits_setting->format = (value == 47.f ? "Auto" : "%.0f");
          }
          return (value == 47.f ? detected_peak_nits.value_or(1000.f) : value);
        },
        .on_change = []() {
          auto* setting = tone_map_peak_nits_setting;
          if (setting->value > 47.f && setting->value < 48.f) {
            setting->value = (setting->value < 47.5f ? 47.f : 48.f);
          }
        },
        .is_visible = &IsHDREnabled,
        .is_logarithmic = true,
        //.is_visible = []() { return settings[1]->GetValue() == 1; },
    },
    tone_map_game_nits_setting = new renodx::utils::settings::Setting{
        .key = "ToneMapGameNits",
        .binding = &RENODX_DIFFUSE_WHITE_NITS,
        .default_value = 203.f,
        .label = "Game Brightness",
        .section = "Tone Mapping",
        .tooltip = "Sets the value of 100% white in nits",
        .min = 48.f,
        .max = 500.f,
        .is_enabled = &IsHDREnabled,
        .is_visible = &IsHDREnabled,
        //.is_visible = []() { return settings[1]->GetValue() == 1; },
    },
    tone_map_ui_nits_setting = new renodx::utils::settings::Setting{
        .key = "ToneMapUINits",
        .binding = &RENODX_GRAPHICS_WHITE_NITS,
        .default_value = 203.f,
        .label = "UI Brightness",
        .section = "Tone Mapping",
        .tooltip = "Sets the brightness of UI and HUD elements in nits",
        .min = 48.f,
        .max = 500.f,
        .is_enabled = &IsHDREnabled,
        .is_visible = &IsHDREnabled,
        //.is_visible = []() { return settings[1]->GetValue() == 1; },
    },
    // new renodx::utils::settings::Setting{
    //     .key = "ToneMapHueProcessor",
    //     .binding = &RENODX_TONE_MAP_HUE_PROCESSOR,
    //     .value_type = renodx::utils::settings::SettingValueType::INTEGER,
    //     .default_value = 1.f,
    //     .label = "Hue Processor",
    //     .section = "Tone Mapping",
    //     .tooltip = "Selects hue processor",
    //     .labels = {"OKLab", "ICtCp"},
    //     .is_enabled = []() { return RENODX_TONE_MAP_TYPE >= 1; },
    //     .is_visible = []() { return IsDeveloperMenuVisible(); },
    // },

    new renodx::utils::settings::Setting{
        .key = "SceneGradeLutStrength",
        .binding = &CUSTOM_LUT_STRENGTH,
        .default_value = 100.f,
        .label = "Grading Strength",
        .section = "Scene Grading",
        .tooltip = "Adjusts the strength of the game's color grading LUTs.",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != 0; },
        .parse = [](float value) { return value * 0.01f; },
        .is_visible = []() { return settings[0]->GetValue() >= 1; },
    },
    new renodx::utils::settings::Setting{
      .key = "SceneGradeContrastStrength",
      .binding = &CUSTOM_SCENE_CONTRAST_STRENGTH,
      .default_value = 100.f,
      .label = "Game Contrast Strength",
      .section = "Scene Grading",
      .tooltip = "Blends in the game's contrast curve before LUT grading.",
      .max = 100.f,
      .is_enabled = []() { return RENODX_TONE_MAP_TYPE != 0.f; },
      .parse = [](float value) { return value * 0.01f; },
      .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
      .key = "SceneGradeHlsStrength",
      .binding = &CUSTOM_SCENE_HLS_STRENGTH,
      .default_value = 100.f,
      .label = "HLS Strength",
      .section = "Scene Grading",
      .tooltip = "Blends in the game's hue, lightness, saturation and colorization after LUT grading.",
      .max = 100.f,
      .is_enabled = []() { return RENODX_TONE_MAP_TYPE != 0.f; },
      .parse = [](float value) { return value * 0.01f; },
      .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeExposure",
        .binding = &RENODX_TONE_MAP_EXPOSURE,
        .default_value = 1.f,
        .label = "Exposure",
        .section = "Color Grading",
        .max = 2.f,
        .format = "%.2f",
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE >= 1.f; },
        .is_visible = []() { return settings[0]->GetValue() >= 1; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeHighlights",
        .binding = &RENODX_TONE_MAP_HIGHLIGHTS,
        .default_value = 50.f,
        .label = "Highlight Intensity",
        .section = "Color Grading",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE >= 1.f; },
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return settings[0]->GetValue() >= 1; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeHighlightContrast",
        .binding = &RENODX_TONE_MAP_HIGHLIGHT_CONTRAST,
        .default_value = 50.f,
        .label = "Highlight Definition",
        .section = "Color Grading",
        .tooltip = "Controls broad contrast above the anchor.",
         .max = 100.f,
         .is_enabled = []() { return RENODX_TONE_MAP_TYPE != 0.f; },
         .parse = [](float value) { return value * 0.02f; },
         .is_visible = []() { return settings[0]->GetValue() >= 1; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeContrast",
        .binding = &RENODX_TONE_MAP_CONTRAST,
        .default_value = 50.f,
        .label = "Contrast",
        .section = "Color Grading",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE >= 1.f; },
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeShadowContrast",
        .binding = &RENODX_TONE_MAP_SHADOW_CONTRAST,
        .default_value = 50.f,
        .label = "Shadow Softness",
        .section = "Color Grading",
        .tooltip = "Controls broad contrast below the anchor.",
         .max = 100.f,
         .is_enabled = []() { return RENODX_TONE_MAP_TYPE != 0.f; },
         .parse = [](float value) { return value * 0.02f; },
         .is_visible = []() { return settings[0]->GetValue() >= 1; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeShadows",
        .binding = &RENODX_TONE_MAP_SHADOWS,
        .default_value = 50.f,
        .label = "Shadow Brightness",
        .section = "Color Grading",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE >= 1.f; },
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return settings[0]->GetValue() >= 1; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeFlare",
        .binding = &RENODX_TONE_MAP_FLARE,
        .default_value = 0.f,
        .label = "Deep Shadow",
        .section = "Color Grading",
        .tooltip = "Darkens the deepest shadows without moving the midgray anchor.",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE >= 1.f; },
        .parse = [](float value) { return value * 0.001f; },
        .is_visible = []() { return settings[0]->GetValue() >= 1; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeSaturation",
        .binding = &RENODX_TONE_MAP_SATURATION,
        .default_value = 50.f,
        .label = "Saturation",
        .section = "Color Grading",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != 0.f; },
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return settings[0]->GetValue() >= 1; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeHighlightSaturation",
        .binding = &RENODX_TONE_MAP_HIGHLIGHT_SATURATION,
        .default_value = 50.f,
        .label = "Highlight Saturation",
        .section = "Color Grading",
        .tooltip = "Adds or removes highlight color.",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != 0.f; },
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return settings[0]->GetValue() >= 1; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeBlowout",
        .binding = &RENODX_TONE_MAP_BLOWOUT,
        .default_value = 0.f,
        .label = "Blowout",
        .section = "Color Grading",
        .tooltip = "Controls highlight desaturation due to overexposure.",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != 0.f; },
        .parse = [](float value) { return value * 0.01f; },
        .is_visible = []() { return settings[0]->GetValue() >= 1; },
    },
    new renodx::utils::settings::Setting{
        .key = "FxChromaticAberration",
        .binding = &CUSTOM_CHROMATIC_ABERRATION,
        .default_value = 50.f,
        .label = "Chromatic Aberration",
        .section = "Effects",
        .tooltip = "Adjust the intensity of color fringing.",
        .max = 100.f,
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return false; },
    },
    new renodx::utils::settings::Setting{
        .key = "FxBloom",
        .binding = &CUSTOM_BLOOM,
        .default_value = 50.f,
        .label = "Bloom",
        .section = "Effects",
        .tooltip = "Adjust the intensity of bloom.",
        .max = 100.f,
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return false; },
    },
    new renodx::utils::settings::Setting{
        .key = "FxVignette",
        .binding = &CUSTOM_VIGNETTE_STRENGTH,
        .default_value = 100.f,
        .label = "Vignette",
        .section = "Effects",
        .tooltip = "Scales the opacity of the game's vignette and gradient overlays.",
        .max = 100.f,
        .parse = [](float value) { return value * 0.01f; },
        .is_visible = []() { return false; },
      },
      new renodx::utils::settings::Setting{
        .key = "FxSceneBlur",
        .binding = &CUSTOM_SCENE_BLUR_STRENGTH,
        .default_value = 100.f,
        .label = "Scene Blur",
        .section = "Effects",
        .tooltip = "Scales the blurred layer in the scene composite, independently of motion blur.",
        .max = 100.f,
        .parse = [](float value) { return value * 0.01f; },
        .is_visible = []() { return false; },
    },
    new renodx::utils::settings::Setting{
        .key = "FxSunShafts",
        .binding = &CUSTOM_SUN_SHAFTS,
        .default_value = 50.f,
        .label = "Sun Shafts",
        .section = "Effects",
        .tooltip = "Adjust the intensity of sun shafts.",
        .max = 100.f,
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return false; },
    },

    new renodx::utils::settings::Setting{
        .key = "FxMotionBlurMode",
        .binding = &CUSTOM_MOTION_BLUR_MODE,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 1.f,
        .label = "Motion Blur",
        .section = "Effects",
        .tooltip = "Enable motion blur in-game. Improved uses per-pixel camera and object motion with a 216-degree shutter (10 ms at 60 FPS).",
        .labels = {"Vanilla", "Improved"},
    },

    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "Reset All",
        .section = "Options",
        .group = "button-line-2",
        .on_change = []() {
          for (auto* setting : settings) {
            if (setting->key.empty()) continue;
            if (!setting->can_reset) continue;
            renodx::utils::settings::UpdateSetting(setting->key, setting->default_value);
          }
        },
    },

    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "RenoDX Discord",
        .section = "Links",
        .group = "button-line-3",
        .tint = 0x5865F2,
        .on_change = []() {
          renodx::utils::platform::Launch(
              "https://discord.gg/QgXDCfccRy");
        },
    },

    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "More RenoDX Mods",
        .section = "Links",
        .group = "button-line-3",
        .on_change = []() {
          renodx::utils::platform::Launch(
              "https://github.com/clshortfuse/renodx/wiki/Mods");
        },
    },

    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "Github",
        .section = "Links",
        .group = "button-line-3",
        .on_change = []() {
          renodx::utils::platform::Launch("https://github.com/clshortfuse/renodx");
        },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "Donate (Ko-fi)",
        .section = "Links",
        .group = "button-line-3",
        .on_change = []() {
          renodx::utils::platform::Launch("https://ko-fi.com/kickfister");
        },
    },
};  // namespace

void OnPresetOff() {
  renodx::utils::settings::UpdateSetting("ToneMapType", 0.f);
  renodx::utils::settings::UpdateSetting("ToneMapCurve", 0.f);
  renodx::utils::settings::UpdateSetting("ShowToneMapMode", 0.f);
  renodx::utils::settings::UpdateSetting("ToneMapPeakNits", 203.f);
  renodx::utils::settings::UpdateSetting("ToneMapGameNits", 203.f);
  renodx::utils::settings::UpdateSetting("ToneMapUINits", 203.f);
  renodx::utils::settings::UpdateSetting("SceneGradeLutStrength", 100.f);
  renodx::utils::settings::UpdateSetting("SceneGradeContrastStrength", 100.f);
  renodx::utils::settings::UpdateSetting("SceneGradeHlsStrength", 100.f);
  renodx::utils::settings::UpdateSetting("ColorGradeExposure", 1.f);
  renodx::utils::settings::UpdateSetting("ColorGradeHighlights", 50.f);
  renodx::utils::settings::UpdateSetting("ColorGradeShadows", 50.f);
  renodx::utils::settings::UpdateSetting("ColorGradeContrast", 50.f);
  renodx::utils::settings::UpdateSetting("ColorGradeHighlightContrast", 50.f);
  renodx::utils::settings::UpdateSetting("ColorGradeShadowContrast", 50.f);
  renodx::utils::settings::UpdateSetting("ColorGradeSaturation", 50.f);
  renodx::utils::settings::UpdateSetting("ColorGradeHighlightSaturation", 50.f);
  renodx::utils::settings::UpdateSetting("ColorGradeBlowout", 0.f);
  renodx::utils::settings::UpdateSetting("ColorGradeFlare", 0.f);
  renodx::utils::settings::UpdateSetting("FxChromaticAberration", 50.f);
  renodx::utils::settings::UpdateSetting("FxBloom", 50.f);
  renodx::utils::settings::UpdateSetting("FxVignette", 100.f);
  renodx::utils::settings::UpdateSetting("FxSceneBlur", 100.f);
  renodx::utils::settings::UpdateSetting("FxSunShafts", 50.f);
  renodx::utils::settings::UpdateSetting("FxMotionBlurMode", 0.f);
}

void OnInitSwapchain(reshade::api::swapchain* swapchain, bool resize) {
  auto* device = swapchain->get_device();
  const auto back_buffer = device->get_resource_desc(swapchain->get_current_back_buffer());
  using Upgrade = renodx::utils::resource::ResourceUpgradeInfo;
  std::vector<Upgrade::Dimensions> sizes;
  const auto add_frame = [&sizes](int width, int height) {
    if (width <= 0 || height <= 0 || width > INT16_MAX || height > INT16_MAX) return;
    Upgrade::Dimensions frame = {.width = static_cast<int16_t>(width), .height = static_cast<int16_t>(height)};
    sizes.push_back(frame);
    if (width * 9 > height * 16) {
      frame.width = static_cast<int16_t>(((height * 16) + 4) / 9);
    } else if (width * 9 < height * 16) {
      frame.height = static_cast<int16_t>(((width * 9) + 8) / 16);
    } else {
      return;
    }
    sizes.push_back(frame);
  };

  // Sonic can render at desktop resolution even when the window's backbuffer
  // includes extra pixels. Match exact frame sizes and the blur downsample.
  const int width = static_cast<int>(back_buffer.texture.width);
  const int height = static_cast<int>(back_buffer.texture.height);
  add_frame(width, height);
  auto* const monitor = MonitorFromWindow(static_cast<HWND>(swapchain->get_hwnd()), MONITOR_DEFAULTTONEAREST);
  MONITORINFO info = {.cbSize = sizeof(MONITORINFO)};
  if (monitor != nullptr && GetMonitorInfo(monitor, &info)) {
    const int screen_width = info.rcMonitor.right - info.rcMonitor.left;
    const int screen_height = info.rcMonitor.bottom - info.rcMonitor.top;
    if (screen_width != width || screen_height != height) {
      add_frame(screen_width, screen_height);
    }
  }

  if (sizes.empty()) return;
  // Live resources and views retain pointers into the device's upgrade array.
  // Keep four slots (native and fitted for window and desktop) even when some
  // sizes coincide. Never replace the array or its view maps during resize.
  sizes.resize(4, sizes.front());
  auto* data = renodx::utils::data::Get<renodx::utils::resource::upgrade::DeviceData>(device);
  if (data == nullptr) return;
  const auto& base_rules = renodx::mods::swapchain::resource_upgrade_infos;
  auto upgrades = base_rules;
  // TAA ping-pongs between full-size RGB10A2 targets. Motion blur reads a
  // half-size typeless RGBA8 copy; its velocity tiles must stay UNORM.
  for (const auto format : {reshade::api::format::r8g8b8a8_unorm, reshade::api::format::r8g8b8a8_typeless,
                            reshade::api::format::r10g10b10a2_unorm}) {
    for (const auto& dimensions : sizes) {
      Upgrade upgrade = {
          .old_format = format,
          .new_format = reshade::api::format::r16g16b16a16_float,
          .use_resource_view_cloning = true,
          .dimensions = dimensions,
          .usage_include = reshade::api::resource_usage::render_target,
      };
      upgrades.push_back(upgrade);
      if (format == reshade::api::format::r8g8b8a8_typeless) {
        if (dimensions.width >= 2 && dimensions.height >= 2) {
          upgrade.dimensions.width /= 2;
          upgrade.dimensions.height /= 2;
        }
        upgrades.push_back(upgrade);
      }
    }
  }
  {
    const std::unique_lock lock(data->mutex);
    if (data->upgrade_infos.size() == upgrades.size()) {
      for (auto i = base_rules.size(); i < upgrades.size(); ++i) {
        data->upgrade_infos[i].dimensions = upgrades[i].dimensions;
      }
      return;
    }
    if (data->upgrade_infos.size() != base_rules.size()) return;
  }
  renodx::utils::resource::upgrade::SetUpgradeInfos(device, upgrades);
}

void OnPresent(
    reshade::api::command_queue* queue,
    reshade::api::swapchain* swapchain,
    const reshade::api::rect* source_rect,
    const reshade::api::rect* dest_rect,
    uint32_t dirty_rect_count,
    const reshade::api::rect* dirty_rects) {
  if (auto* camera = queue->get_device()->get_private_data<BlurCamera>()) camera->captured = false;
  if (tracked_swapchain != swapchain) {
    tracked_swapchain = swapchain;
    detected_peak_nits = renodx::utils::swapchain::GetPeakNits(swapchain);
    windows_hdr_enabled = std::nullopt;
    UpdateWindowsHDRState(swapchain);
    HandleOutputModeChange();
  } else if (UpdateWindowsHDRState(swapchain)) {
    HandleOutputModeChange();
  }

  if (next_color_space.has_value()) {
    renodx::utils::swapchain::ChangeColorSpace(swapchain, next_color_space.value());
    next_color_space.reset();
  }

  static std::mt19937 random_generator(std::chrono::system_clock::now().time_since_epoch().count());
  static auto random_range = static_cast<float>(std::mt19937::max() - std::mt19937::min());
  CUSTOM_RANDOM = static_cast<float>(random_generator() + std::mt19937::min()) / random_range;
}

}  // namespace

extern "C" __declspec(dllexport) constexpr const char* NAME = "RenoDX";
extern "C" __declspec(dllexport) constexpr const char* DESCRIPTION = "RenoDX for Sonic Frontiers";

BOOL APIENTRY DllMain(HMODULE h_module, DWORD fdw_reason, LPVOID lpv_reserved) {
  switch (fdw_reason) {
    case DLL_PROCESS_ATTACH:
      if (!reshade::register_addon(h_module)) return FALSE;

      renodx::mods::shader::expected_constant_buffer_index = 13;
      renodx::mods::shader::force_pipeline_cloning = true;
      renodx::mods::shader::revert_constant_buffer_ranges = true;

        renodx::mods::swapchain::SetUseHDR10();
        renodx::mods::swapchain::use_resource_cloning = true;
        renodx::mods::swapchain::expected_constant_buffer_index = 13;
        renodx::mods::swapchain::swapchain_proxy_revert_state = true;
        renodx::mods::swapchain::swap_chain_proxy_vertex_shader = __swap_chain_proxy_vertex_shader;
        renodx::mods::swapchain::swap_chain_proxy_pixel_shader = __swap_chain_proxy_pixel_shader;

      reshade::register_event<reshade::addon_event::init_device>(OnInitDevice);
      reshade::register_event<reshade::addon_event::destroy_device>(OnDestroyDevice);
      reshade::register_event<reshade::addon_event::init_swapchain>(OnInitSwapchain);
      reshade::register_event<reshade::addon_event::present>(OnPresent);
      renodx::utils::settings::on_preset_changed_callbacks.emplace_back(&HandleOutputModeChange);

      break;
    case DLL_PROCESS_DETACH:
      reshade::unregister_event<reshade::addon_event::init_device>(OnInitDevice);
      reshade::unregister_event<reshade::addon_event::destroy_device>(OnDestroyDevice);
      reshade::unregister_event<reshade::addon_event::init_swapchain>(OnInitSwapchain);
      reshade::unregister_event<reshade::addon_event::present>(OnPresent);
      reshade::unregister_addon(h_module);
      break;
  }

  renodx::utils::settings::Use(fdw_reason, &settings, &OnPresetOff);

  if (fdw_reason == DLL_PROCESS_ATTACH) {
    if (developer_mode_enabled == 0.f) {
      auto* settings_mode = renodx::utils::settings::FindSetting("SettingsMode");
      if (settings_mode != nullptr) {
        settings_mode->labels.resize(2);
        if (current_settings_mode >= 2.f) {
          renodx::utils::settings::UpdateSetting("SettingsMode", 1.f);
        }
      }
    }
    HandleOutputModeChange();
  }

  renodx::mods::swapchain::Use(fdw_reason, &shader_injection);
  renodx::mods::shader::Use(fdw_reason, CUSTOM_SHADERS, &shader_injection);

  return TRUE;
}
