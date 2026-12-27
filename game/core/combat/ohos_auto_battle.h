#pragma once
#ifdef PAL4_OHOS

#include <cstdint>
#include <utility>
#include <vector>

namespace pal4::portable {

// 鸿蒙端专用「自动战斗自动胜利」跨 owner 状态。
// 只由 PAL4_OHOS 构建编译，Windows 版不包含任何逻辑。
// 生命周期：ChapterCombatLiveBattle 在进入可操作阶段且系统设置「自动战斗=开」时
// 记录怪物可偷物品并启动 2 秒原生自动战斗动画计时；动画播放完毕后派发 quick_end
// 清场；ChapterCombatBattleEnd 生成结算报告时消费状态并覆盖为一等结算。
struct OhosAutoBattleState {
    bool active{};
    bool rank_pending{};
    bool victory_triggered{};
    // 原生自动战斗动画已播放时长（秒），达到 2.0f 后触发清场胜利。
    float anim_elapsed{};
    // 怪物可偷取道具 (道具ID, 数量)，取自 CurrentStat(0/1)。
    std::vector<std::pair<std::uint32_t, std::int32_t>> stealables;
};

inline OhosAutoBattleState& OhosAutoBattle() {
    static OhosAutoBattleState state;
    return state;
}

}  // namespace pal4::portable

#endif  // PAL4_OHOS
