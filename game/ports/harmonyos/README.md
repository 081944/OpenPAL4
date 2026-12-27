# OpenPAL4 HarmonyOS 移植（方案 A）

## 状态

**真机可玩（Mate 60 / HarmonyOS NEXT，API 16，arm64-v8a）**：已通过 `libSDL3.so` + `sdl2-compat` + 共享 Vulkan 播放器在真机运行原版内容，实测通过标题画面、Bink 开场与水墨过场、进入游戏场景与角色移动、虚拟按键操作、PC 存档导入。战斗、商店、完整菜单与长时间稳定性仍待扩展回归（见文末「下一步」）。

- 包名：`com.pal4.zhaowen`
- 应用名：仙剑奇侠传四
- 图标：取自 Steam 原版 `launch.exe` 内嵌的 32×32「仙剑」书法图标，放大为单张普通图标 `app_icon.png`（原件留档 `docs/pal4-win-icon-source.png`）
- 目标架构：`arm64-v8a`，API 16（HarmonyOS NEXT / OpenHarmony）
- 运行依赖：`libSDL3.so`（OHOS 已适配版，含 `provideArkTSObjects`）、`libc++_shared.so`、`libSDL2-2.0.so.0`、`libSDL2_mixer-2.0.so.0`，均放在 `ohos-app/entry/libs/arm64-v8a/`

## 启动链路

```
EntryAbility.onCreate() -> libSDL3.so.provideArkTSObjects(5 个参数)
  -> Index.ets 挂载 XComponent({ type: SURFACE, libraryname: 'SDL3' })
  -> 首次启动选择 PAL4.pal4data 并解压到 filesDir
  -> SDL3 OHOS 后端 dlopen("libmain.so") -> SDL_main()
       libmain.so = 共享 Vulkan 播放器 + harmony_player_host.cpp + ohos_sdl_vulkan_host.cpp
       + 运行时释放内嵌 SPIR-V 着色器（pal4::ohos::k*Spv）
```

`PAL4.pal4data` 是 ZIP64/STORED 格式的标准数据包，内含 `gamedata/` 原版资源与 `mods/openpal4/gamedatas/ui/` 高清 UI。资源不进 HAP，由 `AssetImporter.ets` 首次导入到应用沙箱 `filesDir`。

## 鸿蒙端适配要点

