/*
 * Copyright (C) 2023 Carlos Lopez
 * SPDX-License-Identifier: MIT
 */

#include <include/reshade_api_format.hpp>
#define ImTextureID ImU64

#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <mutex>
#include <optional>
#include <shared_mutex>

#define DEBUG_LEVEL_0

#include <embed/shaders.h>

#include <deps/imgui/imgui.h>
#include <include/reshade.hpp>

#include "../../mods/shader.hpp"
#include "../../utils/bitwise.hpp"
#include "../../utils/pipeline.hpp"
#include "../../templates/settings.hpp"
#include "../../utils/platform.hpp"
#include "../../utils/random.hpp"

// #include "../../utils/random.hpp"
#include "../../utils/settings.hpp"
#include "../../utils/swapchain.hpp"
#include "./patcher/rtgi_patcher.hpp"
#include "./guides.hpp"
#include "./nvngx_responsivity.hpp"
#include "./sl_rr.hpp"
#include "./shared.h"

namespace {
ShaderInjectData shader_injection;
renodx::mods::shader::CustomShaders custom_shaders = {__ALL_CUSTOM_SHADERS};

const std::string build_date = __DATE__;
const std::string build_time = __TIME__;

float current_settings_mode = 0;
float developer_mode_enabled = 0.f;
std::atomic<bool> rr_nvidia_d3d12_device{false};
std::atomic<reshade::api::device*> rr_device = nullptr;

float rr_enable_setting = 0.f;
float rr_preset_setting = 2.f;
float rr_debug_log_setting = 0.f;
float rr_responsivity_setting = 0.f;
float rr_responsivity_auto_setting = 0.f;

constexpr uint32_t kRrPresetValues[3] = {
    static_cast<uint32_t>(sl::DLSSDPreset::ePresetD),
    static_cast<uint32_t>(sl::DLSSDPreset::ePresetE),
    static_cast<uint32_t>(sl::DLSSDPreset::ePresetF),
};

constexpr uint32_t kGiMissLimit = 8;
constexpr uint64_t kRrEvalFreshMs = 1000;
constexpr uint64_t kRrNotRunningGraceMs = 3000;

enum class RrStatus {
  WAITING,
  RUNNING,
  NOT_RUNNING,
  NO_DLSS,
};
std::atomic<RrStatus> rr_status{RrStatus::WAITING};
uint64_t rr_not_running_since_ms = 0;
bool warned_rr_not_running = false;

struct TierDetection {
  std::atomic<bool> bound{false};
  bool active = false;
  uint32_t presents_without = 0;
};
TierDetection high_gi;
TierDetection medium_gi;
bool warned_no_gi = false;

bool IsNvidiaRrVisible() {
  return rr_nvidia_d3d12_device.load();
}

bool IsNvidiaRrAdditionalSettingsVisible() {
  return IsNvidiaRrVisible() && current_settings_mode >= 1.f;
}

bool RrActive() {
  return rr_nvidia_d3d12_device.load() && rr_enable_setting != 0.f;
}

extern "C" IMAGE_DOS_HEADER __ImageBase;
void PinModule() {
  HMODULE self = nullptr;
  if (GetModuleHandleExW(
          GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
          reinterpret_cast<LPCWSTR>(&__ImageBase), &self)
      == 0) {
    sl_rr::LogWarn("could NOT pin the addon module — hooks may dangle on unload");
  }
}

void ApplyRrState() {
  const bool active = RrActive();
  const bool rr_effective = active && !sl_rr::GetRrTrip();
  const bool rr_running = rr_effective && rr_status.load() == RrStatus::RUNNING;
  sl_rr::SetRuntimeLoad(active);
  sl_rr::SetRrRedirect(active);
  responsivity::enabled.store(active);
  responsivity::SetAuto(active && rr_responsivity_auto_setting != 0.f);
  if (!responsivity::GetAuto()) {
    responsivity::value.store(rr_responsivity_setting);
  }
  guides::enabled.store(rr_effective);
  guides::raw_rtgi_enabled.store(rr_running);
  {
    std::unique_lock lock(rtgi_patcher::state.mutex);
    rtgi_patcher::state.replacements_enabled = rr_running;
  }
  rtgi_patcher::Reconcile();
}

renodx::utils::settings::Setting* peak_white_nits_setting = nullptr;
renodx::utils::settings::Setting* diffuse_white_nits_setting = nullptr;
std::optional<float> detected_peak_nits;
renodx::utils::settings::Settings settings = {
  new renodx::utils::settings::Setting{
    .key = "ForzaHorizon6DeveloperMode",
    .binding = &developer_mode_enabled,
    .value_type = renodx::utils::settings::SettingValueType::BOOLEAN,
    .default_value = 0.f,
    .can_reset = false,
    .label = "Developer Mode",
    .is_global = true,
    .is_visible = []() { return false; },
  },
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
        .key = "ToneMapType",
        .binding = &RENODX_TONE_MAP_TYPE,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 1.f,
        .can_reset = true,
        .label = "Tone Mapper",
        .section = "Tone Mapping",
        .tooltip = "Sets the tone mapper type.",
        .labels = {"Vanilla", "Prism"},
        .parse = [](float value) { return value; },
        //.is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ToneMapCurve",
        .binding = &CUSTOM_TONE_MAP_CURVE,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 1.f,
        .label = "Tone Curve",
        .section = "Tone Mapping",
        .tooltip = "Punchy: Aesthetically similar to the vanilla tonemap's contrast profile, with some improvements.\n"
        "Natural: Tuned to look more true to life, with balanced contrast and saturation.\n"
        "Custom: A neutral base + shoulder. Meant to be tweaked in the advanced menu.",
        .labels = {"Punchy", "Natural", "Custom"},
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != 0; },
    },
    peak_white_nits_setting = new renodx::utils::settings::Setting{
        .key = "ToneMapPeakNits",
        .binding = &RENODX_PEAK_WHITE_NITS,
        .default_value = 47.f,
        .can_reset = true,
        .label = "Peak Brightness",
        .section = "Tone Mapping",
        .tooltip = "Sets the peak white in nits. Auto uses the detected display peak.",
        .min = 47.f,
        .max = 10000.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != 0; },
        .parse = [](float value) {
          if (peak_white_nits_setting != nullptr) {
            if (value == 47.f && detected_peak_nits.has_value()) {
              peak_white_nits_setting->format = "Auto (" + std::to_string(static_cast<int>(*detected_peak_nits + 0.5f)) + " nits)";
            } else {
              peak_white_nits_setting->format = (value == 47.f ? "Auto" : "%.0f");
            }
          }
          return (value == 47.f ? detected_peak_nits.value_or(1000.f) : value);
        },
        .on_change = []() {
          if (peak_white_nits_setting->value > 47.f && peak_white_nits_setting->value < 48.f) {
            peak_white_nits_setting->value = (peak_white_nits_setting->value < 47.5f ? 47.f : 48.f);
          }
        },
        .is_visible = []() { return RENODX_IS_HDR_COLOR_SPACE != 0.f; },
        .is_logarithmic = true,
    },
    diffuse_white_nits_setting = new renodx::utils::settings::Setting{
        .key = "ToneMapGameNits",
        .binding = &RENODX_DIFFUSE_WHITE_NITS,
        .default_value = 203.f,
        .can_reset = true,
        .label = "Game Brightness",
        .section = "Tone Mapping",
        .tooltip = "Sets the value of 100% white in nits",
        .min = 80.f,
        .max = 500.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != 0; },
        .is_visible = []() { return RENODX_IS_HDR_COLOR_SPACE != 0.f; },
        .is_logarithmic = true,
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "UI Brightness controlled in-game.",
        .section = "Tone Mapping",
        .is_visible = []() { return RENODX_IS_HDR_COLOR_SPACE != 0.f; },
    },
    new renodx::utils::settings::Setting{
      .key = "SDRLUTEncoding",
      .binding = &RENODX_SDR_ENCODING,
      .value_type = renodx::utils::settings::SettingValueType::INTEGER,
      .default_value = 1.f,
      .label = "Display Gamma",
      .section = "Tone Mapping",
      .tooltip = "Selects the transfer function used by the SDR display output.",
      .labels = {"sRGB", "2.2", "2.4"},
      .is_enabled = []() { return RENODX_TONE_MAP_TYPE != 0.f; },
      .is_visible = []() { return RENODX_IS_HDR_COLOR_SPACE == 0.f; },
    },
    // new renodx::utils::settings::Setting{
    //     .key = "ToneMapUINits",
    //     .binding = &RENODX_GRAPHICS_WHITE_NITS,
    //     .default_value = 100.f,
    //     .label = "UI Brightness",
    //     .section = "Tone Mapping",
    //     .tooltip = "Sets the brightness of UI and HUD elements in nits",
    //     .min = 80.f,
    //     .max = 500.f,
    //     //.is_enabled = []() { return RENODX_TONE_MAP_TYPE != 0; },
    //     //.is_visible = []() { return current_settings_mode >= 1.f; },
    // },
  new renodx::utils::settings::Setting{
    .key = "ColorGradeAttenuation",
    .binding = &RENODX_TONE_MAP_ATTENUATION,
    .default_value = 25.f,
    .label = "Attenuation",
    .section = "Tone Mapping",
    .tooltip = "Controls highlight desaturation / inset strength.",
    .max = 100.f,
    .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 1.f; },
    .parse = [](float value) { return value * 0.01f; },
    .is_visible = []() { return current_settings_mode >= 1.f; },
  },
    new renodx::utils::settings::Setting{
        .key = "SceneGradeLUTStrength",
        .binding = &SCENE_GRADE_LUT_STRENGTH,
        .default_value = 100.f,
        .label = "LUT Strength",
        .section = "Scene Grading",
        .tooltip = "Adjusts strenght of the color grading LUTs. Scene depedent behavior.",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != 0; },
        .parse = [](float value) { return value * 0.01f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "SceneGradeLUTScaling",
        .binding = &SCENE_GRADE_LUT_SCALING,
        .default_value = 100.f,
        .label = "LUT Scaling",
        .section = "Scene Grading",
        .tooltip = "Scales raised-black color grading LUTs toward full range. Scene dependent behavior.",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != 0; },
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
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 1.f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeHighlights",
        .binding = &RENODX_TONE_MAP_HIGHLIGHT_INTENSITY,
        .default_value = 50.f,
        .label = "Highlight Intensity",
        .section = "Color Grading",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 1.f; },
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeHighlightContrast",
        .binding = &RENODX_TONE_MAP_HIGHLIGHT_DEFINITION,
        .default_value = 50.f,
        .label = "Highlight Definition",
        .section = "Color Grading",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 1.f; },
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeContrast",
        .binding = &RENODX_TONE_MAP_CONTRAST,
        .default_value = 50.f,
        .label = "Contrast",
        .section = "Color Grading",
        .min = 1.f,
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 1.f; },
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeShadowContrast",
        .binding = &RENODX_TONE_MAP_SHADOW_SOFTNESS,
        .default_value = 50.f,
        .label = "Shadow Softness",
        .section = "Color Grading",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 1.f; },
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeShadows",
        .binding = &RENODX_TONE_MAP_SHADOW_BRIGHTNESS,
        .default_value = 50.f,
        .label = "Shadow Brightness",
        .section = "Color Grading",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 1.f; },
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeFlare",
        .binding = &RENODX_TONE_MAP_DEEP_SHADOW,
        .default_value = 0.f,
        .label = "Deep Shadow",
        .section = "Color Grading",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 1.f; },
        .parse = [](float value) { return std::pow(std::clamp(value * 0.01f, 0.f, 1.f), 5.f); },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeSaturation",
        .binding = &RENODX_TONE_MAP_SATURATION,
        .default_value = 50.f,
        .label = "Saturation",
        .section = "Color Grading",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 1.f; },
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeHighlightSaturation",
        .binding = &RENODX_TONE_MAP_HIGHLIGHT_SATURATION,
        .default_value = 50.f,
        .label = "Highlight Saturation",
        .section = "Color Grading",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 1.f; },
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeMidGrayIn",
        .binding = &RENODX_TONE_MAP_MID_GRAY_IN,
        .default_value = 0.18f,
        .label = "Mid Gray In",
        .section = "Color Grading",
        .tooltip = "Controls the pivot point used by grading sliders. When mismatched with Mid Gray Out, average brightness is scaled linearly.",
        .min = 0.01f,
        .max = 1.f,
        .format = "%.2f",
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != 0 && CUSTOM_TONE_MAP_CURVE == 2; },
        .parse = [](float value) { return value; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeMidGrayOut",
        .binding = &RENODX_TONE_MAP_MID_GRAY_OUT,
        .default_value = 0.18f,
        .label = "Mid Gray Out",
        .section = "Color Grading",
        .tooltip = "Controls the output level corresponding to Mid Gray In. When mismatched, average brightness is scaled linearly.",
        .min = 0.01f,
        .max = 1.f,
        .format = "%.2f",
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != 0 && CUSTOM_TONE_MAP_CURVE == 2; },
        .parse = [](float value) { return value; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "FxFilmGrainType",
        .binding = &CUSTOM_FILM_GRAIN_TYPE,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 0.f,
        .label = "Film Grain Type",
        .section = "Effects",
        .tooltip = "Selects between original or RenoDX film grain",
        .labels = {"Vanilla", "Perceptual", "Perceptual Always On"},
        //.is_enabled = []() { return RENODX_TONE_MAP_TYPE != 0; },
        .is_visible = []() { return current_settings_mode >= 0.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "FxFilmGrain",
        .binding = &CUSTOM_FILM_GRAIN_STRENGTH,
        .default_value = 100.f,
        .label = "FilmGrain",
        .section = "Effects",
        .tooltip = "Controls new perceptual film grain. Reduces banding.",
        .max = 100.f,
        //.is_enabled = []() { return CUSTOM_FILM_GRAIN_TYPE != 0; },
        .parse = [](float value) { return value * 0.01f; },
        .is_visible = []() { return current_settings_mode >= 0.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "FxVignette",
        .binding = &CUSTOM_VIGNETTE,
        .default_value = 100.f,
        .label = "Vignette",
        .section = "Effects",
        .tooltip = "Adjusts vignette strength.",
        .max = 100.f,
        .parse = [](float value) { return value * 0.01f; },
        .is_visible = []() { return current_settings_mode >= 0.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "FxChromaticAberration",
        .binding = &CUSTOM_CHROMATIC_ABERRATION,
        .default_value = 100.f,
        .label = "Chromatic Aberration",
        .section = "Effects",
        .tooltip = "Adjusts chromatic aberration strength.",
        .max = 100.f,
        .parse = [](float value) { return value * 0.01f; },
        .is_visible = []() { return current_settings_mode >= 0.f; },
    },
    new renodx::utils::settings::Setting{
      .value_type = renodx::utils::settings::SettingValueType::TEXT,
      .label = "DLSS Ray Reconstruction",
      .section = "DLSS Ray Reconstruction",
      .is_visible = &IsNvidiaRrVisible,
    },
    new renodx::utils::settings::Setting{
      .key = "RrEnable",
      .binding = &rr_enable_setting,
      .value_type = renodx::utils::settings::SettingValueType::BOOLEAN,
      .default_value = 0.f,
      .label = "Enable DLSS Ray Reconstruction",
      .section = "DLSS Ray Reconstruction",
      .tooltip = "Redirects the game's DLSS Super Resolution evaluation to DLSS Ray Reconstruction.",
      .on_change_value = [](float, float) { ApplyRrState(); },
      .is_visible = &IsNvidiaRrVisible,
    },
    new renodx::utils::settings::Setting{
      .key = "RrHighGiNotice",
      .value_type = renodx::utils::settings::SettingValueType::TEXT,
      .label = "Ray Traced Global Illumination is not at Medium or High. Ray Reconstruction works best with it on.",
      .section = "DLSS Ray Reconstruction",
      .tint = 0xE0484C,
      .is_visible = [] { return IsNvidiaRrVisible() && !high_gi.active && !medium_gi.active; },
    },
    new renodx::utils::settings::Setting{
      .key = "RrVramNotice",
      .value_type = renodx::utils::settings::SettingValueType::TEXT,
      .label = "Ray Reconstruction is rendering over the DLSS VRAM budget. Expect stutter; disabling Frame Generation may free VRAM.",
      .section = "DLSS Ray Reconstruction",
      .tint = 0xE0484C,
      .is_visible = [] { return IsNvidiaRrVisible() && sl_rr::GetVramWarned(); },
    },
    new renodx::utils::settings::Setting{
      .key = "RrOldDllNotice",
      .value_type = renodx::utils::settings::SettingValueType::TEXT,
      .label = "Ray Reconstruction could not start because nvngx_dlssd.dll is out of date. Update DLSS or your GPU driver, then restart.",
      .section = "DLSS Ray Reconstruction",
      .tint = 0xE0484C,
      .is_visible = [] {
        return IsNvidiaRrVisible() && sl_rr::GetRrTrip()
           && sl_rr::GetRrTripResult()
              == static_cast<uint32_t>(sl::Result::eErrorExceptionHandler);
      },
    },
    new renodx::utils::settings::Setting{
      .key = "RrTrippedNotice",
      .value_type = renodx::utils::settings::SettingValueType::TEXT,
      .label = "Ray Reconstruction stopped after a failed evaluation. DLSS Super Resolution is running; restart the game to retry.",
      .section = "DLSS Ray Reconstruction",
      .tint = 0xE0484C,
      .is_visible = [] { return IsNvidiaRrVisible() && sl_rr::GetRrTrip(); },
    },
    new renodx::utils::settings::Setting{
      .key = "RrNotRunningNotice",
      .value_type = renodx::utils::settings::SettingValueType::TEXT,
      .label = "Ray Reconstruction is on but not running. DLSS Super Resolution is running instead; restart the game.",
      .section = "DLSS Ray Reconstruction",
      .tint = 0xE0484C,
      .is_visible = [] {
        return IsNvidiaRrVisible() && rr_status.load() == RrStatus::NOT_RUNNING;
      },
    },
    new renodx::utils::settings::Setting{
      .key = "RrNoDlssNotice",
      .value_type = renodx::utils::settings::SettingValueType::TEXT,
      .label = "Ray Reconstruction needs DLSS. Turn on DLSS in the game's graphics settings.",
      .section = "DLSS Ray Reconstruction",
      .tint = 0xE0484C,
      .is_visible = [] {
        return IsNvidiaRrVisible() && rr_status.load() == RrStatus::NO_DLSS;
      },
    },
    new renodx::utils::settings::Setting{
      .key = "RrPreset",
      .binding = &rr_preset_setting,
      .value_type = renodx::utils::settings::SettingValueType::INTEGER,
      .default_value = 2.f,
      .label = "RR preset",
      .section = "DLSS Ray Reconstruction",
      .tooltip = "DLSS Ray Reconstruction render preset: D (default transformer), E (latest transformer), or F (RR 4.5 default).",
      .labels = {"D", "E", "F"},
      .on_change_value = [](float, float value) {
        sl_rr::SetRrPreset(kRrPresetValues[std::clamp(static_cast<int>(value), 0, 2)]);
      },
      .is_visible = &IsNvidiaRrAdditionalSettingsVisible,
    },
    new renodx::utils::settings::Setting{
      .key = "RRResponsivity",
      .binding = &rr_responsivity_setting,
      .value_type = renodx::utils::settings::SettingValueType::FLOAT,
      .default_value = 0.f,
      .label = "RR responsivity",
      .section = "DLSS Ray Reconstruction",
      .tooltip = "Preset F only. Lower values favour stability; higher values favour responsiveness. Zero leaves the DLSS default unchanged.",
      .min = -1.f,
      .max = 1.f,
      .format = "%.2f",
      .is_enabled = [] { return rr_responsivity_auto_setting == 0.f; },
      .on_change_value = [](float, float) { ApplyRrState(); },
      .is_visible = &IsNvidiaRrAdditionalSettingsVisible,
    },
    new renodx::utils::settings::Setting{
      .key = "RrResponsivityAuto",
      .binding = &rr_responsivity_auto_setting,
      .value_type = renodx::utils::settings::SettingValueType::BOOLEAN,
      .default_value = 0.f,
      .label = "Speed-relative responsivity",
      .section = "DLSS Ray Reconstruction",
      .tooltip = "Uses camera motion to favour stability while still and responsiveness while moving.",
      .on_change_value = [](float, float) { ApplyRrState(); },
      .is_visible = &IsNvidiaRrAdditionalSettingsVisible,
    },
    new renodx::utils::settings::Setting{
      .key = "RrDebugLog",
      .binding = &rr_debug_log_setting,
      .value_type = renodx::utils::settings::SettingValueType::BOOLEAN,
      .default_value = 0.f,
      .label = "Debug logging",
      .section = "DLSS Ray Reconstruction",
      .tooltip = "Logs distinct RR guide and Streamline outcomes. Enable before restarting the game to route verbose Streamline and NGX logs to ReShade.log.",
      .on_change_value = [](float, float value) { guides::SetDiagnostics(value != 0.f); },
      .is_visible = &IsNvidiaRrAdditionalSettingsVisible,
    },
    new renodx::utils::settings::Setting{
      .value_type = renodx::utils::settings::SettingValueType::BULLET,
      .label = "Turn DLSS on in the game.",
      .section = "DLSS Ray Reconstruction",
      .is_visible = [] { return current_settings_mode == 0.f; },
    },
    new renodx::utils::settings::Setting{
      .value_type = renodx::utils::settings::SettingValueType::BULLET,
      .label = "Ray Traced Global Illumination at Medium or High enables the game's RTGI denoiser replacements.",
      .section = "DLSS Ray Reconstruction",
      .is_visible = [] { return current_settings_mode == 0.f; },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "Reset All",
        .section = "Options",
        .group = "button-line-2",
        .on_change = []() {
          for (auto setting : settings) {
            if (setting->key.empty()) continue;
            if (!setting->can_reset) continue;
            renodx::utils::settings::UpdateSetting(setting->key, setting->default_value);
          } },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "RenoDX Discord",
        .section = "Links",
        .group = "button-line-1",
        .tint = 0x5865F2,
        .on_change = []() {
          renodx::utils::platform::Launch("https://discord.gg/QgXDCfccRy");
        },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "Github",
        .section = "Links",
        .group = "button-line-1",
        .on_change = []() {
          renodx::utils::platform::Launch("https://github.com/clshortfuse/renodx");
        },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "More RenoDX Mods",
        .section = "Links",
        .group = "button-line-1",
        .on_change = []() {
          renodx::utils::platform::Launch("https://github.com/clshortfuse/renodx/wiki/Mods/");
        },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "Jon's Ko-Fi",
        .section = "Links",
        .group = "button-line-1",
        .tint = 0xFF5F5F,
        .on_change = []() {
          renodx::utils::platform::LaunchURL("https://ko-fi.com/kickfister");
        },
    },
        new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "Toru's Patreon",
        .section = "Links",
        .group = "button-line-1",
        .tint = 0xFF5F5F,
        .on_change = []() {
          renodx::utils::platform::LaunchURL("https://www.patreon.com/cw/Toru77");
        },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "Tonemapping and Grading by Jon (OopyDoopy/Kickfister), Ray Reconstruction by Toru, RenoDX Framework by Shortfuse",
        .section = "About",
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "This build was compiled on " + build_date + " at " + build_time + ".",
        .section = "About",
    },
};

void OnPresetOff() {
  renodx::utils::settings::UpdateSettings({
      {"ToneMapType", 0.f},
      {"ToneMapPeakNits", 203.f},
      {"ToneMapGameNits", 203.f},
      {"ToneMapCurve", 0.f},
      {"RrEnable", 0.f},
      {"SDRLUTEncoding", 1.f},

      {"ColorGradeAttenuation", 25.f},
      {"SceneGradeLUTStrength", 100.f},
      {"SceneGradeLUTScaling", 100.f},
      {"ColorGradeExposure", 1.f},
      {"ColorGradeHighlights", 50.f},
      {"ColorGradeShadows", 50.f},
      {"ColorGradeContrast", 50.f},
      {"ColorGradeHighlightContrast", 50.f},
      {"ColorGradeShadowContrast", 50.f},
      {"ColorGradeSaturation", 50.f},
      {"ColorGradeHighlightSaturation", 50.f},
      {"ColorGradeFlare", 0.f},
      {"FxFilmGrainType", 0.f},
      {"FxFilmGrain", 100.f},
      {"FxVignette", 100.f},
      {"FxChromaticAberration", 100.f},
  });
  ApplyRrState();
}

void OnInitRayReconstructionDevice(reshade::api::device* device) {
  if (device == nullptr) return;
  int vendor_id = 0;
  if (device->get_api() != reshade::api::device_api::d3d12
      || !device->get_property(reshade::api::device_properties::vendor_id, &vendor_id)
      || vendor_id != 0x10DE) {
    return;
  }

  rr_device.store(device);
  rr_nvidia_d3d12_device.store(true);
  rtgi_patcher::OnInitDevice(device);
  ApplyRrState();
}

void OnInitSwapchain(reshade::api::swapchain* swapchain, bool /*resize*/) {
  RENODX_IS_HDR_COLOR_SPACE =
      renodx::utils::swapchain::IsHDRColorSpace(swapchain) ? 1.f : 0.f;
  if (const auto peak = renodx::utils::swapchain::GetPeakNits(swapchain); peak.has_value()) {
    detected_peak_nits = *peak;
    peak_white_nits_setting->Write();
  }
  OnInitRayReconstructionDevice(swapchain->get_device());
}

void OnDestroyRayReconstructionDevice(reshade::api::device* device) {
  if (rr_device.load() != device) return;
  rr_device.store(nullptr);
  rr_nvidia_d3d12_device.store(false);
  sl_rr::SetRuntimeLoad(false);
  sl_rr::SetRrRedirect(false);
  responsivity::enabled.store(false);
  guides::enabled.store(false);
  guides::raw_rtgi_enabled.store(false);
  rr_status.store(RrStatus::WAITING);
  rr_not_running_since_ms = 0;
  high_gi.active = false;
  medium_gi.active = false;
  high_gi.presents_without = 0;
  medium_gi.presents_without = 0;
  high_gi.bound.store(false);
  medium_gi.bound.store(false);
}

void OnBindPipeline(
    reshade::api::command_list* cmd_list,
    reshade::api::pipeline_stage stage,
    reshade::api::pipeline pipeline) {
  (void)cmd_list;
  if (!rr_nvidia_d3d12_device.load()
      || !renodx::utils::bitwise::HasFlag(stage, reshade::api::pipeline_stage::compute_shader)) {
    return;
  }
  renodx::utils::pipeline::GetPipelineInfo(pipeline, [](const renodx::utils::pipeline::PipelineInfo& info) {
    for (const auto& shader : info.shader_details) {
      rtgi_patcher::shader_roles.if_contains(shader.shader_hash, [](const auto& entry) {
        const auto& [shader_hash, role] = entry;
        switch (role) {
          case rtgi_patcher::Role::TEMPORAL_FILTER_HIGH:
          case rtgi_patcher::Role::RESOLVE_HIGH:
            high_gi.bound.store(true);
            break;
          case rtgi_patcher::Role::TEMPORAL_FILTER_MEDIUM:
            medium_gi.bound.store(true);
            break;
          case rtgi_patcher::Role::SPATIAL_FILTER_DISK:
          case rtgi_patcher::Role::UPSCALE_2X_MEDIUM:
          case rtgi_patcher::Role::SSR_PREPARE_INPUTS_FULL_RATE:
          case rtgi_patcher::Role::SSR_TIDY_CHECKERBOARD:
            break;
        }
      });
    }
  });
}

void PollTier(TierDetection& tier, const char* name) {
  if (tier.bound.exchange(false)) {
    tier.presents_without = 0;
    if (!tier.active) {
      tier.active = true;
      if (guides::DiagGuidesEnabled()) {
        guides::LogEvent(std::string(name) + " RTGI pipeline detected");
      }
    }
  } else if (++tier.presents_without >= kGiMissLimit && tier.active) {
    tier.active = false;
    if (guides::DiagGuidesEnabled()) {
      guides::LogEvent(std::string(name) + " RTGI pipeline no longer bound");
    }
  }
}

void OnPresent(
    reshade::api::command_queue* queue, reshade::api::swapchain* swapchain,
    const reshade::api::rect* source_rect, const reshade::api::rect* dest_rect,
    uint32_t dirty_rect_count, const reshade::api::rect* dirty_rects) {
  (void)queue;
  (void)swapchain;
  (void)source_rect;
  (void)dest_rect;
  (void)dirty_rect_count;
  (void)dirty_rects;
  static bool last_rr_tripped = false;
  static bool last_rr_running = false;
  const bool rr_tripped = sl_rr::GetRrTrip();
  const bool rr_active = RrActive();
  const uint64_t now_ms = GetTickCount64();
  RrStatus next_status = RrStatus::WAITING;
  if (!rr_active || rr_tripped) {
    rr_not_running_since_ms = 0;
  } else {
    const uint64_t last_eval_ms = sl_rr::GetLastEvalTickMs();
    const bool eval_recent =
        last_eval_ms != 0
        && (now_ms <= last_eval_ms || (now_ms - last_eval_ms) <= kRrEvalFreshMs);
    if (eval_recent && sl_rr::GetLastEvalRenderedRr()) {
      next_status = RrStatus::RUNNING;
      rr_not_running_since_ms = 0;
    } else {
      if (rr_not_running_since_ms == 0) {
        rr_not_running_since_ms = now_ms;
      }
      if ((now_ms - rr_not_running_since_ms) >= kRrNotRunningGraceMs) {
        if (!sl_rr::IsArmed() || eval_recent) {
          next_status = RrStatus::NOT_RUNNING;
        } else if (high_gi.active || medium_gi.active) {
          next_status = RrStatus::NO_DLSS;
        }
      }
    }
  }
  rr_status.store(next_status);
  if (next_status == RrStatus::NOT_RUNNING && !warned_rr_not_running) {
    warned_rr_not_running = true;
    if (!sl_rr::IsArmed()) {
      sl_rr::LogWarn("Ray Reconstruction is on but not running: Streamline hooks are not armed");
    } else {
      const char* reason = sl_rr::GetLastFallbackReason();
      sl_rr::LogWarn(
          std::string("Ray Reconstruction is on but not running (last fallback: ")
          + (reason != nullptr ? reason : "unknown") + ")");
    }
  }
  const bool rr_running = next_status == RrStatus::RUNNING;
  if (rr_tripped != last_rr_tripped || rr_running != last_rr_running) {
    last_rr_tripped = rr_tripped;
    last_rr_running = rr_running;
    ApplyRrState();
  }
  if (!rr_active) return;

  sl_rr::Poll();
  responsivity::Poll();
  responsivity::UpdateMotion(sl_rr::GetCameraMotion());
  PollTier(high_gi, "High");
  PollTier(medium_gi, "Medium");
  if (!high_gi.active && !medium_gi.active
      && high_gi.presents_without >= kGiMissLimit && !warned_no_gi) {
    warned_no_gi = true;
    sl_rr::LogWarn("no Medium/High RTGI pipeline detected; Ray Reconstruction works best with it on");
  }
}

}  // namespace

