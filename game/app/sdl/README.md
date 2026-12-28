# SDL 平台公共层

Windows、Switch、Android、iOS、macOS 和 Linux 的 VK 玩家通过 `vulkan_player.cmake` 编入同一
`main.cpp` 游戏循环，并使用共享 RmlUI 页面和 ChapterHost 游戏逻辑。
`PlayerHost` 提供平台路径与生命周期，SDL 平台层处理窗口、输入和音频；各平台
仍各自负责 Vulkan surface、媒体与打包。具体依赖和验证边界分别见
[Windows VK](../../ports/windows_vulkan/README.md)、[Switch VK](../../ports/switch/README.md)、
[Android VK](../../ports/android/README.md) 和 [Linux VK](../../ports/linux/README.md)。实现共用不代表设备回归已通过。

## 移动端按键与后台进度

Android、iOS 由 `MobileVirtualPad` 统一处理按键映射、场景快捷键和菜单切换。原生覆盖层只负责布局、
绘制和按压事件；切页后丢弃上一页的延迟输入。没有有效自定义布局或原生覆盖层不可用时，继续使用内置
按键。自定义布局不替换移动摇杆和镜头手势。主机端 `pal4-touch-controls-contract` 检查按住、松开、
切页及回退行为。

`BackgroundSession` 合并系统和 SDL 的重复暂停通知，调用 ChapterRecovery 写入单独的 `.resume`。
移动端暂停期间继续处理事件；macOS 仅失焦或最小化时保存进度而不挂起游戏循环，退出时再次更新。
后台存档不使用手动槽位，剧情和战斗中回退到上次可安全保存的场景。

## 装配边界

`vulkan_player.cmake` 为平台入口提供共享 SDL 循环和输入；
`vulkan_player_platform.cmake` 组装依赖 Vulkan 的播放器服务。Windows、Switch、
Android 和 Linux 各自先建立渲染目标，再调用这两个接口及
`game/tests/vulkan/player_contracts.cmake` 的应用合约入口。战斗服务位于
`game/app/combat`，RmlUi 页面和视图适配位于 `game/ui/rmlui`；GPU 绘制
适配留在 `game/render/vulkan`。音频与影片实现分别归 `game/media/audio`
和 `game/media/video`。端入口仍负责窗口、资源路径、启动和打包。

旧 Linux、Switch 和 R36S 的 GLES 实验及其当时状态保留在
[移植历史](../../../docs/history/linux/README_中文.md)。