- **显示**：`vkCreateSurfaceOHOS`（`VK_OHOS_surface`）直接绑定 SDL3 的 `OHNativeWindow`；默认 50% 渲染缩放（`PAL4_RENDER_SCALE` 25–100）并 `SCALE_TO_WINDOW_V2` 由合成器拉伸，30 FPS 限帧（`PAL4_FPS_LIMIT` 0–120）。启动时把设置里未指定的帧率上限（0 /「不限制」）规范化为 30 并回写，使 UI 显示与实际硬限一致。
- **全屏 / 窗口模式切换**：参考 `sdl_ohos` 的 `FullscreenService.ets`，`EntryAbility` 与 `Index.ets` 按保存值或设备形态默认应用窗口状态（手机/平板默认沉浸全屏，2in1/PC 及平板电脑模式默认窗口），齿轮设置页「全屏」开关可随时切换并持久化到 `preferences`（`fullscreen` 键）；物理 F11 / Alt+Enter 也可切换。窗口 API 经 `applyChain` 串行逐个 await，等待 `waitWindowSizeStable()` 尺寸稳定后再按 `px2vp(windowRect)` 初始化/等比缩放虚拟按键布局，并监听 `windowSizeChange` 与平板电脑模式热切换；沉浸全屏分支保留 2in1 上 `resize(display.width, display.height)` + `moveWindowTo(0,0)` 以铺满真右缘，并在 `maximize()` 之后补一次 `setWindowDecorVisible(false)` / `setWindowSystemBarEnable([])`（启动即全屏时 `maximize` 可能被系统判为重复操作并恢复状态栏通知图标），`Index` 页面就绪后再延迟 350ms 幂等补应用一次；退出全屏时 `recover()` 恢复标题栏与系统栏（平板非自由多窗模式下系统可能拒绝 `recover`/`resize`，此时仅恢复装饰与系统栏）。
- **输入**：`libpal4input.so`（`pal4_input.cpp`，运行时 `dlsym` SDL3 / `libnative_window_manager.so`）导出 `injectMouse` / `injectKey` / `holdKey` / `injectCamera` / `injectText` / `installEscapeFilter` / `consumeEscapeKeys` / `setUiStateListener` / `setStoryAutoAdvance` / `requestMovieSkip` / `setStoryFastForward` / `setGameSpeed`；`Index.ets` 透明触摸层注入鼠标事件，`VirtualPad.ets` 提供左上 W/A/S/D 移动圆盘、右侧中部自由视角圆盘（连续模拟量经 `SDL_USEREVENT` 驱动 `GameCamera::Orbit`，松开归零）与右侧边缘竖排「确认」「取消」虚拟键。空格与回车在系统界面均映射为原版确认键 `28`（A 键），仅空格额外支持长按跳跃，故取消冗余的回车键，只保留空格改名「确认」；「取消」注入 ESC，带 250 ms 防抖。移动圆盘为相机相对方向，旋转视角后前进方向随之改变。中间顶部仅保留唯一的「问题反馈」按钮（84×24 vp 圆角矩形，`top: 6 vp`）；原生每帧把菜单/播片/战斗/剧情/对话加速/游戏加速状态打包为位掩码经 `pal4HarmonyUiState` 单次原子通知 ArkTS，菜单/弹窗/剧情对话/战斗/播片或反馈面板打开时整层隐藏顶部按钮与实景虚拟控件（含自动释放方向键与视角输入），避免遮挡与剧情中一闪一闪；原生以「剧情会话」判定一段剧情的起止（脚本交还操作权才结束），ArkTS 另用 400ms 稳定窗口兜底跨帧抖动，整段剧情结束后才一次性恢复虚拟控件；战斗时显示左下四方向十字键 + 右下「确认」「取消」，顶部一排常驻「自动对话」与「对话加速」方块按键（位于角色头像左侧），物理 F10 单键切换对话加速（仅线性剧情 10× 自动翻页，桌面仍为 Ctrl+F10）；齿轮设置页另提供「游戏加速」不加速 / 2× / 4× / 8× 四档并持久化，与对话加速严格互斥、倍率不再叠加。`Index.ets` 通过 `@kit.InputKit` 的 `inputDevice` 以 `getKeyboardType === ALPHABETIC_KEYBOARD` 初始扫描 + `on('change')` 300ms 防抖重扫监控物理键盘，接入后隐藏移动/视角/确认取消/战斗方向键/播片跳过等虚拟按键，仅保留「自动对话」「对话加速」「问题反馈」，拔出后自动恢复。
- **ESC 与窗口模式**：2in1/PC 窗口模式下物理 ESC 会被系统当作返回/最小化快捷键，ArkUI `onKeyEvent` 无法阻止。`EntryAbility` 与 `Index.ets` 通过 `OH_NativeWindowManager_RegisterKeyEventFilter` 在窗口级吞掉 ESC，按按下/抬起边沿入队后转发给 SDL，窗口不会最小化；原生侧对自动重复去重，长按不会反复触发。游戏内 ESC 语义为「优先取消」（反馈面板、播片、系统菜单子页、设置、各类弹窗先逐级退出），无对象可取消时才打开系统菜单；标题画面 ESC 不再退出游戏。
- **问题反馈**：顶部唯一的「问题反馈」按钮注入 `SDLK_F11` 打开共享的游戏内「问题反馈」面板；文字输入辅助功能归在反馈流程内——面板打开后左下角出现「输入说明」按钮，打开「填写反馈说明」对话框（鸿蒙端无物理键盘时，先点选面板里的昵称或评论框，再由此对话框经 `injectText` 注入 `SDL_TEXTINPUT` 写入文字），不再在顶部单列入口。`FeedbackBridge.ets` 通过 `@ohos.net.http` 接入项目共用的 `POST https://pal4.pal4funs.top/v1/game-feedback`；`libmain.so` 的 `UploadGameFeedback` 由 `std::async` 工作线程经 NAPI 线程安全函数派发到 ArkTS 并同步等待回执，服务器返回 `reportId` 后显示在面板上。快照 `platform` 为 `harmonyos`；匿名测试 ID 由设备 `ODID`（开放设备标识符，API 12+，无需权限）经 SHA-256 域分离派生为 UUID v4 形状，原始 ODID 不离设备，ODID 不可用时回退到本地持久随机 UUID。
- **UI 冷启动**：`ui_member_cache` 缓存 `ui.cpk` 成员，`ControlPageView::SetHidden` 保留已加载的 RML 文档与 PNG 贴图；进入实景后 `RmlChapterSystemPresentation::WarmupStep()` 按帧分摊预载系统菜单与角色页，避免首次点击右上人像集中解码卡顿。
- **着色器 / GPU 管线预处理**：SPIR-V 已随源码预生成（见 `generated_shaders/`），但 SPIR-V → Maleoon 910 GPU 机器码的 Vulkan 管线编译此前全部按需同步进行且未使用 `VkPipelineCache`，导致安装后进入实景/战斗时越跑越顺、重启又重编。现由鸿蒙宿主 `CreateSdlHost` 从 `PAL4_PIPELINE_CACHE` 环境变量取得应用沙箱路径（`logs/pipeline_cache.bin`），`SurfaceHost` 创建/校验（vendor、device、`pipelineCacheUUID`）/落盘 `VkPipelineCache`，`AtomicRaster` 与阴影 compute 管线创建均传入该缓存；`AtomicRaster::WarmupStep()` 在标题界面逐帧预编译普通与皮肤管线变体（每帧 2 条），`Index.ets` 读取 `logs/shader_warmup.json` 显示「正在预编译着色器 xx%」进度条，预热完成后立即落盘缓存。首次安装仍需编译一次，之后启动与覆盖安装直接复用缓存。
- **音频**：OHOS 无原生 OpenAL 输出设备，`pal4_chapter_combat_audio` 通过 `openal_mixer_bridge.cpp`（`AL_SOFT_loopback`）接入 SDL_mixer；进程内保持一个常驻 mixer（`EnsurePersistentAudioMixer`），规避 OHAudioRenderer 反复创建导致的 `RegisterAudioPolicyServerDiedCb` 崩溃。loopback 上下文显式设 `ALC_OUTPUT_LIMITER_SOFT=ALC_FALSE` 并以 `AL_GAIN=0.9` 留削波余量，省去 OpenAL Soft 输出限幅器（原占 libmain 用户态约 5.93%）。
- **低风险帧率优化**：鸿蒙端 `PAL4_PARTICLE_BUDGET`（25–100，默认 75，仅收紧 `EmitParticles` 局部上限，设为 100 恢复原版密度）降低粒子模拟与流打包开销；同热态 A/B 实测 `game.advance` -17%、`effects.advance` -22%、长帧更平稳，但平均帧率受 Vulkan 提交/合成器背压限制未提升（详见 `debug_artifacts/pal4_lowrisk_perf_20261225.md`）。
- **过场**：Bink 解码改为后台线程 + 有界帧队列 + 帧缓冲池，`MoviePlayer::Poll` 每帧 20ms 预算，避免解码突发阻塞呈现。
- **存档导入 / 导出（成套槽位）**：把 PC 存档 `0.dat` / `0.png` 推到应用 `filesDir`，启动时 `PrepareSaveRoot` 迁入 `saves/save/0.*`（不覆盖已有槽位）。游戏内齿轮菜单提供「游戏存档导入 / 导出」：面板按纯数字槽位成套展示并勾选 `<slot>.dat` + `<slot>.png`；**导出**将选中槽位通过 `zlib.compressFiles` 打包为单个 `PAL4_saves_<时间戳>.zip`，一次 `DocumentViewPicker.save()` 即可完成，不再逐个选择文件；**导入**支持 ZIP 存档包或散装 `.dat`/`.png`，先全部读入内存做成套校验（缺任一文件且目标目录也无配对时拒绝该槽位，避免半套存档），再按重名策略处理冲突：`自动改名`（默认，分配 0–99 内空闲槽位并自动带入已有配对文件）、`覆盖`、`跳过`，冲突与改名明细在面板状态区显示。文档 URI 与沙箱文件统一用 1 MiB 分块 `readSync`/`writeSync`，`options.offset` 必须按已传输字节推进（固定 0 会反复读文件头导致 ANR），并以 `statSync().size` 作为循环上界。
- **齿轮设置面板**：左上角 `⚙` 按钮打开 `SettingsMenu`（配置面板居中显示），可切换全屏/窗口模式、开关虚拟按键显示、编辑模式下拖动单个按键位置、按「移动圆盘 / 视角圆盘 / 确认取消 / 战斗按键」四组调整大小、恢复默认布局及存档导入/导出入口。打开配置页时虚拟按键保持可见，便于边调位置/大小边实时预览；点「编辑位置」居中面板切换为「完成编辑」。`PadSettingsService.ets` 把布局和显示覆盖按 `deviceInfo.deviceType` 持久化到 `preferences`，原地更新 `@Observed` 元素属性，由 `@Link` + `@ObjectLink` 实时刷新；默认移动圆盘下移至 `(18, 62)` 避让左上齿轮。**屏幕尺寸必须用 `px2vp(windowRect.width/height)` 换算后传入 `PadSettingsService.init()`**，因为 `.position/.width` 使用 vp，直接传 px 会使右侧视角圆盘与确认/取消键落到屏幕外；布局版本为 6。`SaveManagerView` 用独立全屏 `HitTestMode.Block` 遮罩层屏蔽底层输入，面板按钮保持可点击。
- **自动战斗自动胜利（鸿蒙端专用）**：`PAL4_OHOS` 宏隔离，不新增设置入口，直接复用游戏内「系统设置 → 自动战斗 = 开」（`GlobalData+0 == 1`）。`ChapterCombatLiveBattle::AdvanceActors` 在进入可操作阶段（`phase 2..5`）且队伍不含 `IS_BOSS > 0` 怪物时，先记录怪物 `CurrentStat(0/1)` 可偷取道具并启动 2 秒原生自动战斗动画（期间完全保留原版战斗/角色出招与特效更新，按帧 `dt` 累加、单帧上限 0.25s）；同时通过 `CombatLiveStats::FreezeVitals()` 冻结出战队员 HP/MP（`CurrentStat(7/9)` 的所有写入、raw 写入及死亡状态均被拦截），动画照常播放但血量/法力不走原版算法，避免连打多轮累积掉血导致 GAME OVER；动画播完后先解冻并还原进战快照，再派发原版 `quick_end` 清场并触发 `combat_over=1`（`Impl::Close()` 兜底解冻，防止原生 AI 提前击倒怪物时残留冻结）；`ChapterCombatBattleEnd::Impl::PrepareReport` 把报告评级固定覆盖为「一等」（rank 1，字节偏移 +8 即 `words[2]`，额外 4 件随机奖励 + 金钱/经验 ×1.6），随后完整走原版 `CopyReport → ProcessRewards → ShowEnding`，经验、金钱、掉落、升级与结算界面均为原版行为。若韩菱纱（`ROLE_ID 1002`）在队，则通过 `Inventory::Add` + `CombatSkillExecution::NotifyInventoryChange` 自动发放先前记录的可偷取道具。BOSS 战不触发，保持手动结算。结算页 `CombatEndingScoreUpdater::UpdateActorRow` 中「气」的数值与进度条同源（均为 `CurrentStat(8)`），满宽直接取同排 HP/MP/气三条缓存宽度的最大正值（避免鸿蒙布局未稳定时气条缓存成 45~50dp 的偏小正数导致气值 100/100 时条只有 60%~70%），全非正时回退 `102/800`。此外鸿蒙端 `ControlPageView::SetSize` 对结算页 `ImgHp/ImgMp/ImgRage` 进度条强制 `overflow:hidden; clip:always` 并让子 `.sprite.normal` 采用 `width:100%; height:100%`，避免子图保持固定自然宽度溢出父容器导致「气值涨了条不动」；诊断日志写入 `logs/ending_bar_trace.log`。
- **2in1 鼠标/键盘输入**：`Index.ets` 的 `onKeyEvent` 将物理键码经 `ohKeyToSdlKey()` 映射后由 `pal4Input.injectKey()` 注入并同步 `SDL_GetKeyboardState()`，规避 SDL3 OHOS 原生键盘回调在 2in1 上不稳定的问题；`onMouse` 转发右键按下/抬起与相对位移到 `libpal4input.so`，右键拖动位移经 `SDL_USEREVENT(code=2)` 直达 `cameraMouseX/Y`，绕开 `sdl2-compat` 丢失 `SDL_MOUSEMOTION.state` 中 `SDL_BUTTON_RMASK` 的问题（左键仍用于场景交互）。

