#pragma once
#include <algorithm>
#include <cmath>

namespace pal4::sdl_game {
// Bound catch-up after stalls; never carry background/suspend time forward.
struct FrameStepPlan { unsigned count; float seconds; };
// [PAL4_OHOS 路线] 倍率版：speed=1 为原速，2/4/8 为游戏加速档，10 为剧情对话快进。
inline FrameStepPlan PlanFrameSteps(float elapsed, bool fixed_test, unsigned speed) {
    if (!std::isfinite(elapsed) || elapsed < 0.f) elapsed = 0.f;
    if (fixed_test) return {speed > 1u ? 10u : 1u, .017f};
    if (speed > 1u) return {std::min(speed, 10u), std::min(elapsed, .05f)};
    const float total = std::min(elapsed, .15f);
    const auto count = std::max(1u, static_cast<unsigned>(std::ceil(total / .05f)));
    return {std::min(count, 3u), total / std::min(count, 3u)};
}
inline FrameStepPlan PlanFrameSteps(float elapsed, bool fixed_test, bool fast_forward) {
    return PlanFrameSteps(elapsed, fixed_test, fast_forward ? 10u : 1u);
}
}
