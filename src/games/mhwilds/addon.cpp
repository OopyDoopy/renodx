/*
 * Copyright (C) 2023 Carlos Lopez
 * SPDX-License-Identifier: MIT
 */

#define ImTextureID ImU64

#define DEBUG_LEVEL_0
// #define DEBUG_LEVEL_1
// #define DEBUG_LEVEL_2

#define RENODX_MODS_SWAPCHAIN_VERSION 2

#include <algorithm>
#include <atomic>
#include <cstdint>
#include <optional>

#include <embed/shaders.h>

#include <deps/imgui/imgui.h>
#include <include/reshade.hpp>

#include "../../mods/shader.hpp"
#include "../../mods/swapchain.hpp"
#include "../../utils/platform.hpp"
#include "../../utils/random.hpp"
#include "../../utils/settings.hpp"
#include "../../utils/swapchain.hpp"
#include "./shared.h"

namespace {

ShaderInjectData shader_injection;
bool any_postprocess_shader_drawn = false;
bool any_output_shader_drawn = false;
bool any_ui_shader_drawn = false;

bool draw_warning_no_postprocess_shader = false;
bool draw_warning_no_output_shader = false;
bool draw_warning_no_ui_shader = false;

renodx::utils::settings::Setting* status_setting = nullptr;
std::string status_message = "GOOD";
int status_tint = 0x00FF00;
int draw_counter = 0;  // Count draws to only run the check after a number of frames, preventing framegen issues.

#define RareExposureShaderEntry(value)           \
  {                                              \
      value,                                     \
      {                                          \
          .crc32 = value,                        \
          .code = __##value,                     \
          .on_draw = [](auto cmd_list) {         \
            any_postprocess_shader_drawn = true; \
            return true;                         \
          },                                     \
      },                                         \
  }

#define TypicalExposureShaderEntry(value)        \
  {                                              \
      value,                                     \
      {                                          \
          .crc32 = value,                        \
          .code = __##value,                     \
          .on_drawn = [](auto cmd_list) {        \
            any_postprocess_shader_drawn = true; \
            return true;                         \
          },                                     \
      },                                         \
  }
#define OutputShaderEntry(value)            \
  {                                         \
      value,                                \
      {                                     \
          .crc32 = value,                   \
          .code = __##value,                \
          .on_drawn = [](auto cmd_list) {   \
            any_output_shader_drawn = true; \
            return true;                    \
          },                                \
      },                                    \
  }
#define UIShaderEntry(value)              \
  {                                       \
      value,                              \
      {                                   \
          .crc32 = value,                 \
          .code = __##value,              \
          .on_drawn = [](auto cmd_list) { \
            any_ui_shader_drawn = true;   \
            return true;                  \
          },                              \
      },                                  \
  }
float blurred_luminance = 1;
std::atomic<float> last_lutbuilder_vanilla_fixes = -1.f;

renodx::mods::shader::CustomShaders custom_shaders = {
    // Outputs
    OutputShaderEntry(0xE73DF341),
    OutputShaderEntry(0xBC05143A),
    OutputShaderEntry(0xC584376B),
    OutputShaderEntry(0x8F04163E),

    // lutbuilder
    {
        0x7B84049A,
        {
            .crc32 = 0x7B84049A,
            .code = __0x7B84049A,
            .on_drawn = [](auto* cmd_list) {
              last_lutbuilder_vanilla_fixes.store(shader_injection.vanilla_fixes, std::memory_order_relaxed);
              return true;
            },
        },
    },
    // LutbuilderShaderEntry(0x7B84049A),
    // LutbuilderShaderEntry(0xC38C23F4),

    // UI
    UIShaderEntry(0x8286B55C),
    UIShaderEntry(0x04039750),
    UIShaderEntry(0x5ABF256F),

    // Post Process
    // TypicalExposureShaderEntry(0xEE56E73B),
    // TypicalExposureShaderEntry(0xE188DA93),
    TypicalExposureShaderEntry(0x89476799),
    // TypicalExposureShaderEntry(0xF06499FE),
    // TypicalExposureShaderEntry(0x8CAFE864),
    TypicalExposureShaderEntry(0x441E59B3),
    TypicalExposureShaderEntry(0x61F644A4),
    TypicalExposureShaderEntry(0x2B137341),
    TypicalExposureShaderEntry(0x53166004),

    // Post Process Latest
    TypicalExposureShaderEntry(0xAEEBE9F6),
    TypicalExposureShaderEntry(0x377432D2),
    TypicalExposureShaderEntry(0x2FAA3FEA),
    TypicalExposureShaderEntry(0x97AF34B6),
    TypicalExposureShaderEntry(0xEEB1F2A0),
    TypicalExposureShaderEntry(0x1D561E23),
    TypicalExposureShaderEntry(0x767D0361),
    TypicalExposureShaderEntry(0x0D6C8B3D),
    TypicalExposureShaderEntry(0x9C118676),
    TypicalExposureShaderEntry(0x29DD5BC9),
    TypicalExposureShaderEntry(0x6A14E51E),
    TypicalExposureShaderEntry(0x73A5953D),
    TypicalExposureShaderEntry(0xA2A508FF),
    TypicalExposureShaderEntry(0x2B57DA59),
    TypicalExposureShaderEntry(0xE706CD8E),
    TypicalExposureShaderEntry(0x2E55C7F0),

    // Exposure
    // RareExposureShaderEntry(0x4905680A),
    RareExposureShaderEntry(0xE40162EC),
    RareExposureShaderEntry(0xCA92B46C),
    RareExposureShaderEntry(0x18AF8A1A),

    // Sharpness
    CustomShaderEntry(0x7C1469E8),
    CustomShaderEntry(0xC8169712),
    // CustomShaderEntry(0x243CA65C),

    // Sharpening (Bypass)
    {
        0x243CA65C,
        {
            .crc32 = 0x243CA65C,
            .on_draw = [](auto* cmd_list) {
              return blurred_luminance == 1.f;
            },
        },
    },
    {
        0x87077D36,
        {
            .crc32 = 0x87077D36,
            .on_draw = [](auto* cmd_list) {
              return blurred_luminance == 1.f;
            },
        },
    },
};

const std::string build_date = __DATE__;
const std::string build_time = __TIME__;

float current_settings_mode = 0;
float developer_mode_enabled = 0.f;
auto last_is_hdr = false;
std::optional<float> detected_peak_nits;

bool IsPrismDeveloperMenuVisible() {
  return developer_mode_enabled != 0.f
         && current_settings_mode >= 3.f
         && RENODX_TONE_MAP_TYPE == 1.f;
}


renodx::utils::settings::Setting* peak_white_nits_setting = nullptr;
renodx::utils::settings::Setting* diffuse_white_nits_setting = nullptr;
void OnPresetOff() {
  renodx::utils::settings::UpdateSetting("ToneMapType", 0.f);
  renodx::utils::settings::UpdateSetting("ToneMapCurve", 0.f);
  renodx::utils::settings::UpdateSetting("FxBlurredLuminance", 1.f);
  renodx::utils::settings::UpdateSetting("ToneMapPeakNits", 47.f);
  renodx::utils::settings::UpdateSetting("ToneMapGameNits", 203.f);
  renodx::utils::settings::UpdateSetting("ToneMapUINits", 203.f);
  renodx::utils::settings::UpdateSetting("SDRLUTEncoding", 1.f);
  renodx::utils::settings::UpdateSetting("CustomToneMapParameters", 0.f);
  renodx::utils::settings::UpdateSetting("VanillaFixes", 0.f);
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
  renodx::utils::settings::UpdateSetting("ColorGradeMidGrayIn", 0.18f);
  renodx::utils::settings::UpdateSetting("ColorGradeMidGrayOut", 0.18f);
  renodx::utils::settings::UpdateSetting("ColorGradeWhitePointKelvin", 65.f);
  renodx::utils::settings::UpdateSetting("FxFXAA", 1.f);
  renodx::utils::settings::UpdateSetting("PrismMatrixSource", 0.f);
  renodx::utils::settings::UpdateSetting("ColorGradeLUTColorStrength", 100.f);
  renodx::utils::settings::UpdateSetting("FxLUTScaling", 0.f);
  renodx::utils::settings::UpdateSetting("FxFilmGrain", 0.f);
  renodx::utils::settings::UpdateSetting("FxVignette", 50.f);
  renodx::utils::settings::UpdateSetting("FxLensDistortion", 1.f);
  renodx::utils::settings::UpdateSetting("FxSharpness", 0.f);
  renodx::utils::settings::UpdateSetting("FxLocalExposureHighlights", 100.f);
  renodx::utils::settings::UpdateSetting("FxLocalExposureShadows", 100.f);
  renodx::utils::settings::UpdateSetting("FxLocalExposureDetail", 100.f);
  renodx::utils::settings::UpdateSetting("FxLocalExposureMidGrey", 100.f);

}

renodx::utils::settings::Settings settings = {
    new renodx::utils::settings::Setting{
        .key = "SettingsMode",
        .binding = &current_settings_mode,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 0.f,
        .can_reset = false,
        .label = "Settings Mode",
        .labels = {"Simple", "Intermediate", "Advanced", "Developer"},
        .is_global = true,
    },
      new renodx::utils::settings::Setting{
        .key = "MonsterHunterWildsDeveloperMode",
        .binding = &developer_mode_enabled,
        .value_type = renodx::utils::settings::SettingValueType::BOOLEAN,
        .default_value = 0.f,
        .can_reset = false,
        .label = "Developer Mode",
        .is_global = true,
        .is_visible = []() { return false; },
      },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "Recommended",
        .section = "Presets",
        .group = "preset-buttons",
        .tooltip = "Applies the default recommended RenoDX settings.",
        .on_change = []() {
          renodx::utils::settings::ResetSettings();
        },
        .is_visible = []() { return last_is_hdr; },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "Vanilla+",
        .section = "Presets",
        .group = "preset-buttons",
        .tooltip = "Fixes the Vanilla HDR code to behave more accurately. This does not fully match SDR.",
        .on_change = []() {
          OnPresetOff();
          renodx::utils::settings::UpdateSetting("VanillaFixes", 1.f);
          renodx::utils::settings::UpdateSetting("FxBlurredLuminance", 0.f);
          renodx::utils::settings::UpdateSetting("FxFXAA", 0.f);
        },
        .is_visible = []() { return last_is_hdr; },
    },
    new renodx::utils::settings::Setting{
        .key = "ToneMapType",
      .binding = &shader_injection.tone_map_type,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 1.f,
        .can_reset = true,
        .label = "Tone Mapper",
        .section = "Tone Mapping",
        .tooltip = "Sets the tone mapper type. Vanilla keeps the game's original tone mapping. Prism replaces the game's tone mapper with our custom tone mapper.",
        .labels = {"Vanilla", "Prism"},
        //.is_enabled = []() { return last_is_hdr; },
        .parse = [](float value) { return value; },
        .is_visible = []() { return current_settings_mode >= 2.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ToneMapCurve",
      .binding = &shader_injection.tone_map_curve,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 0.f,
        .can_reset = true,
        .label = "Tone Curve",
        .section = "Tone Mapping",
        .tooltip = "Recommended uses a hand tuned preset for slider values.\nCustom uses all neutral values and requires heavy adjustment.",
        .labels = {"Recommended", "Custom"},
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 1.f; },
        .is_visible = []() { return current_settings_mode >= 2.f && RENODX_TONE_MAP_TYPE == 1.f; },
    },
    peak_white_nits_setting = new renodx::utils::settings::Setting{
        .key = "ToneMapPeakNits",
        .binding = &shader_injection.peak_white_nits,
        .default_value = 47.f,
        .can_reset = true,
        .label = "Peak Brightness",
        .section = "Tone Mapping",
        .tooltip = "Sets the peak white in nits. Auto uses the detected display peak, or 1000 nits if detection fails.",
        .min = 47.f,
        .max = 10000.f,
        .is_enabled = []() { return last_is_hdr && RENODX_TONE_MAP_TYPE != 0.f; },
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
          if (peak_white_nits_setting->value > 47.f && peak_white_nits_setting->value < 48.f) {
            peak_white_nits_setting->value = (peak_white_nits_setting->value < 47.5f ? 47.f : 48.f);
          }
        },
        .is_visible = []() { return current_settings_mode >= 0 && last_is_hdr; },
        .is_logarithmic = true,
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
        .is_enabled = []() { return last_is_hdr && RENODX_TONE_MAP_TYPE != 0.f; },
        .is_visible = []() { return last_is_hdr; },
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
        .is_enabled = []() { return last_is_hdr && RENODX_TONE_MAP_TYPE != 0.f; },
        .is_visible = []() { return last_is_hdr; },
    },
    new renodx::utils::settings::Setting{
        .key = "SDRLUTEncoding",
      .binding = &shader_injection.sdr_encoding,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 1.f,
        .can_reset = true,
        .label = "Display Gamma",
        .section = "Tone Mapping",
        .tooltip = "Selects the transfer function used by the custom SDR output. If unsure, 2.2 is probably correct.",
        .labels = {"sRGB", "2.2", "2.4"},
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 1.f; },
        .parse = [](float value) { return value; },
        .is_visible = []() { return !last_is_hdr && RENODX_TONE_MAP_TYPE == 1.f; },
    },
    //     new renodx::utils::settings::Setting{
    //     .key = "SDREOTFEmulation",
    //     .binding = &shader_injection.custom_gamma_correction,
    //     .value_type = renodx::utils::settings::SettingValueType::INTEGER,
    //     .default_value = 1.f,
    //     .label = "SDR EOTF Emulation",
    //     .section = "Tone Mapping",
    //     .tooltip = "Gamma Correction emulating the gamma mismatch on SDR displays",
    //     .labels = {"Off", "2.2", "2.4"},
    //     .is_enabled = []() { return shader_injection.tone_map_type != 0 && last_is_hdr; },
    //     .is_visible = []() { return last_is_hdr; },
    // },
    new renodx::utils::settings::Setting{
        .key = "CustomToneMapParameters",
      .binding = &shader_injection.tone_map_parameters,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 1.f,
        .can_reset = true,
        .label = "Tone Map Parameters",
        .section = "Tone Mapping",
        .tooltip = "Adjusts the game's tonemapping parameters to be faithful to SDR or to custom values we prefer.",
        .labels = {"Vanilla", "Custom"},
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 0.f; },
        .is_visible = []() { return current_settings_mode >= 1.f && RENODX_TONE_MAP_TYPE == 0.f && !last_is_hdr; },
    },
    new renodx::utils::settings::Setting{
        .key = "VanillaFixes",
        .binding = &shader_injection.vanilla_fixes,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 1.f,
        .can_reset = true,
        .label = "Vanilla Fixes",
        .section = "Tone Mapping",
        .tooltip = "Fixes the broken double tonemap application by removing the first one and replacing the fixed range ACES LUT with a proper peak targeting version. In-game calibration controls updated to use improved versions as well.",
        .labels = {"Off", "On"},
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 0.f; },
        .is_visible = []() { return RENODX_TONE_MAP_TYPE == 0.f && last_is_hdr; },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "Vanilla Fixes changes will not apply until in-game HDR calibration is run again.",
        .section = "Tone Mapping",
        .tint = 0xFF0000,
        .is_visible = []() {
          return RENODX_TONE_MAP_TYPE == 0.f
                 && last_is_hdr
                 && last_lutbuilder_vanilla_fixes.load(std::memory_order_relaxed)
                        != shader_injection.vanilla_fixes;
        },
    },
    new renodx::utils::settings::Setting{
        .key = "FxBlurredLuminance",
        .binding = &blurred_luminance,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 0.f,
        .can_reset = true,
        .label = "Local Exposure Blurred Luminance",
        .section = "Scene Grading",
        .tooltip = "Component of local exposure that presents like a sharpening filter. On = Vanilla.",
        .labels = {"Off", "On"},
        .is_visible = []() { return current_settings_mode >= 2; },
    },
    new renodx::utils::settings::Setting{
        .key = "FxLocalExposureHighlights",
      .binding = &shader_injection.custom_local_exposure_highlights,
        //.value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 0.f,
        .can_reset = true,
        .label = "Local Exposure Highlights",
        .section = "Scene Grading",
        .tooltip = "Interpolates between neutral highlight exposure and vanilla highlight exposure.\n100 = Vanilla",
        .max = 100.f,
        .parse = [](float value) { return value * 0.01f; },
        .is_visible = []() { return current_settings_mode >= 2; },
    },
    new renodx::utils::settings::Setting{
        .key = "FxLocalExposureShadows",
      .binding = &shader_injection.custom_local_exposure_shadows,
        //.value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 0.f,
        .can_reset = true,
        .label = "Local Exposure Shadows",
        .section = "Scene Grading",
        .tooltip = "Interpolates between neutral shadow exposure and vanilla shadow exposure.\n100 = Vanilla",
        .max = 100.f,
        .parse = [](float value) { return value * 0.01f; },
        .is_visible = []() { return current_settings_mode >= 2; },
    },
    new renodx::utils::settings::Setting{
        .key = "FxLocalExposureDetail",
      .binding = &shader_injection.custom_local_exposure_detail,
        //.value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 0.f,
        .can_reset = true,
        .label = "Local Exposure Detail",
        .section = "Scene Grading",
        .tooltip = "Interpolates between no local contrast enhancement and vanilla local contrast enhancement. Causes severe ringing artifacts with blurred luminance, especially in HDR.\n100 = Vanilla",
        .max = 100.f,
        .parse = [](float value) { return value * 0.01f; },
        .is_visible = []() { return current_settings_mode >= 2; },
    },
    new renodx::utils::settings::Setting{
        .key = "FxLocalExposureMidGrey",
      .binding = &shader_injection.custom_local_exposure_mid_grey,
        //.value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 0.f,
        .can_reset = true,
        .label = "Local Exposure Mid Grey",
        .section = "Scene Grading",
        .tooltip = "Interpolates between a typical mid grey value and vanilla mid grey.\n100 = Vanilla",
        .max = 100.f,
        .parse = [](float value) { return value * 0.01f; },
        .is_visible = []() { return current_settings_mode >= 2; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeLUTColorStrength",
      .binding = &shader_injection.custom_lut_strength,
        .default_value = 66.f,
        .label = "LUT Strength",
        .section = "Scene Grading",
        .tooltip = "Strength of the color grading.",
        .max = 100.f,
        .parse = [](float value) { return value * 0.01f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "FxLUTScaling",
      .binding = &shader_injection.custom_lut_scaling,
        .default_value = 100.f,
        .label = "LUT Scaling",
        .section = "Scene Grading",
        .tooltip = "Adjusts LUTs to use the full range of luminance.\n0 = Vanilla",
        .max = 100.f,
        .parse = [](float value) { return value * 0.01f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    // new renodx::utils::settings::Setting{
    //     .key = "CustomSaturationCorrection",
    //     .binding = &shader_injection.custom_saturation_correction,
    //     .default_value = 0.f,
    //     .label = "Saturation Correction",
    //     .section = "Scene Grading",
    //     .tooltip = "Unshifts the colors from the game's tonemapping.",
    //     .max = 100.f,
    //     .parse = [](float value) { return value * 0.01f; },
    //     .is_visible = []() { return current_settings_mode >= 2.f; },
    // },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeExposure",
      .binding = &shader_injection.tone_map_exposure,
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
      .binding = &shader_injection.tone_map_highlights,
        .default_value = 50.f,
        .label = "Highlight Intensity",
        .section = "Color Grading",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 1.f; },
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
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 1.f; },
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
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 1.f; },
        .parse = [](float value) { return value * 0.02f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeShadowContrast",
      .binding = &shader_injection.tone_map_shadow_contrast,
        .default_value = 50.f,
        .label = "Shadow Softness",
        .section = "Color Grading",
        .tooltip = "Controls contrast below the tonal anchor.",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 1.f; },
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
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 1.f; },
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
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 1.f; },
        .parse = [](float value) { return value * 0.001f; },
        .is_visible = []() { return current_settings_mode >= 1; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeMidGrayIn",
      .binding = &shader_injection.tone_map_mid_gray_in,
        .default_value = 0.18f,
        .can_reset = true,
        .label = "Mid Gray In",
        .section = "Color Grading",
        .tooltip = "Controls the input pivot used by Prism grading.",
        .min = 0.01f,
        .max = 1.f,
        .format = "%.2f",
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 1.f && RENODX_TONE_MAP_CURVE != 0.f; },
        .parse = [](float value) { return value; },
        .is_visible = []() { return current_settings_mode >= 2.f && RENODX_TONE_MAP_TYPE == 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeMidGrayOut",
      .binding = &shader_injection.tone_map_mid_gray_out,
        .default_value = 0.18f,
        .can_reset = true,
        .label = "Mid Gray Out",
        .section = "Color Grading",
        .tooltip = "Controls the output pivot used by Prism grading.",
        .min = 0.01f,
        .max = 1.f,
        .format = "%.2f",
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 1.f && RENODX_TONE_MAP_CURVE != 0.f; },
        .parse = [](float value) { return value; },
        .is_visible = []() { return current_settings_mode >= 2.f && RENODX_TONE_MAP_TYPE == 1.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeSaturation",
      .binding = &shader_injection.tone_map_saturation,
        .default_value = 50.f,
        .label = "Saturation",
        .section = "Color Grading",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 1.f; },
        .parse = [](float value) { return value * 0.02f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeHighlightSaturation",
      .binding = &shader_injection.tone_map_highlight_saturation,
        .default_value = 50.f,
        .label = "Highlight Saturation",
        .section = "Color Grading",
        .tooltip = "Adds or removes highlight color.",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 1.f; },
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return current_settings_mode >= 1; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeBlowout",
      .binding = &shader_injection.tone_map_blowout,
        .default_value = 0.f,
        .label = "Blowout",
        .section = "Color Grading",
        .tooltip = "Adds highlight desaturation due to overexposure.",
        .max = 100.f,
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 1.f; },
        .parse = [](float value) { return fmax(0.0001f, value * 0.01f); },
        .is_visible = []() { return current_settings_mode >= 1; },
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
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE != 0.f; },
        .is_visible = []() { return current_settings_mode >= 1.f; },
      },
    new renodx::utils::settings::Setting{
        .key = "PrismMatrixSource",
        .binding = &shader_injection.prism_matrix_source,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 1.f,
        .can_reset = true,
        .label = "Primary Matrix",
        .section = "Prism Primaries",
        .tooltip = "Selects the Prism formation primaries.",
        .labels = {"Prism Default", "MH Wilds", "Test 1"},
        .is_enabled = []() { return RENODX_TONE_MAP_TYPE == 1.f; },
        .is_visible = []() { return IsPrismDeveloperMenuVisible(); },
    },
    new renodx::utils::settings::Setting{
      .key = "FxFXAA",
      .binding = &shader_injection.custom_fxaa,
      .value_type = renodx::utils::settings::SettingValueType::BOOLEAN,
      .default_value = 0.f,
      .can_reset = true,
      .label = "FXAA",
      .section = "Effects",
      .tooltip = "Enables the game's FXAA pass. This is normally forced on by the game, but should be disabled when using DLSS/FSR/XeSS.",
      .labels = {"Off", "On"},
      .is_visible = []() { return current_settings_mode >= 2.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "FxFilmGrain",
      .binding = &shader_injection.custom_film_grain,
        .default_value = 50.f,
        .label = "FilmGrain",
        .section = "Effects",
        .tooltip = "Controls new perceptual film grain.",
        .max = 100.f,
        .parse = [](float value) { return value * 0.01f; },
    },
    new renodx::utils::settings::Setting{
        .key = "FxVignette",
      .binding = &shader_injection.custom_vignette,
        .default_value = 50.f,
        .label = "Vignette",
        .section = "Effects",
        .tooltip = "Controls Vignette. Vanilla = 50",
        .max = 100.f,
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return current_settings_mode >= 0.f; },
    },
    //     new renodx::utils::settings::Setting{
    //     .key = "FxLensDistortion",
    //     .binding = &shader_injection.custom_lens_distortion,
    //     .value_type = renodx::utils::settings::SettingValueType::INTEGER,
    //     .default_value = 1.f,
    //     .label = "Lens Distortion",
    //     .section = "Effects",
    //     .tooltip = "Controls Panini Projection, which reduces the fish eye effect from wide FOVs.",
    //     .labels = {
    //         "Off",
    //         "On",
    //     },
    //     .is_visible = []() { return current_settings_mode >= 1; },
    // },
    new renodx::utils::settings::Setting{
        .key = "FxSharpness",
      .binding = &shader_injection.custom_sharpness,
        .default_value = 0.f,
        .label = "RCAS Sharpness",
        .section = "Effects",
        .tooltip = "Controls Lilium's RCAS Sharpness",
        .max = 100.f,
        .parse = [](float value) { return value == 0 ? 0.f : exp2(-(1.f - (value * 0.01f))); },
        .is_visible = []() { return current_settings_mode >= 0.f; },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "Reset All",
        .section = "Options",
        .group = "button-line-0",
        .on_change = []() {
          renodx::utils::settings::ResetSettings();
           },
        .is_visible = []() { return current_settings_mode >= 1.f; },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .section = "Mod Compatibility Check",
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "Checks for the shaders the mod needs to function. Not definitive on compatibility.",
        .section = "Mod Compatibility Check",
        //.is_visible = []() { return draw_warning_no_postprocess_shader; },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "Status: ",
        .section = "Mod Compatibility Check",
        //.is_visible = []() { return draw_warning_no_postprocess_shader; },
        .group = "status-group",
    },
    status_setting = new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = status_message,
        .section = "Mod Compatibility Check",
        .group = "status-group",
        .tint = status_tint,
        //.is_visible = []() { return draw_warning_no_postprocess_shader; },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "Missing Post Processing shaders. This is likely caused by a game update or a mod conflict.",
        .section = "Mod Compatibility Check",
        .is_visible = []() { return draw_warning_no_postprocess_shader; },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "Missing Output shaders. This is likely caused by a game update.",
        .section = "Mod Compatibility Check",
        .is_visible = []() { return draw_warning_no_output_shader; },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "Missing UI shaders. This is likely caused by a game update.",
        .section = "Mod Compatibility Check",
        .is_visible = []() { return draw_warning_no_ui_shader; },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "",
        .section = "Mod Compatibility Check",
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = " - In-Game HDR must be turned ON!\n"
                 " - Game's options are overridden.",
        .section = "Instructions",
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "RenoDX Discord",
        .section = "Links",
        .group = "button-line-1",
        .tint = 0x5865F2,
        .on_change = []() {
          renodx::utils::platform::LaunchURL("https://discord.gg/renodx");
        },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "Github",
        .section = "Links",
        .group = "button-line-1",
        .on_change = []() {
          renodx::utils::platform::LaunchURL("https://github.com/clshortfuse/renodx");
        },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "Ritsu's Ko-Fi",
        .section = "Links",
        .group = "button-line-1",
        .tint = 0xFF5F5F,
        .on_change = []() {
          renodx::utils::platform::LaunchURL("https://ko-fi.com/ritsucecil");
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
        .label = "ShortFuse's Ko-Fi",
        .section = "Links",
        .group = "button-line-1",
        .tint = 0xFF5F5F,
        .on_change = []() {
          renodx::utils::platform::LaunchURL("https://ko-fi.com/shortfuse");
        },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "Game mod by Ritsu and Jon, RenoDX Framework by ShortFuse.",
        .section = "About",
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "Special thanks to ShortFuse & Lilium for the support!",
        .section = "About",
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "Credits to Lilium (& Musa) for RCAS!",
        .section = "About",
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "This build was compiled on " + build_date + " at " + build_time + ".",
        .section = "About",
    },
};