## 签名与构建

1. 用 DevEco Studio 打开 `ohos-app/`（纯英文路径）。
2. **File → Project Structure → Signing Configs**，勾选 Automatically generate signature，登录华为开发者账号完成自动签名。签名信息会写入 `ohos-app/build-profile.json5`；入库版本为不含签名的可用配置，以确保 DevEco 能识别鸿蒙工程。
3. 构建：双击 `ohos-app\build.bat`，或在 DevEco 中直接 Run。输出在 `ohos-app/entry/build/default/outputs/default/`。
4. 真机安装：`hdc install <hap路径>`；日志：`hdc shell hilog | grep PAL4/`。

> ⚠️ `build-profile.json5` 签名后含 `storePassword`/`keyPassword` 明文，提交前务必还原：`git checkout -- game/ports/harmonyos/ohos-app/build-profile.json5`。入库的 `build-profile.json5.template` 不含签名配置；`*.p12`/`*.cer`/`*.p7b`/`.sign/` 等签名材料同样不入库。

### 鸿蒙电脑直接编译（无需宿主 `.exe`）

上游 PR 仅包含源码与文档，不随源码携带 `generated_shaders/` 中的编译期 SPIR-V 中间产物。构建时需在具备 `glslc` 与 `python3` 的宿主上设置 `-DPAL4_OHOS_REGENERATE_SHADERS=ON` 重新生成着色器与内嵌头文件，或使用 `gen_shaders_header.cmake` / `gen_shaders_header.py` 预先生成后再以 `PAL4_OHOS_GENERATED_SHADERS` 指定目录。

