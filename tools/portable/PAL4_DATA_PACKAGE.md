# OpenPAL4 自制数据包 v1

**游戏资源打包仅支持正版 Steam / WeGame / 方块游戏《仙剑奇侠传四》的原始资源；单独打包存档不需要游戏资源。** 创建数据包时，对照内置的 [SHA-256 清单](pal4_original_cpks.py) 校验 `gamedata` 下全部 85 个原版 CPK（根目录 12 个、PALWorld 34 个、CombatWorld 39 个）。缺失、多出或内容不符都会拒绝打包，提示问题路径。下述两个派生音频归档另有独立清单，不计入 85 个原版 CPK。

校验离线完成，只比对文件，不验证平台账号或购买记录。首次扫描通过才创建临时 ZIP，写入时再次校验，失败不发布输出。以后平台更新资源时，须重新比对三个平台的原始安装后再更新内置清单。

## 音频归档

制作器在输出目录的临时子目录中，分别把 `gamedata/PALSound/`（对白、音效）和 `gamedata/Music/`（音乐）合并为 `PALSound.cpk` 与 `Music.cpk`。音频内容原样存储，不转码、不压缩，不修改原安装。制作期间除最终 ZIP 外需额外约 866 MiB 临时空间。已有规范归档的目录可直接复用。升级后源目录若还保留旧散文件，优先校验并选择归档，不把同类散文件重复写入包；归档有误会拒绝打包，不静默回退。只有散文件时，缺少、替换或额外添加音频文件会导致校验失败。

两份归档的完整 SHA-256 见 [package_sound.py](package_sound.py)。Steam 样本为 7,101 条音效（640,517,551 字节）和 73 首音乐（266,896,702 字节）。它们采用 RST v1：128 字节头、32,768 个 32 字节索引槽，未使用槽填零，按原 CPK 规则编码索引首尾块。索引和数据都按小写 ASCII 叶文件名的原版无符号哈希递增排序。每条记录标志 `0x10005`，数据从偏移 1,048,704 起写入原始内容、小写文件名及单个 NUL，不补齐。写完后逐项回读，对照源文件检查名称、大小和内容，再随所有 CPK 进行整文件校验。

旧 v1 包仍可校验和解包，包括两类散文件及旧工具生成的 `PALSound.cpk` 配散装音乐。解包保留包内原有布局，不在解包时拆分或重写 CPK。含新版 `Music.cpk` 的包还会核对派生归档的固定摘要，不只信任包内清单。

## Windows 制作器

双击 `OpenPAL4DataMaker.exe`，在「制作」页用单选按钮选择游戏来源。程序从本机注册表和平台清单读取 Steam（含多个库）、WeGame 和方块游戏的安装路径，只列出含 `gamedata` 的目录，同一路径只显示一次。不扫描整盘，也不需要把制作器放进游戏目录。未识别或使用其他副本时，选「自定义路径」并浏览到游戏根目录。若制作器所在目录或当前目录已有 `gamedata`，会预填到自定义路径。

- **游戏数据 (.pal4data)**：包含原版游戏资源和制作器内置的预处理高清 UI，默认不含存档。勾选「数据包内包含存档」可一起打包。原版 CPK 和剧情资源仍由玩家自行提供。
- **仅存档 (.pal4save)**：只打包编号存档及对应预览图，不校验 CPK。没有游戏安装时，也可以直接在「存档目录」选择含编号 `.dat` 的文件夹。

切换游戏来源会将存档目录重置为该游戏的 `save` 子目录。如需使用备份，请在选好游戏后再更改存档目录。存档可能包含玩家信息，请勿公开分享。

## 导入与解包

- Android：使用发布者签名的 APK，首次在启动器导入。后续使用同包名、同签名、升高版本号的小 APK 覆盖更新；资源和存档不放在 APK。即使包里含存档，导入时也要再明确选择，默认不导入和不覆盖现有槽位。
- Switch：启动器可直接导入 `.pal4data` 和 `.pal4save`。选择和确认时请核对 SD 卡完整路径；切换文件或重新扫描后，需重新勾选「同时导入存档」或「覆盖已有存档」。
- PC VK：支持导入 `.pal4save` 存档包；游戏资源需按该平台说明准备。
- 桌面 Linux：在[Linux VK 安装目录](../../game/ports/linux/README.md)运行 `./OpenPAL4 /path/to/PAL4.pal4data`，使用带 UI 的 v1 包。首次校验并解到独立资源目录，不导入存档；以后直接运行 `./OpenPAL4`。也可指定解包目录。
- macOS 及其他平台：同一格式，可以在有 Python 的机器使用下面的 `verify` / `extract`。未来原生导入复用此格式，不需要改包。数据格式通用不代表各端存档版本已经互验。
- FAT32 的单文件大小有限。包放不下时，可以先在电脑校验解包，再复制各资源文件；若单个资源文件也超出目标文件系统限制，应选用该设备支持的大文件存储或另行处理。

