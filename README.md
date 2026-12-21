# Keyfall

Keyfall 是一款适用于 macOS 和 Windows 的独立 MIDI 播放器。macOS支持使用logic乐器库

[项目主页](https://rhinemor.cc/keyfall/) · [全部发行版本](https://github.com/Rhinemor/Keyfall/releases) · [SHA-256 校验值](https://github.com/Rhinemor/Keyfall/releases/download/v1.0.2/SHA256SUMS.txt)

![Keyfall 播放《微光练习曲》，左手音符为蓝色，右手音符为绿色](Docs/Images/Windows.png)

## 下载 1.0.2

| 系统 | 安装版 | 免安装版 |
| --- | --- | --- |
| macOS 14 及以上，Apple 芯片与 Intel | [通用 DMG](https://github.com/Rhinemor/Keyfall/releases/download/v1.0.2/Keyfall-1.0.2-universal.dmg) | — |
| Windows 10 / 11，Intel 或 AMD x64 | [x64 安装程序](https://github.com/Rhinemor/Keyfall/releases/download/v1.0.2/Keyfall-1.0.2-Windows-x64-Setup.exe) | [x64 ZIP](https://github.com/Rhinemor/Keyfall/releases/download/v1.0.2/Keyfall-1.0.2-Windows-x64.zip) |
| Windows 10 / 11，ARM64 | [ARM64 安装程序](https://github.com/Rhinemor/Keyfall/releases/download/v1.0.2/Keyfall-1.0.2-Windows-arm64-Setup.exe) | [ARM64 ZIP](https://github.com/Rhinemor/Keyfall/releases/download/v1.0.2/Keyfall-1.0.2-Windows-arm64.zip) |

所有版本都内置 112 种通用旋律音色与标准鼓组，可离线使用。也可以在设置中连接 MIDI 键盘。

## 双击 MIDI 文件时用 Keyfall 打开

从 1.0.2 起，可以在 Keyfall 中设置默认播放器。安装时会保留原来的打开方式。

- **macOS** 在菜单栏选择“Keyfall → 设为默认 MIDI 播放器…”。也可以按 ⌘,，在“显示与练习”底部设置。macOS 会同时关联 `.mid` 和 `.midi`。要换回其他应用，在访达中选中一个 MIDI 文件，按 ⌘I，在“打开方式”中选好应用，再点“全部更改”。
- **Windows 安装版** 按 Ctrl+,，在“显示与练习”底部点击“打开 Windows 默认应用设置”，分别为 `.mid` 和 `.midi` 选择 Keyfall。
- **Windows 免安装版** 解压到固定位置后，右键单击一个 `.mid` 文件，选择“打开方式 → 选择其他应用”，找到 `Keyfall.exe` 并选“始终”。如需关联 `.midi`，对该类型的文件再操作一次。

## Windows 版

在“设置 → 系统 → 系统信息”中查看系统类型。使用骁龙处理器或 Apple 芯片 Mac 上的 Windows 11 ARM64 虚拟机时，推荐 ARM64 原生版。

安装版从开始菜单打开。免安装版请先完整解压 ZIP，再运行 Keyfall.exe，保留旁边的 Resources 目录。程序与安装包尚未进行 Authenticode 签名。Windows 版使用内置 GM 音源，不依赖 Logic Pro。

| 操作 | 快捷键 |
| --- | --- |
| 打开 MIDI、查看曲库与练习模式 | Ctrl+O、Ctrl+B |
| 播放或暂停、返回曲首 | 空格、0 |
| 调整速度、恢复原速 | − / +、1 |
| 选择乐器、调整各声部 | Ctrl+I、Ctrl+T |
| 开关等待跟弹、循环 | W、L |
| 自定义界面、查看全部快捷键 | Ctrl+,、F1 |

[分手练习](Docs/Images/Windows-Songs.png) · [音轨与乐器](Docs/Images/Windows-Mixer.png) · [乐器选择](Docs/Images/Windows-Voices.png) · [外观](Docs/Images/Windows-Theme.png) · [构建与测试](Windows/README.md)

## macOS 版安装与播放

打开 [Keyfall 1.0.2 安装镜像](https://github.com/Rhinemor/Keyfall/releases/download/v1.0.2/Keyfall-1.0.2-universal.dmg)，把 Keyfall 拖到 Applications。发行版包含 Apple 芯片与 Intel 两种架构，最低目标系统为 macOS 14，需要支持 Metal 的 Mac。使用本地临时签名，未经 Apple 公证。

“最近打开”由 macOS 管理。安装使用不同临时签名的构建时，macOS 可能清空这份列表。原始 MIDI 文件仍在原处，重新打开即可加入列表。

1. 直接把 MIDI 拖进窗口，或按 ⌘O 打开文件。支持标准 MIDI 格式 0、1 和 RIFF MIDI，扩展名为 .mid、.midi、.rmi。
2. 按空格播放或暂停。拖动进度条、上下拖动瀑布或滚动触控板都能定位。按 0 回到曲首。
3. 点“返回”或按 ⌘B 进入曲目页。这里可以选示范曲、最近打开的文件，或浏览当前 MIDI 所在文件夹。点右下方的曲谱缩略图可以定位。
4. 点工具栏中的乐器名选择音源，或按 ⌘T 打开逐轨控制。每个声部都有独立的静音 M、独奏 S 和力度滑块。点轨名选择试奏声部，再点屏幕琴键试听。

[播放界面](Docs/Images/Keyfall.png) · [曲目和分手练习](Docs/Images/Songs.png) · [合奏与音轨](Docs/Images/Ensemble.png) · [乐器面板](Docs/Images/Voices.png)

## 音源

Keyfall 使用 macOS 的 AVAudioEngine 和 AVAudioUnitSampler。播放时不启动 Logic Pro，不需要虚拟 MIDI 总线或其他宿主软件。安装后可以离线播放。

| 快捷键 | 模式 | 选音规则 |
| --- | --- | --- |
| ⌘1 | Logic 优先 | 默认优先匹配本机原厂乐器，缺少的音色由内置通用乐器补齐 |
| ⌘2 | 仅用 GM | 只用随 App 安装的 112 个旋律音色与 1 个标准鼓组 |
| ⌘3 | 仅用 Logic | 在当前原厂乐器中选择，找不到相同音色时会近似匹配 |
| ⌘I | 手动换乐器 | 可同时更换旋律声部的乐器，鼓轨保持独立 |
| ⌘T | 逐轨换乐器 | 点击任一轨的乐器名，可混用原厂乐器与内置 GM |

### 保留原厂音色

如果原版资源库位于 <code>~/Music/Logic Pro Library.bundle</code>，卸载 Logic Pro 主程序时，请保留这个完整的包及所需的已下载采样。移到外置盘后，可以在“音源 → 选择 Logic Pro 音色库”中重新指定。参阅 [Apple 声音资源库说明](https://support.apple.com/zh-cn/125036)。

Keyfall 对原版资源库只读。对于旧路径的 EXS 乐器，它在临时目录里生成一份重新定位过的乐器描述，加载完成即删除，采样音频直接从原版包读取。安装包中没有 Apple 的音频、EXS 预设或 Logic 插件。不同机器可用的原厂乐器数量取决于实际安装内容。这里演奏的是采样乐器，未加载 Logic 工程中的通道条、混响、合成器和其他效果链。音效类的两个 GM 分组（按 1 起算的 97–104、121–128）已排除。

没有原版资源库时，Keyfall 仍可使用内置 GM。该乐器集来自 [MuseScore General 0.2](https://ftp.osuosl.org/pub/musescore/soundfont/MuseScore_General/)，按乐器组拆分，原始授权和致谢随 App 分发。在“帮助 → 内置音色许可”可查看[完整许可](Resources/Banks/MuseScore_General_License.md)。

## 自定义界面

在 Mac 上按 ⌘,，在 Windows 上按 Ctrl+,，也可以点工具栏的齿轮。修改实时预览并在本机自动保存。“还原”会恢复显示、配色与布局，保留 MIDI 文件和音源选择。

- [显示与练习](Docs/Images/Settings.png)可设置 88 键、适合曲目或 128 键。可以调预览时长和琴键高度，并分别控制音名、八度标记与小节线。
- [外观](Docs/Images/Appearance.png)提供经典、深海、暮紫和琥珀四套预设。点击色块可自定义主题色、瀑布背景、左右手音符、进度条、击键线。滑块可调音符宽度、圆角与击键光晕。在 Mac 上双击滑块可恢复默认值。
- [工具栏](Docs/Images/Toolbar.png)可切换顶部或底部布局，并控制十项按钮和信息的显示。窗口较窄时会自动让出播放控件所需的空间。
- “导出方案”和“导入方案”用于保存、分享和恢复 JSON 外观文件。方案只包含显示与界面设置，不包含乐曲、原厂资源或本机路径。可以导入[暮紫底栏示例](Examples/暮紫底栏.json)体验另一种布局。

## 练习与 Mac 快捷键

双轨钢琴曲按两个声部的平均音高区分左右手。单轨钢琴曲以中央 C（C4）为界划分低音和高音，未记录分手信息的 MIDI 只能近似划分。复杂合奏可从音轨面板选择独奏声部。旋律练习会忽略鼓轨，遇到和弦就等到相应的键都弹过才继续。屏幕上的彩色圆点提示待弹琴键，鼠标可以依次点击和弦里的音。连接外接键盘时，在“设置 → 显示与练习”中选择 MIDI 键盘。

| 操作 | 快捷键 |
| --- | --- |
| 打开 MIDI、查看最近文件 | ⌘O、⇧⌘O |
| 前后跳转 10 秒或 1 秒 | ← / →，按住 ⇧ 微调 |
| 变速、恢复原速 | − / +，1 |
| 音量、静音 | ↑ / ↓，M |
| 选择循环区间 | 在进度条按住 ⇧ 拖动，或用 [ 和 ] 标记起点与终点 |
| 启用或暂停循环、清除区间 | L、反斜杠 |
| 等待跟弹 | W |
| 音名、预览时长 | N、Page Up / Page Down 或触控板捏合 |
| 专注模式、全屏 | F、⌃⌘F |
| 收起面板或回到曲目页 | Esc |

## 源码和验证

### 首次构建准备

安装包已经包含全部通用乐器。为减小源码仓库体积，从源码构建前请在仓库根目录运行一次以下命令，macOS 和 Windows 共用这些采样。

    python3 Scripts/fetch_banks.py

脚本下载 1.0.2 免安装版 ZIP（约 165 MiB），核对 SHA-256 后仅提取 16 个 SoundFont 文件，并逐个校验。已有 1.0.2 或 1.0.1 的任一架构免安装 ZIP 时，可在命令末尾加上它的本地路径，离线完成准备。脚本不会运行 ZIP 中的程序。

[Windows 的构建与验证说明](Windows/README.md)中列出了 x64 和 ARM64 的编译工具与打包命令。

### macOS

在 macOS 上安装 Swift 命令行工具后即可从已有源码和 Resources/Banks 离线构建。当前版本用 Swift 6.4 的 Swift 5 语言模式编译。发布脚本使用 macOS 自带的 codesign、lipo 和 hdiutil，先验证暂存的应用签名，再挂载成品 DMG 比对内容和运行测试。测试会创建临时 CoreMIDI 端口，不会改变系统音量。

    ./Scripts/build.sh --universal
    ./Scripts/test.sh
    ALL_VOICES=1 ./Scripts/package.sh

音频测试从 256 个文件的进程软上限启动，在静音的输出混音器之前检测各采样器的声音。测试覆盖持续音、快速暂停和恢复、跳转、音源与单轨乐器切换，以及音频输出中断后的恢复。运行上述测试后，可指定自己的 MIDI 做更多次切换测试。下面的命令会在每种配器下运行 100 轮，仅读取指定文件。

    KEYFALL_TRANSITIONS=100 .build/transitions Resources "曲目.mid"

如需重建内置 GM 子集，把原始 [MuseScore_General.sf2](https://ftp.osuosl.org/pub/musescore/soundfont/MuseScore_General/MuseScore_General.sf2) 0.2 放到 .build/bank 目录，然后运行 python3 Scripts/make_bank.py。脚本先校验原文件的 SHA-256。两首原创示范曲可用 python3 Scripts/demo.py 重建。打包脚本仅复制指定的乐器组和示范曲，不扫描或打包个人 MIDI 与 Logic 原厂资源。

## 第三方资源

音色库、TinySoundFont 与 nlohmann/json 的来源和许可见[第三方声明](THIRD_PARTY_NOTICES.md)。