void OnPresent(
    reshade::api::command_queue* queue,
    reshade::api::swapchain* swapchain,
    const reshade::api::rect* source_rect,
    const reshade::api::rect* dest_rect,
    uint32_t dirty_rect_count,
    const reshade::api::rect* dirty_rects) {
  draw_counter++;
  if (draw_counter > 100) {
    draw_warning_no_postprocess_shader = !any_postprocess_shader_drawn;
    draw_warning_no_output_shader = !any_output_shader_drawn;
    draw_warning_no_ui_shader = !any_ui_shader_drawn && last_is_hdr;

    bool warning_test = draw_warning_no_ui_shader;
    bool error_test = draw_warning_no_postprocess_shader || draw_warning_no_output_shader;

    if (warning_test) {
      status_message = "WARNING";
      status_tint = 0xFFFF00;
    }
    if (error_test) {
      status_message = "ERROR";
      status_tint = 0xFF0000;
    }
    if (!warning_test && !error_test) {
      status_message = "GOOD";
      status_tint = 0x00FF00;
    }

    status_setting->label = status_message;
    status_setting->tint = status_tint;
    status_setting->Write();

    any_postprocess_shader_drawn = false;
    any_output_shader_drawn = false;
    any_ui_shader_drawn = false;
    draw_counter = 0;
  }
}