## 命令行与制作器构建

```text
python tools/portable/pal4_data_package.py create GAME_ROOT PAL4.pal4data --ui-exporter PATH_TO_EXPORTER
python tools/portable/pal4_data_package.py create GAME_ROOT PAL4.pal4data --ui-exporter PATH_TO_EXPORTER --include-saves
python tools/portable/pal4_data_package.py create-save SAVE_DIRECTORY PAL4.pal4save
python tools/portable/pal4_data_package.py verify PAL4.pal4data
python tools/portable/pal4_data_package.py extract PAL4.pal4data NEW_DIRECTORY [--include-saves]
```

`extract` 的目的目录必须不存在；资源包默认不提取存档，存档包则直接提取存档。Windows 构建用 `tools/portable/build_pal4_data_maker.ps1 -OutputDirectory BUILD_DIR -PreparedHdUi DEPLOYED_HD_UI`，需要带 Tk 和 PyInstaller 的 Python 3.11+；玩家运行 EXE 不必安装这些。发布 ZIP 只包含制作器（内置预处理高清 UI）和说明，不附原版 CPK、存档或签名密钥。

## 格式

- 一个标准 ZIP/ZIP64 文件，UTF-8 名称；所有成员为 ZIP STORED，局部头中包含最终长度和 CRC，不允许加密、目录条目、链接或压缩。
- 首个成员为 `manifest.tsv`，UTF-8 无 BOM，首行 `OPENPAL4-DATA-1`。后续每行是十进制长度、64 位小写十六进制 SHA-256、相对路径，使用 TAB 分隔，每行 LF 结束。清单顺序与后续 ZIP 成员一致；一对一，不接受额外成员。
- 单独存档包使用 `.pal4save`，清单首行为 `OPENPAL4-SAVE-1`，其余结构相同，仅允许编号存档及配对预览；每个文件大小为 1 字节至 64 MiB。同编号比较忽略前导零，同编号同扩展名不得重复。
- 新包游戏资源仅 `gamedata/` 下的 12 个标准原版顶层 CPK（小写）、`Common/`、`cursor/`、`PALWorld/`（含 73 个原版 CPK）及上述两个音频归档。不包含平台程序、配置、模组、签名等。
- 预制高清界面放在 `mods/openpal4/gamedatas/ui/`，随原版资源一并校验。发布构建须显式提供 `-PreparedHdUi` 并验证完整部署清单及哈希；不在制作器里附带 UI 转换器。Android 首次导入需要完整的运行时 UI。
- 两种包的存档均为 `save/<编号>.dat`，编号为 1–4 位数字（含 0），仅与同编号存档配对的 `.png/.bmp/.jpg/.jpeg` 缩略图可随档加入。制作器按数字配对，统一写为无前导零的小写文件名（如 `001.DAT` 与 `01.PNG` 写为 `1.dat` 与 `1.png`），不修改源文件。同槽同扩展名重复会报错，存档和预览图每个文件须为 1 字节至 64 MiB。
- 路径用 `/`，NFC，不允许绝对路径、父目录、控制字符、Windows 保留名和文件/目录同名或大小写冲突。最多 50,000 个有效载荷成员、32 GiB 总资源、8 MiB 清单；读取和验证使用分块 I/O 和 64 位大小。清单哈希用于完整性检查，不证明数据来源。
- 导入端须先校验清单和所有字节、使用新临时目录、成功后才使资源可见；失败或取消清理临时文件。旧有可用数据应继续使用，已有存档不可由数据导入覆盖。
- 完整包的资源与勾选的存档共用一组提交记录。正常捕获到写入或移动失败时，逆序撤回本次新增的文件，保留原有的相同资源和其他存档。此回滚不等于断电原子性；遇到未完成标记时，使用同一数据包重试。
