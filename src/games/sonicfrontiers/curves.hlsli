#ifndef SRC_SONICFRONTIERS_CURVES_HLSLI_
#define SRC_SONICFRONTIERS_CURVES_HLSLI_

#include "./shared.h"
#include "./prism.hlsl"

namespace Uncharted2 {
// Parameterized builder from batmanak/tonemap/uncharted2extended.hlsli.
// Keep the normalized tangent with the pivot so RGB and gray use the same solve.
struct ExtendedConfig {
  float pivot;
  float value;
  float slope;
};

ExtendedConfig CreateUncharted2ExtendedConfig(float a, float b, float c, float d, float e, float f, float white_inverse) {
  // Largest nonnegative root of the numerator of F''(x). A curve without
  // a positive inflection extends from its initial slope.
  float a3 = a * a * b * (c - 1.f);
  float a2 = 3.f * a * a * d * (e - f);
  float a1 = 3.f * a * b * d * (e - c * f);
  float a0 = a * d * d * f * (f - e) + b * b * d * (e - c * f);
  float pivot = 0.f;
  if (abs(a3) >= 1e-12f) {
    float shift = a2 / (3.f * a3);
    float p = a1 / a3 - 3.f * shift * shift;
    float half_q = shift * shift * shift + 0.5f * (a0 - shift * a1) / a3;
    float third_p = p / 3.f;
    float discriminant = half_q * half_q + third_p * third_p * third_p;
    float root;
    if (discriminant >= 0.f) {
      float delta = sqrt(discriminant);
      root = renodx::math::SignPow(-half_q + delta, 1.f / 3.f)
             + renodx::math::SignPow(-half_q - delta, 1.f / 3.f);
    } else {
      float angle = acos(clamp(-half_q / sqrt(-third_p * third_p * third_p), -1.f, 1.f));
      root = 2.f * sqrt(-third_p) * cos(angle / 3.f);
    }
    pivot = max(0.f, root - shift);
  }
  float denominator = pivot * (a * pivot + b) + d * f;
  float derivative = (a * b * (1.f - c) * pivot * pivot + 2.f * a * d * (f - e) * pivot + b * d * (c * f - e))
                     / (denominator * denominator);
  ExtendedConfig result = {pivot, renodx::tonemap::ApplyCurve(pivot, a, b, c, d, e, f) * white_inverse,
                           derivative * white_inverse};
  return result;
}
}  // namespace Uncharted2

#endif  // SRC_SONICFRONTIERS_CURVES_HLSLI_