void OnInitSwapchain(reshade::api::swapchain* swapchain, bool resize) {
  last_is_hdr = renodx::utils::swapchain::IsHDRColorSpace(swapchain);
  detected_peak_nits = renodx::utils::swapchain::GetPeakNits(swapchain);
  shader_injection.peak_white_nits = peak_white_nits_setting->parse(peak_white_nits_setting->GetValue());
}
}  // namespace

extern "C" __declspec(dllexport) constexpr const char* NAME = "RenoDX MH Wilds";
extern "C" __declspec(dllexport) constexpr const char* DESCRIPTION = "RenoDX for MH Wilds";

bool initialized = false;

BOOL APIENTRY DllMain(HMODULE h_module, DWORD fdw_reason, LPVOID lpv_reserved) {
  switch (fdw_reason) {
    case DLL_PROCESS_ATTACH:
      if (!reshade::register_addon(h_module)) return FALSE;
      // while (IsDebuggerPresent() == 0) Sleep(100);

      if (!initialized) {
        // renodx::mods::swapchain::SetUseHDR10(true);
        renodx::utils::random::binds.push_back(&shader_injection.custom_random);

        initialized = true;
      }
      renodx::mods::shader::on_create_pipeline_layout = [](reshade::api::device* device, auto params) {
        int vendor_id;
        auto retrieved = device->get_property(reshade::api::device_properties::vendor_id, &vendor_id);
        bool is_not_nvidia = !retrieved || vendor_id != 0x10de;

        auto param_count = params.size();

        if (is_not_nvidia) {
          // Give up for now
          if (param_count <= 20) {
            return true;
          }

          /* // AMD water bug
          // outputs & post process
          if (param_count == 15) {
            return true;
          }

          // UI
          if (param_count == 10 && params[1].descriptor_table.count == 1) {
            return true;
          } */
        } else {
          // err on the safe side for Nvidia
          if (param_count <= 20) {
            return true;
          }
        }

        return false;
      };

      renodx::mods::shader::expected_constant_buffer_space = 50;
      renodx::mods::shader::expected_constant_buffer_index = 13;
      renodx::mods::shader::use_root_signature_cbv = true;
      renodx::mods::shader::allow_multiple_push_constants = true;
      renodx::mods::shader::force_pipeline_cloning = true;

      renodx::mods::swapchain::use_resize_buffer = true;
      renodx::mods::swapchain::use_resize_buffer_on_demand = true;

      renodx::mods::swapchain::resource_upgrade_infos.push_back({
          .old_format = reshade::api::format::r11g11b10_float,
          .new_format = reshade::api::format::r16g16b16a16_float,
          .aspect_ratio = -1.f,
          //.aspect_ratio_tolerance = 0.01f,
      });

      reshade::register_event<reshade::addon_event::init_swapchain>(OnInitSwapchain);
      reshade::register_event<reshade::addon_event::present>(OnPresent);

      break;
    case DLL_PROCESS_DETACH:
      reshade::unregister_event<reshade::addon_event::init_swapchain>(OnInitSwapchain);
      reshade::unregister_event<reshade::addon_event::present>(OnPresent);

      reshade::unregister_addon(h_module);
      break;
  }

  renodx::utils::random::Use(fdw_reason);
  // renodx::utils::swapchain::Use(fdw_reason);
  //  renodx::mods::swapchain::Use(fdw_reason, &shader_injection);
  renodx::utils::settings::Use(fdw_reason, &settings, &OnPresetOff);
  if (fdw_reason == DLL_PROCESS_ATTACH && developer_mode_enabled == 0.f) {
    if (auto* settings_mode = renodx::utils::settings::FindSetting("SettingsMode");
        settings_mode != nullptr) {
      settings_mode->labels.resize(3);
      if (current_settings_mode >= 3.f) {
        renodx::utils::settings::UpdateSetting("SettingsMode", 2.f);
      }
    }
  }
  renodx::mods::shader::Use(fdw_reason, custom_shaders, &shader_injection);

  return TRUE;
}
