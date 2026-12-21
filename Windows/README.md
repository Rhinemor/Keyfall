# Keyfall for Windows

Windows 版本以 C++17 编写。Win32 负责窗口和输入，Direct2D 与 DirectWrite 绘制界面，WinMM 接收 MIDI 输入并输出立体声音频。TinySoundFont 按需加载随附的 SoundFont。主程序使用相对自身位置的 Resources 目录，安装和播放都可离线完成。

## 交叉编译

从仓库根目录运行。首次构建前执行 `python3 Scripts/fetch_banks.py` 以恢复通用乐器库。需要 Python 3、NSIS 3.13，以及目标平台对应的编译器和 windres。

- x64 使用 MinGW-w64 的 x86_64-w64-mingw32-g++。
- ARM64 使用 LLVM-MinGW 的 aarch64-w64-mingw32-g++，也可使用 aarch64-w64-mingw32-clang++。构建脚本依次查找 PATH 和 .build/win/llvm-mingw/bin。
- 打包脚本会优先使用 .build/win/nsis/bin/makensis，也可以通过 PATH 提供 makensis。
- 打包时从 Examples 读取暮紫底栏.json。程序默认提供四种主题，主题预设保存在 ui.hpp 中。

```sh
python3 Scripts/windows.py --arch x64
python3 Scripts/windows.py --arch arm64
```

加上 `--build-only` 可只生成程序目录。x64 在 .build/win/package/Keyfall，ARM64 在 .build/win-arm64/package/Keyfall。每个目录均包含原生 Keyfall.exe。完整构建还会在 dist 下生成 ZIP、当前用户安装包和各自的 SHA-256。打包前会检查主程序的 PE 架构标识。

安装程序使用 NSIS 的 x86 Unicode 启动器，在安装前检查 Windows 的原生架构，随后释放对应架构的主程序。两个安装程序使用同一安装位置，建议按机器选择一版。安装和卸载均保留当前用户在 %LOCALAPPDATA% 下的 Keyfall 设置。未配置代码签名。

## 验证

以下离线测试可在 macOS 中运行。测试用例包含损坏的 MIDI、音效过滤、双手键盘、和弦等待、延音、跳转、变速、循环、全部 113 个预设和两首完整示范曲。

```sh
mkdir -p .build/win
clang++ -std=c++17 -O2 Windows/midi.cpp Windows/tests/midi.cpp -o .build/win/midi-test
.build/win/midi-test Resources/Glimmer.mid Resources/Nocturne.mid
clang++ -std=c++17 -O2 Windows/roll.cpp Windows/tests/roll.cpp -o .build/win/roll-test
.build/win/roll-test
clang++ -std=c++17 -O2 -DKEYFALL_DEMOS Windows/tests/audio.cpp Windows/midi.cpp -o .build/win/audio-test
.build/win/audio-test Resources/Banks
```

Windows 测试使用同架构的 MinGW 编译器，复用 Scripts/windows.py 的 FLAGS。下列测试都是控制台程序。

- tests/audio.cpp 定义 KEYFALL_DEVICE_TEST 并链接 winmm，即可测试真实输出设备。程序参数为 Banks 目录。音频设备测试只把应用输出设为零。
- tests/midi.cpp 和 tests/roll.cpp 分别链接 midi.o 和 roll.o。Windows 上的 MIDI 测试入口需要 -municode。
- tests/preview.cpp 链接 ui.o、panels.o、prefs.o、midi.o、roll.o 以及系统 D2D、DirectWrite、COM 和 Windows Imaging Component 库。用 -municode 编译，参数依次为程序目录、输出目录、暮紫底栏.json 路径。生成六张实际渲染的 PNG。
- tests/launch.cpp 用 -municode 编译，在桌面会话里打开指定的 Keyfall.exe，检查主窗口、快捷键和正常退出。第二个参数可指定 MIDI。在隔离的测试账户中将 Keyfall 音量设为零后，才使用第三个参数 --transport 触发连续播放和跳转测试。
- 安装版文件关联测试使用 `launch.exe "已安装的 Keyfall.exe 路径" "外部曲目完整路径.mid" --association`。通过 Windows Shell 指定 Keyfall.MIDI 打开文件，核对实际程序路径和曲目标题，不更改系统默认播放器。可用带中文和空格的外部文件分别检查 .mid 和 .midi。

## 依赖和授权

- TinySoundFont 源于上游版本 a3621a19c6504885cd9583e6e26c35bc954fc8ec，调整了两处偏移量计算以使用标准 offsetof。见 [许可](vendor/TinySoundFont-LICENSE.txt)。
- nlohmann/json 3.12.0 用于外观方案和个人偏好。见 [许可](vendor/nlohmann-LICENSE.txt)。
- 采样与 macOS 版共用 MuseScore General 0.2 的通用乐器子集，见 [采样许可与致谢](../Resources/Banks/MuseScore_General_License.md)。
