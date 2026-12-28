# OpenPAL4 游戏和启动器图标

唯一母图为 [openpal4-source.png](openpal4-source.png)（透明底、蓝色云纹、分支和「开源」朱印）。
在 Windows 上运行 `pwsh -File assets/branding/export-icons.ps1` 可重新导出下表资源。
导出只用于换图，平台构建直接使用仓库中的成品，不依赖 PowerShell 或原版游戏文件。

| 平台 | 使用位置 |
| --- | --- |
| Windows VK、RW | `openpal4-source.ico`，16–256 px 共 10 档。两种 EXE 均嵌入资源 102；VK 的 Win32 启动器和 SDL 游戏窗口分别设置大小图标，RW 沿用原有 0x66 加载路径。 |
| Linux | `openpal4.png`，256 px。桌面 Tk 和 SDL 从应用目录读取；R36S 包另存为 `images/PAL4VK.png`，用于前端菜单。 |
| Android | `launcher/ports/android/res/drawable-xxxhdpi/ic_launcher_foreground.png`，432 px 透明前景。圆形和普通图标共用自适应图层，保留遮罩安全区。 |
| iOS | `openpal4-ios.png`，1024 px、不含 Alpha，由 actool 生成应用图标；AltStore / SideStore 也引用此文件。 |
| macOS | `openpal4.icns`，16–512 pt 各含 1× 和 2×，Apple Silicon 和 Intel 包共用。 |
| Switch | `openpal4.jpg`，256 px 基线 JPEG。NRO 的 hbmenu 图和 NSP 的 HOME 图分别打包；只换 NRO 不会更新已安装的 HOME 图。 |

Apple 工作流从最终 IPA 提取 iPhone、iPad 两张图标，与 1024 px 输入图缩小后比对；两种 Mac ZIP 内的 ICNS 必须与导出文件逐字节一致。

换图时连同母图一起更新各端的导出文件。Android 背景色由
`launcher/ports/android/res/values/launcher_icon_colors.xml` 定义，与 iOS、Switch 的不透明底色一致。