extern "C" __declspec(dllexport) constexpr const char* NAME = "RenoDX | Forza Horizon 6";
extern "C" __declspec(dllexport) constexpr const char* DESCRIPTION = "RenoDX for Forza Horizon 6";

BOOL APIENTRY DllMain(HMODULE h_module, DWORD fdw_reason, LPVOID lpv_reserved) {
  switch (fdw_reason) {
    case DLL_PROCESS_ATTACH:
      if (!reshade::register_addon(h_module)) return FALSE;

      reshade::register_event<reshade::addon_event::init_swapchain>(OnInitSwapchain);
      reshade::register_event<reshade::addon_event::init_device>(OnInitRayReconstructionDevice);
      reshade::register_event<reshade::addon_event::destroy_device>(OnDestroyRayReconstructionDevice);
      reshade::register_event<reshade::addon_event::present>(OnPresent);
      reshade::register_event<reshade::addon_event::bind_pipeline>(OnBindPipeline);

      renodx::utils::settings::use_presets = true;

      // Denoiser replacements are consumed by the bind-time async path.
      renodx::utils::shader::use_replace_async = true;
      renodx::utils::state::use_pipeline_tracking = true;
      renodx::utils::state::use_descriptor_tables = true;

      renodx::utils::random::binds.push_back(&shader_injection.custom_random);

      renodx::mods::shader::expected_constant_buffer_index = 13;
      renodx::mods::shader::expected_constant_buffer_space = 50;

      renodx::utils::settings::on_preset_changed_callbacks.emplace_back(&ApplyRrState);

      break;
    case DLL_PROCESS_DETACH:
      reshade::unregister_event<reshade::addon_event::init_swapchain>(OnInitSwapchain);
      reshade::unregister_event<reshade::addon_event::init_device>(OnInitRayReconstructionDevice);
      reshade::unregister_event<reshade::addon_event::destroy_device>(OnDestroyRayReconstructionDevice);
      reshade::unregister_event<reshade::addon_event::present>(OnPresent);
      reshade::unregister_event<reshade::addon_event::bind_pipeline>(OnBindPipeline);
      sl_rr::UninstallHooks();
      responsivity::Disarm();
      reshade::unregister_addon(h_module);
      break;
  }

  renodx::utils::settings::Use(fdw_reason, &settings, &OnPresetOff);
  if (fdw_reason == DLL_PROCESS_ATTACH && developer_mode_enabled == 0.f) {
    if (auto* settings_mode = renodx::utils::settings::FindSetting("SettingsMode");
        settings_mode != nullptr) {
      settings_mode->labels.resize(2);
      if (current_settings_mode >= 2.f) {
        renodx::utils::settings::UpdateSetting("SettingsMode", 1.f);
      }
    }
  }
  rtgi_patcher::Use(fdw_reason);
  guides::Use(fdw_reason);
  renodx::mods::shader::Use(fdw_reason, custom_shaders, &shader_injection);
  renodx::utils::random::Use(fdw_reason);

  if (fdw_reason == DLL_PROCESS_ATTACH) {
    guides::SetDiagnostics(rr_debug_log_setting != 0.f);
    const int preset_index = std::clamp(static_cast<int>(rr_preset_setting), 0, 2);
    sl_rr::SetRrPreset(kRrPresetValues[preset_index]);
    ApplyRrState();
    // Arm before later addons and before the game can initialize Streamline.
    PinModule();
    sl_rr::InstallLoaderHooks();
  }

  return TRUE;
}
