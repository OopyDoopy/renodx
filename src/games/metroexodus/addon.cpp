/*
 * Copyright (C) 2023 Carlos Lopez
 * SPDX-License-Identifier: MIT
 */

#define ImTextureID ImU64

#define DEBUG_LEVEL_0

#include <algorithm>
#include <atomic>
#include <cmath>
#include <optional>
#include <string>
#include <unordered_map>

#include <embed/shaders.h>

#include <deps/imgui/imgui.h>
#include <include/reshade.hpp>

#define RENODX_MODS_SWAPCHAIN_VERSION 2

#include "../../mods/shader.hpp"
#include "../../mods/swapchain.hpp"
#include "../../templates/settings.hpp"
#include "../../utils/platform.hpp"
#include "../../utils/random.hpp"
#include "../../utils/settings.hpp"
#include "../../utils/swapchain.hpp"
#include "./final_shaders.hpp"
#include "./shared.h"


namespace {

ShaderInjectData shader_injection;

enum class OutputDisplayMode { kHDR = 0, kSDRInHDR = 1, kSDR = 2 };

std::atomic<OutputDisplayMode> g_display_mode{OutputDisplayMode::kHDR};
std::atomic<bool> g_has_sdr_white_nits{false};
std::atomic<float> g_detected_sdr_white_nits{203.f};
std::optional<float> detected_peak_nits;
float custom_video_hdr = 2.f;
float custom_video_sdr = 1.f;

void SyncCustomVideo() {
  shader_injection.custom_video = (g_display_mode.load(std::memory_order_relaxed) == OutputDisplayMode::kHDR
                                       ? custom_video_hdr
                                       : custom_video_sdr);
}

bool ShouldRunFinalShader() {
  return RENODX_TONE_MAP_TYPE != RENODX_TONE_MAP_TYPE_VANILLA
         || shader_injection.custom_lut_strength != 1.f
         || shader_injection.custom_lut_scaling != 0.f
         || shader_injection.custom_bloom_type != CUSTOM_BLOOM_TYPE_VANILLA
         || shader_injection.custom_bloom_strength != 1.f
         || shader_injection.custom_lens_dirt_strength != 1.f
         || shader_injection.custom_dof_strength != 1.f
         || shader_injection.custom_sharpening_strength != 1.f
         || shader_injection.custom_motion_blur_strength != 1.f
         || shader_injection.custom_film_grain != 0.f;
}

bool OnDrawFinalHDR(reshade::api::command_list*) {
  shader_injection.output_mode = OUTPUT_MODE_HDR;
  g_display_mode.store(OutputDisplayMode::kHDR, std::memory_order_relaxed);
  SyncCustomVideo();
  return ShouldRunFinalShader();
}

bool OnDrawFinalSDRInHDR(reshade::api::command_list*) {
  shader_injection.output_mode = OUTPUT_MODE_SDR_IN_HDR;
  shader_injection.sdr_white_nits = (g_has_sdr_white_nits.load(std::memory_order_relaxed)
                                        ? g_detected_sdr_white_nits.load(std::memory_order_relaxed)
                                        : shader_injection.diffuse_white_nits);
  g_display_mode.store(OutputDisplayMode::kSDRInHDR, std::memory_order_relaxed);
  SyncCustomVideo();
  return ShouldRunFinalShader();
}

bool OnDrawFinalSDRDirect(reshade::api::command_list*) {
  shader_injection.output_mode = OUTPUT_MODE_SDR_DIRECT;
  g_display_mode.store(OutputDisplayMode::kSDR, std::memory_order_relaxed);
  SyncCustomVideo();
  return ShouldRunFinalShader();
}

bool OnDrawFinalSDRLinear(reshade::api::command_list*) {
  shader_injection.output_mode = OUTPUT_MODE_SDR_LINEAR;
  g_display_mode.store(OutputDisplayMode::kSDR, std::memory_order_relaxed);
  SyncCustomVideo();
  return ShouldRunFinalShader();
}

bool OnDrawVideoSDR(reshade::api::command_list*) {
  shader_injection.output_mode = OUTPUT_MODE_SDR_DIRECT;
  g_display_mode.store(OutputDisplayMode::kSDR, std::memory_order_relaxed);
  SyncCustomVideo();
  return true;
}

bool OnDrawVideoHDR(reshade::api::command_list*) {
  if (g_display_mode.load(std::memory_order_relaxed) == OutputDisplayMode::kSDR) {
    shader_injection.output_mode = OUTPUT_MODE_HDR;
    g_display_mode.store(OutputDisplayMode::kHDR, std::memory_order_relaxed);
  }
  if (g_display_mode.load(std::memory_order_relaxed) == OutputDisplayMode::kSDRInHDR) {
    shader_injection.output_mode = OUTPUT_MODE_SDR_IN_HDR;
    shader_injection.sdr_white_nits = (g_has_sdr_white_nits.load(std::memory_order_relaxed)
                                          ? g_detected_sdr_white_nits.load(std::memory_order_relaxed)
                                          : shader_injection.diffuse_white_nits);
  }
  SyncCustomVideo();
  return true;
}

renodx::mods::shader::CustomShaders custom_shaders = [] {
  renodx::mods::shader::CustomShaders shaders = {__ALL_CUSTOM_SHADERS};
  auto final_shaders = MakeFinalShaders(
      &OnDrawFinalHDR, &OnDrawFinalSDRInHDR, &OnDrawFinalSDRDirect, &OnDrawFinalSDRLinear);
  shaders.merge(final_shaders);
  if (auto it = shaders.find(0x383BE7BC); it != shaders.end()) {
    it->second.on_draw = &OnDrawVideoSDR;
  }
  if (auto it = shaders.find(0xF2243CD9); it != shaders.end()) {
    it->second.on_draw = &OnDrawVideoHDR;
  }
  if (auto it = shaders.find(0x876EBC93); it != shaders.end()) {
    it->second.on_draw = &OnDrawVideoHDR;
  }
  return shaders;
}();

const std::string build_date = __DATE__;
const std::string build_time = __TIME__;

float current_settings_mode = 0;

const std::unordered_map<std::string, float> DO_NOT_PRESET_VALUES = {
    {"ToneMapPeakNits", 47.f},
    {"SdrOutputEncoding", 1.f},
    {"ToneMapGameNits", 203.f},
    {"ToneMapUINits", 203.f},
    {"FxFilmGrain", 0.f},
};

const std::unordered_map<std::string, float> VANILLA_PLUS_VALUES = {
    //{"GammaCorrection", 1.f},
    {"ToneMapType", RENODX_TONE_MAP_TYPE_PRISM},
    {"CustomPrismPrimaries", CUSTOM_PRISM_PRIMARIES_VANILLA},
    {"CustomLUTScaling", 0.f},
    {"FxBloomType", CUSTOM_BLOOM_TYPE_VANILLA},
};

renodx::utils::settings::Setting* peak_white_nits_setting = nullptr;
renodx::utils::settings::Setting* diffuse_white_nits_setting = nullptr;
renodx::utils::settings::Settings settings = {
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "Mode: HDR",
        .is_visible = []() { return g_display_mode.load(std::memory_order_relaxed) == OutputDisplayMode::kHDR; },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "Mode: SDR in HDR",
        .is_visible = []() { return g_display_mode.load(std::memory_order_relaxed) == OutputDisplayMode::kSDRInHDR; },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "Mode: SDR",
        .is_visible = []() { return g_display_mode.load(std::memory_order_relaxed) == OutputDisplayMode::kSDR; },
    },
    new renodx::utils::settings::Setting{
        .key = "SettingsMode",
        .binding = &current_settings_mode,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 0.f,
        .can_reset = false,
        .label = "Settings Mode",
        .labels = {"Simple", "Advanced"},
        .is_global = true,
    },
    new renodx::utils::settings::Setting{
        .key = "ToneMapType",
        .binding = &shader_injection.tone_map_type,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = RENODX_TONE_MAP_TYPE_PRISM,
        .can_reset = true,
        .label = "Tone Mapper",
        .section = "Tone Mapping",
        .tooltip = "Selects the tone mapping curve and color processing.",
        .labels = {"Vanilla", "Prism"},
        .parse = [](float value) { return value; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "CustomPrismPrimaries",
        .binding = &shader_injection.custom_prism_primaries,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = CUSTOM_PRISM_PRIMARIES_RECOMMENDED,
        .can_reset = true,
        .label = "Prism Primaries",
        .section = "Tone Mapping",
        .tooltip = "Selects the working primaries used by Prism.",
        .labels = {"Recommended (Custom)", "Vanilla (BT.709)"},
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != RENODX_TONE_MAP_TYPE_VANILLA; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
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
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != RENODX_TONE_MAP_TYPE_VANILLA; },
        .parse = [](float value) {
          if (value == 47.f && detected_peak_nits.has_value()) {
            peak_white_nits_setting->format =
                "Auto (" + std::to_string(static_cast<int>(*detected_peak_nits + 0.5f)) + " nits)";
          } else {
            peak_white_nits_setting->format = (value == 47.f ? "Auto" : "%.0f");
          }
          return (value == 47.f ? detected_peak_nits.value_or(1000.f) : value);
        },
        .on_change = []() {
          auto* setting = peak_white_nits_setting;
          if (setting->value > 47.f && setting->value < 48.f) {
            setting->value = (setting->value < 47.5f ? 47.f : 48.f);
          }
        },
        .is_visible = []() { return g_display_mode.load(std::memory_order_relaxed) == OutputDisplayMode::kHDR; },
        .is_logarithmic = true,
    },
    new renodx::utils::settings::Setting{
        .key = "SdrOutputEncoding",
        .binding = &shader_injection.sdr_output_encoding,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 1.f,
        .label = "SDR Output Encoding",
        .section = "Tone Mapping",
        .labels = {"sRGB", "2.2", "2.4"},
        .is_visible = []() { return g_display_mode.load(std::memory_order_relaxed) != OutputDisplayMode::kHDR; },
    },
    diffuse_white_nits_setting = new renodx::utils::settings::Setting{
        .key = "ToneMapGameNits",
        .binding = &shader_injection.diffuse_white_nits,
        .default_value = 203.f,
        .can_reset = true,
        .label = "Game Brightness",
        .section = "Tone Mapping",
        .tooltip = "Sets the value of 100% white in nits",
        .min = 80.f,
        .max = 500.f,
        .is_enabled = []() {
          return g_display_mode.load(std::memory_order_relaxed) == OutputDisplayMode::kSDRInHDR
                 || RENODX_TONE_MAP_TYPE != RENODX_TONE_MAP_TYPE_VANILLA;
        },
        .is_visible = []() {
          const auto mode = g_display_mode.load(std::memory_order_relaxed);
          return mode == OutputDisplayMode::kHDR
                 || (mode == OutputDisplayMode::kSDRInHDR && !g_has_sdr_white_nits.load(std::memory_order_relaxed));
        },
    },
    new renodx::utils::settings::Setting{
        .key = "ToneMapUINits",
        .binding = &shader_injection.graphics_white_nits,
        .default_value = 203.f,
        .label = "UI Brightness",
        .section = "Tone Mapping",
        .tooltip = "Sets the brightness of UI and HUD elements in nits",
        .min = 80.f,
        .max = 500.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != RENODX_TONE_MAP_TYPE_VANILLA; },
        .is_visible = []() { return g_display_mode.load(std::memory_order_relaxed) == OutputDisplayMode::kHDR; },
    },
    new renodx::utils::settings::Setting{
        .key = "GammaCorrection",
        .binding = &shader_injection.gamma_correction,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 0.f,
        .label = "SDR EOTF Emulation",
        .section = "Tone Mapping",
        .tooltip = "Emulates the encoding mismatch created when using Ultra or Extreme presets on an SDR screen. It's hard to say which mode is more correct.",
        .labels = {"Off", "2.2"},
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != RENODX_TONE_MAP_TYPE_VANILLA; },
        .is_visible = []() { return g_display_mode.load(std::memory_order_relaxed) == OutputDisplayMode::kHDR && current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "GammaCorrectionUI",
        .binding = &shader_injection.gamma_correction_ui,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 1.f,
        .label = "UI SDR EOTF Emulation",
        .section = "Tone Mapping",
        .tooltip = "Emulates the encoding mismatch created when using Ultra or Extreme presets on an SDR screen. Due to how the UI was likely authored, it's almost certainly correct to have this enabled.",
        .labels = {"Off", "2.2"},
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != RENODX_TONE_MAP_TYPE_VANILLA; },
        .is_visible = []() { return g_display_mode.load(std::memory_order_relaxed) == OutputDisplayMode::kHDR && current_settings_mode >= 1.f; },
    },
    // new renodx::utils::settings::Setting{
    //     .key = "CustomClampType",
    //     .binding = &shader_injection.custom_clamp_type,
    //     .value_type = renodx::utils::settings::SettingValueType::INTEGER,
    //     .default_value = 0.f,
    //     .label = "Overshoot Clamp",
    //     .section = "Tone Mapping",
    //     .tooltip = "Controls how overshoot is clamped. Impact is scene dependent.\nPer Channel means each channel is clipped invidually, skewing to white. Matches SDR LUT overshoot behavior.\nMax Channel scales all channels based on whether any channel is at the clip point. Hue preserving.",
    //     .labels = {"Per Channel", "Max Channel"},
    //     .is_enabled = []() { return RENODX_TONE_MAP_TYPE != RENODX_TONE_MAP_TYPE_VANILLA; },
    //     .is_visible = []() { return settings[0]->GetValue() >= 1; },
    // },
    //     new renodx::utils::settings::Setting{
    //     .key = "TonemapUnderUI",
    //     .binding = &shader_injection.tonemap_under_ui,
    //     .value_type = renodx::utils::settings::SettingValueType::INTEGER,
    //     .default_value = 1.f,
    //     .label = "Tone Map Under UI",
    //     .section = "Tone Mapping",
    //     .tooltip = "Applies tone mapping under UI elements.",
    //     .labels = {"Off", "On"},
    //     .is_enabled = []() { return RENODX_TONE_MAP_TYPE != RENODX_TONE_MAP_TYPE_VANILLA; },
    //     .is_visible = []() { return settings[0]->GetValue() >= 1; },
    // },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "Recommended",
        .section = "Presets",
        .group = "button-line-1",
        .on_change = []() {
          for (auto setting : settings) {
            if (setting->key.empty()) continue;
            if (!setting->can_reset) continue;
            if (setting->is_global) continue;
            if (DO_NOT_PRESET_VALUES.contains(setting->key)) continue;
            renodx::utils::settings::UpdateSetting(setting->key, setting->default_value);
          }
        },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "Vanilla+",
        .section = "Presets",
        .group = "button-line-1",
        .on_change = []() {
          for (auto* setting : settings) {
            if (setting->key.empty()) continue;
            if (!setting->can_reset) continue;
            if (setting->is_global) continue;
            if (DO_NOT_PRESET_VALUES.contains(setting->key)) continue;
            if (VANILLA_PLUS_VALUES.contains(setting->key)) {
              renodx::utils::settings::UpdateSetting(setting->key, VANILLA_PLUS_VALUES.at(setting->key));
            } else {
              renodx::utils::settings::UpdateSetting(setting->key, setting->default_value);
            }
          }
        },
    },
    // new renodx::utils::settings::Setting{
    //     .key = "SceneGradeScaling",
    //     .binding = &shader_injection.scene_grade_scaling,
    //     .value_type = renodx::utils::settings::SettingValueType::INTEGER,
    //     .default_value = 0.f,
    //     .label = "Tone Map Scaling",
    //     .section = "Advanced Tone Mapping Properties",
    //     .tooltip = "Controls working space for the tone mapper.\nLuminance+ scales by luminance with the chrominance and hue of per channel in BT.709.\nLMS Per Channel scales each channel in LMS space, which has its own unique look.",
    //     .labels = {"Luminance+", "LMS Per Channel"},
    //     .is_enabled = []() { return RENODX_TONE_MAP_TYPE != RENODX_TONE_MAP_TYPE_VANILLA; },
    //     .is_visible = []() { return settings[0]->GetValue() >= 1; },
    // },
    // new renodx::utils::settings::Setting{
    //     .key = "SceneGradeSaturationCorrection",
    //     .binding = &shader_injection.scene_grade_saturation_correction,
    //     .default_value = 100.f,
    //     .label = "Saturation Correction",
    //     .section = "Advanced Tone Mapping Properties",
    //     .tooltip = "Adjusts the amount of saturation taken from per channel tone mapping.",
    //     .min = 0.f,
    //     .max = 100.f,
    //     .is_enabled = []() { return SCENE_GRADE_SCALING == 0; },
    //     .parse = [](float value) { return value * 0.01f; },
    //     .is_visible = []() { return settings[0]->GetValue() >= 1; },
    // },
    //     new renodx::utils::settings::Setting{
    //     .key = "SceneGradeHueShift",
    //     .binding = &shader_injection.scene_grade_hue_shift,
    //     .default_value = 50.f,
    //     .label = "Hue Shift",
    //     .section = "Advanced Tone Mapping Properties",
    //     .tooltip = "Adjusts the hue caused by per channel tone mapping.",
    //     .min = 0.f,
    //     .max = 100.f,
    //     .is_enabled = []() { return SCENE_GRADE_SCALING == 0; },
    //     .parse = [](float value) { return value * 0.01f; },
    //     .is_visible = []() { return settings[0]->GetValue() >= 1; },
    // },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeExposure",
        .binding = &shader_injection.tone_map_exposure,
        .default_value = 1.f,
        .label = "Exposure",
        .section = "Color Grading",
        .max = 2.f,
        .format = "%.2f",
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != RENODX_TONE_MAP_TYPE_VANILLA; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeHighlights",
        .binding = &shader_injection.tone_map_highlights,
        .default_value = 50.f,
        .label = "Highlight Intensity",
        .section = "Color Grading",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != RENODX_TONE_MAP_TYPE_VANILLA; },
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return current_settings_mode >= 1; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeHighlightContrast",
        .binding = &shader_injection.tone_map_highlight_contrast,
        .default_value = 50.f,
        .label = "Highlight Definition",
        .section = "Color Grading",
        .tooltip = "Controls contrast above the tonal anchor.",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != RENODX_TONE_MAP_TYPE_VANILLA; },
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeContrast",
        .binding = &shader_injection.tone_map_contrast,
        .default_value = 50.f,
        .label = "Contrast",
        .section = "Color Grading",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != RENODX_TONE_MAP_TYPE_VANILLA; },
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeShadowContrast",
        .binding = &shader_injection.tone_map_shadow_contrast,
        .default_value = 50.f,
        .label = "Shadow Softness",
        .section = "Color Grading",
        .tooltip = "Controls contrast below the tonal anchor.",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != RENODX_TONE_MAP_TYPE_VANILLA; },
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeShadows",
        .binding = &shader_injection.tone_map_shadows,
        .default_value = 50.f,
        .label = "Shadow Brightness",
        .section = "Color Grading",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != RENODX_TONE_MAP_TYPE_VANILLA; },
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeFlare",
        .binding = &shader_injection.tone_map_flare,
        .default_value = 0.f,
        .label = "Deep Shadow",
        .section = "Color Grading",
        .tooltip = "Controls deep shadow attenuation.",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != RENODX_TONE_MAP_TYPE_VANILLA; },
        .parse = [](float value) { return std::pow(std::clamp(value * 0.01f, 0.f, 1.f), 5.f); },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeSaturation",
        .binding = &shader_injection.tone_map_saturation,
        .default_value = 50.f,
        .label = "Saturation",
        .section = "Color Grading",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != RENODX_TONE_MAP_TYPE_VANILLA; },
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeHighlightSaturation",
        .binding = &shader_injection.tone_map_highlight_saturation,
        .default_value = 50.f,
        .label = "Highlight Saturation",
        .section = "Color Grading",
        .tooltip = "Adds or removes highlight color.",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != RENODX_TONE_MAP_TYPE_VANILLA; },
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeBlowout",
        .binding = &shader_injection.tone_map_blowout,
        .default_value = 0.f,
        .label = "Blowout",
        .section = "Color Grading",
        .tooltip = "Adds highlight desaturation due to overexposure.",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != RENODX_TONE_MAP_TYPE_VANILLA; },
        .parse = [](float value) { return fmax(0.0001f, value * 0.01f); },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeWhitePointKelvin",
        .binding = &shader_injection.color_temp_kelvin,
        .default_value = 65.f,
        .can_reset = true,
        .label = "White Point",
        .section = "Color Grading",
        .tooltip = "Adjusts white point.\n"
                   "6500 K = neutral. Higher values are cooler, lower values are warmer.",
        .min = 40.f,
        .max = 93.f,
        .format = "%.0f00K",
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != RENODX_TONE_MAP_TYPE_VANILLA; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },

    new renodx::utils::settings::Setting{
        .key = "CustomLUTStrength",
        .binding = &shader_injection.custom_lut_strength,
        .default_value = 100.f,
        .label = "LUT Strength",
        .section = "Color Grading",
        .tooltip = "Controls the strength of the game's color grading LUT while preserving fade-to-black transitions.",
        .max = 100.f,
        .parse = [](float value) { return value * 0.01f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "CustomLUTScaling",
        .binding = &shader_injection.custom_lut_scaling,
        .default_value = 100.f,
        .label = "LUT Scaling",
        .section = "Color Grading",
        .max = 100.f,
        .parse = [](float value) { return value * 0.01f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    //     new renodx::utils::settings::Setting{
    //     .key = "CustomLUTScalingBrightness",
    //     .binding = &shader_injection.custom_lut_scaling_brightness,
    //     .default_value = 0.f,
    //     .label = "LUT Scaling Brightness",
    //     .section = "Color Grading",
    //     .max = 100.f,
    //     .is_enabled = []() { return RENODX_TONE_MAP_TYPE != RENODX_TONE_MAP_TYPE_VANILLA && CUSTOM_LUT_SCALING > 0.f; },
    //     .parse = [](float value) { return value * 0.01f; },
    //     .is_visible = []() { return current_settings_mode >= 1.f; },
    // },

    new renodx::utils::settings::Setting{
        .key = "FxFilmGrain",
        .binding = &shader_injection.custom_film_grain,
        .default_value = 10.f,
        .label = "FilmGrain",
        .section = "Effects",
        .tooltip = "Controls new perceptual film grain. Reduces banding. 0 = Vanilla.",
        .max = 100.f,
        .parse = [](float value) { return value * 0.01f; },
        //.is_visible = []() { return current_settings_mode >= 1.f; },
    },

    new renodx::utils::settings::Setting{
        .key = "Video Improvements",
        .binding = &custom_video_hdr,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 2.f,
        .label = "Prerendered Video",
        .section = "Effects",
        .tooltip = "Fixes pre-rendered video playback with optional inverse tone mapping. Subtle = 2x game brightness, Strong = peak brightness.",
        .labels = {"Vanilla", "Fixed", "Fixed + Subtle ITM", "Fixed + Strong ITM"},
        .parse = [](float value) { return value; },
        .on_change = []() { SyncCustomVideo(); },
        .on_change_value = [](float, float) { SyncCustomVideo(); },
        .is_visible = []() { return current_settings_mode >= 1.f && g_display_mode.load(std::memory_order_relaxed) == OutputDisplayMode::kHDR; },
    },
    new renodx::utils::settings::Setting{
        .key = "VideoImprovementsSdr",
        .binding = &custom_video_sdr,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 1.f,
        .label = "Prerendered Video",
        .section = "Effects",
        .tooltip = "Fixes pre-rendered video playback black levels and gamma.",
        .labels = {"Vanilla", "Fixed"},
        .parse = [](float value) { return value; },
        .on_change = []() { SyncCustomVideo(); },
        .on_change_value = [](float, float) { SyncCustomVideo(); },
        .is_visible = []() { return current_settings_mode >= 1.f && g_display_mode.load(std::memory_order_relaxed) != OutputDisplayMode::kHDR; },
    },
    new renodx::utils::settings::Setting{
        .key = "FxBloomType",
        .binding = &shader_injection.custom_bloom_type,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = CUSTOM_BLOOM_TYPE_ENERGY_CONSERVING,
        .label = "Bloom Type",
        .section = "Effects",
        .tooltip = "Vanilla adds bloom on top of the scene. Energy Conserving blends bloom via Froyok-style linear interpolation to preserve highlight energy.",
        .labels = {"Vanilla (Additive)", "Energy Conserving"},
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "FxBloom",
        .binding = &shader_injection.custom_bloom_strength,
        .default_value = 50.f,
        .label = "Bloom",
        .section = "Effects",
        .max = 100.f,
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },

    new renodx::utils::settings::Setting{
        .key = "FxLensDirt",
        .binding = &shader_injection.custom_lens_dirt_strength,
        .default_value = 50.f,
        .label = "Lens Dirt",
        .section = "Effects",
        .max = 100.f,
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },

    new renodx::utils::settings::Setting{
        .key = "FxDoF",
        .binding = &shader_injection.custom_dof_strength,
        .default_value = 50.f,
        .label = "Depth of Field",
        .section = "Effects",
        .max = 100.f,
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },

    new renodx::utils::settings::Setting{
        .key = "FxSharpening",
        .binding = &shader_injection.custom_sharpening_strength,
        .default_value = 50.f,
        .label = "Sharpening",
        .section = "Effects",
        .max = 100.f,
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },

    new renodx::utils::settings::Setting{
        .key = "FxMotionBlur",
        .binding = &shader_injection.custom_motion_blur_strength,
        .default_value = 50.f,
        .label = "Motion Blur",
        .section = "Effects",
        .max = 100.f,
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    //     new renodx::utils::settings::Setting{
    //     .key = "FxVignette",
    //     .binding = &shader_injection.custom_vignette,
    //     .default_value = 100.f,
    //     .label = "Vignette",
    //     .section = "Effects",
    //     .tooltip = "Adjusts vignette strength.",
    //     .max = 100.f,
    //     .parse = [](float value) { return value * 0.01f; },
    //     .is_visible = []() { return current_settings_mode >= 1.f; },
    // },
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
    // new renodx::utils::settings::Setting{
    //     .value_type = renodx::utils::settings::SettingValueType::BUTTON,
    //     .label = "Vanilla+",
    //     .section = "Presets",
    //     .group = "button-line-1",
    //     .on_change = []() {
    //       for (auto* setting : settings) {
    //         if (setting->key.empty()) continue;
    //         if (!setting->can_reset) continue;
    //         if (setting->is_global) continue;
    //         renodx::utils::settings::UpdateSetting(setting->key, setting->default_value);
    //       }
    //     },
    // },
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
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "Game mod by Jon (OopyDoopy/Kickfister), RenoDX Framework by Shortfuse",
        .section = "About",
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "Special thanks to Musa for his help with this.",
        .section = "About",
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "This build was compiled on " + build_date + " at " + build_time + ".",
        .section = "About",
    },
};

void OnPresetOff() {
  renodx::utils::settings::UpdateSetting("CustomLUTStrength", 100.f);
  renodx::utils::settings::UpdateSetting("CustomLUTScaling", 0.f);
  renodx::utils::settings::UpdateSetting("ToneMapType", 0.f);
  renodx::utils::settings::UpdateSetting("CustomPrismPrimaries", CUSTOM_PRISM_PRIMARIES_RECOMMENDED);
  renodx::utils::settings::UpdateSetting("ToneMapPeakNits", 47.f);
  renodx::utils::settings::UpdateSetting("ToneMapGameNits", 203.f);
  renodx::utils::settings::UpdateSetting("ToneMapUINits", 203.f);
  renodx::utils::settings::UpdateSetting("GammaCorrection", 0.f);

  renodx::utils::settings::UpdateSetting("ColorGradeExposure", 1.f);
  renodx::utils::settings::UpdateSetting("ColorGradeHighlights", 50.f);
  renodx::utils::settings::UpdateSetting("ColorGradeShadows", 50.f);
  renodx::utils::settings::UpdateSetting("ColorGradeContrast", 50.f);
  renodx::utils::settings::UpdateSetting("ColorGradeSaturation", 50.f);
  renodx::utils::settings::UpdateSetting("ColorGradeBlowout", 0.f);
  renodx::utils::settings::UpdateSetting("ColorGradeFlare", 0.f);
  renodx::utils::settings::UpdateSetting("ColorGradeHighlightContrast", 50.f);
  renodx::utils::settings::UpdateSetting("ColorGradeShadowContrast", 50.f);
  renodx::utils::settings::UpdateSetting("ColorGradeHighlightSaturation", 50.f);
  renodx::utils::settings::UpdateSetting("ColorGradeWhitePointKelvin", 65.f);
  // renodx::utils::settings::UpdateSetting("SwapChainCustomColorSpace", 0.f);

  renodx::utils::settings::UpdateSetting("FxFilmGrain", 0.f);
  renodx::utils::settings::UpdateSetting("Video Improvements", 0.f);
  renodx::utils::settings::UpdateSetting("VideoImprovementsSdr", 0.f);
  SyncCustomVideo();
  renodx::utils::settings::UpdateSetting("FxBloomType", CUSTOM_BLOOM_TYPE_VANILLA);
  renodx::utils::settings::UpdateSetting("FxBloom", 50.f);
  renodx::utils::settings::UpdateSetting("FxLensDirt", 50.f);
  renodx::utils::settings::UpdateSetting("FxDoF", 50.f);
  renodx::utils::settings::UpdateSetting("FxSharpening", 50.f);
  renodx::utils::settings::UpdateSetting("FxMotionBlur", 50.f);
  // renodx::utils::settings::UpdateSetting("FxVignette", 100.f);
}

void OnInitSwapchain(reshade::api::swapchain* swapchain, bool) {
  const bool is_hdr_swapchain = renodx::utils::swapchain::IsHDRColorSpace(swapchain);
  if (!is_hdr_swapchain) {
    g_display_mode.store(OutputDisplayMode::kSDR, std::memory_order_relaxed);
    shader_injection.output_mode = OUTPUT_MODE_SDR_DIRECT;
  } else if (g_display_mode.load(std::memory_order_relaxed) == OutputDisplayMode::kSDR) {
    g_display_mode.store(OutputDisplayMode::kHDR, std::memory_order_relaxed);
    shader_injection.output_mode = OUTPUT_MODE_HDR;
  }
  SyncCustomVideo();
  detected_peak_nits = renodx::utils::swapchain::GetPeakNits(swapchain);
  const auto sdr_white_nits = renodx::utils::swapchain::GetSDRWhiteNits(swapchain);
  if (sdr_white_nits.has_value()) {
    g_detected_sdr_white_nits.store(*sdr_white_nits, std::memory_order_relaxed);
  }
  g_has_sdr_white_nits.store(sdr_white_nits.has_value(), std::memory_order_relaxed);
  shader_injection.peak_white_nits = peak_white_nits_setting->parse(peak_white_nits_setting->GetValue());
  shader_injection.sdr_white_nits = sdr_white_nits.value_or(shader_injection.diffuse_white_nits);
}

}  // namespace

extern "C" __declspec(dllexport) constexpr const char* NAME = "RenoDX | Metro Exodus";
extern "C" __declspec(dllexport) constexpr const char* DESCRIPTION = "RenoDX for Metro Exodus";

BOOL APIENTRY DllMain(HMODULE h_module, DWORD fdw_reason, LPVOID lpv_reserved) {
  switch (fdw_reason) {
    case DLL_PROCESS_ATTACH:
      if (!reshade::register_addon(h_module)) return FALSE;
      reshade::register_event<reshade::addon_event::init_swapchain>(OnInitSwapchain);
      // while (IsDebuggerPresent() == 0) Sleep(100);

      renodx::mods::shader::expected_constant_buffer_space = 50;
      renodx::mods::shader::expected_constant_buffer_index = 13;
      renodx::mods::shader::use_root_signature_cbv = true;

      renodx::mods::swapchain::force_borderless = true;
      renodx::mods::swapchain::prevent_full_screen = true;

      renodx::utils::random::binds.push_back(&shader_injection.custom_random);  // film grain

      // renodx::mods::shader::revert_constant_buffer_ranges = true;

      // renodx::mods::swapchain::use_resource_cloning = true;
      // renodx::mods::swapchain::swap_chain_proxy_vertex_shader = __swap_chain_proxy_vertex_shader;
      // renodx::mods::swapchain::swap_chain_proxy_pixel_shader = __swap_chain_proxy_pixel_shader;

      // renodx::mods::swapchain::swapchain_proxy_revert_state = true;

      renodx::mods::shader::allow_multiple_push_constants = true;
      renodx::mods::shader::force_pipeline_cloning = true;
      // renodx::mods::shader::on_create_pipeline_layout = [](auto, auto params) {
      //     return static_cast<bool>(params.size() < 20);
      // };
      // renodx::mods::shader::use_pipeline_layout_cloning = true;
      // renodx::mods::swapchain::use_resource_cloning = true;

      // renodx::utils::shader::use_replace_async = true;

      // renodx::mods::swapchain::swap_chain_upgrade_targets.push_back({
      //     .old_format = reshade::api::format::r8g8b8a8_typeless,
      //     .new_format = reshade::api::format::r16g16b16a16_float,
      // });

      break;
    case DLL_PROCESS_DETACH:
      reshade::unregister_event<reshade::addon_event::init_swapchain>(OnInitSwapchain);

      reshade::unregister_addon(h_module);
      break;
  }

  renodx::utils::settings::Use(fdw_reason, &settings, &OnPresetOff, &SyncCustomVideo);
  renodx::mods::shader::Use(fdw_reason, custom_shaders, &shader_injection);
  renodx::utils::random::Use(fdw_reason);
  // renodx::mods::swapchain::Use(fdw_reason);

  return TRUE;
}