### 本地依赖快照

PR 不携带预编译 `.so`/`.a` 与第三方源码树。`entry/src/main/cpp/CMakeLists.txt` 支持通过 `-DPAL4_BUILDENV_ROOT=...` 指向本地 OHOS 依赖目录（SDL3、FFmpeg、OpenAL、FreeType 等），构建前需自行准备对应依赖。

### 资源导入与文件名后缀

把 `PAL4.pal4data`（3.2 GiB）放到手机「下载 / Download」目录，首次启动时点「导入 PAL4.pal4data」，在文件选择器中选中它即可。

- `AssetImporter.ets` **不设置 `fileSuffixFilters`**（默认显示全部文档），因此无论后缀大小写、传输时被追加 `.1`/`.download` 或丢失后缀，都能被选中；合法性由 ZIP 魔数 `PK\x03\x04` 校验，不依赖后缀。
- 导入时用异步 `fs.read`/`fs.write` 分块复制（主线程不阻塞，避免 >6s 触发 XCollie 冻结杀进程）到沙箱 `.pal4_import.zip`（`zlib.decompressFile` 要求后缀为 `.zip`），再解压并删除临时文件，峰值占用约 6.4 GiB。
- 必须选 **`PAL4.pal4data`**（内含 `gamedata/palactor.cpk` + `mods/openpal4/gamedatas/ui/sprites.txt`）；`gamedata.zip` 缺少高清 UI，会被明确拒绝。
- 不能硬编码 `/sdcard/Download/...` 直读（API 16 应用无公共目录直读权限），必须经文件选择器授权。

## 下一步（真机扩展验证与 PR）

1. **真机扩展回归**：已覆盖系统菜单、读档、系统设置、ESC 逐级取消、菜单界面纯触屏交互（虚拟控件自动隐藏）、反馈面板与长时间静置稳定性；剩余战斗（技能、胜负结算）、商店/物品与拼图/小游戏（需推进剧情存档后补测，确认这些界面是否同样无需按键辅助）。
2. **上游 PR**：仅包含源码与文档，已核对不含预编译 `.so`/`.a`、三方源码树、游戏资源、编译期中间产物、签名材料与含签名的 `build-profile.json5`。
3. **在线反馈**：端到端已打通（含截图、标记、场景快照、中文说明、设备派生匿名 ID 与服务器回执），详见 [反馈接收器协议](../../../tools/portable/game_feedback_receiver/README.md)。
