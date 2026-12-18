上游官网 https://ffmpegfreeui.top ｜ 上游仓库 [Lake1059/FFmpegFreeUI](https://github.com/Lake1059/FFmpegFreeUI) ｜ 本仓库仅包含 macOS 原生重写版：[cxy1818/FFmpegFreeUI-macOS](https://github.com/cxy1818/FFmpegFreeUI-macOS)

[![macOS Release](https://img.shields.io/github/v/release/cxy1818/FFmpegFreeUI-macOS?label=macOS%20Release&color=2ec4b6)](https://github.com/cxy1818/FFmpegFreeUI-macOS/releases/latest) [![License](https://img.shields.io/github/license/cxy1818/FFmpegFreeUI-macOS?label=License)](LICENSE.txt) [![Platform](https://img.shields.io/badge/platform-macOS%2014%2B%20%7C%20Apple%20Silicon-black)](#下载安装) [![Upstream](https://img.shields.io/badge/upstream-Lake1059%2FFFmpegFreeUI-blue)](https://github.com/Lake1059/FFmpegFreeUI)

<img src="macOS/Resources/AppIcon.png" width="100" />

# FFmpegFreeUI macOS（3FUI macOS 原生重写版）

> **这是非官方 macOS 重写版，不是源项目的 Windows 版本。**
>
> 本项目基于 [Lake1059/FFmpegFreeUI](https://github.com/Lake1059/FFmpegFreeUI)（MIT）的专业压制理念、预设系统、编码器数据库与工作流，使用 **Swift 6 + SwiftUI + AppKit** 将界面与系统集成重写为原生 macOS 应用，面向 **Apple Silicon（arm64）与 macOS 14 Sonoma 及以上**。
>
> 源项目是 Windows 上的旗舰级 FFmpeg 专业交互外壳（WinForms + LakeUI + DirectX）。macOS 版**不是** Lake1059 的官方发行版，也不由原作者维护；它是社区贡献的非官方移植。**衷心感谢 Lake1059 与 FFmpegFreeUI 全体贡献者**开源了如此完整、专业、慷慨的 MIT 项目，让 macOS 用户也能拥有同一套面向进阶用户的编码工作流。请把 macOS 版的问题反馈到[本仓库 Issues](https://github.com/cxy1818/FFmpegFreeUI-macOS/issues)，不要去打扰上游作者。

## 下载安装

前往 **[Releases](https://github.com/cxy1818/FFmpegFreeUI-macOS/releases/latest)** 下载：

| 文件 | 说明 |
|---|---|
| `FFmpegFreeUI-macOS-6.6.12-arm64.dmg` | Apple Silicon 安装镜像（内置 FFmpeg 9.1 与全部核心编码器） |
| `FFmpegFreeUI-macOS-6.6.12-arm64.dmg.sha256` | 安装镜像的 SHA-256 校验值 |

**系统要求**：Apple Silicon Mac（M1 / M2 / M3 / M4 等，arm64；不支持 Intel Mac）+ macOS 14 Sonoma 或更新版本。

**安装步骤**：

1. 打开 DMG，把 `FFmpegFreeUI` 拖进右侧的 `Applications` 文件夹。
2. 首次启动请在“应用程序”里**右键点击 FFmpegFreeUI → 打开 → 再点“打开”**。
3. 如果仍提示“已损坏，无法打开”或“无法验证开发者”，这是因为当前构建采用 ad-hoc 本地签名、尚未经过 Apple Developer ID 公证（不是文件损坏）。在“终端”执行下面命令后再打开即可：

```bash
xattr -dr com.apple.quarantine /Applications/FFmpegFreeUI.app
```

> 安装镜像内也附带了一份 `首次启动说明（必读）.txt`，离线可读。
>
> 目前没有 Apple Developer Program 账号，因此无法进行 Developer ID 签名与 notarytool 公证；仓库已经准备好 `macOS/Scripts/sign-notarize.sh`，拥有证书的维护者可直接签名、公证并制作正式分发镜像。

**开箱即用**：`.app` 内置 FFmpeg 9.1、ffprobe 与所需的动态库，不依赖 Homebrew、不需要单独安装解码器/编码器，也不联网、不收集任何遥测。

## 界面截图

> 以下截图来自当前 macOS 6.6.12 构建（Apple Silicon，深色模式）：原生三栏界面（左侧导航 + 中央工作区 + 右侧命令预览），全中文参数与命令提示。

### 准备文件

![macOS 版准备文件页面：左侧导航、中央拖放区、右侧命令预览](docs/screenshots/macos-prepare-files.png)

*左侧导航、中央拖放区与右侧实时命令预览。启动即可直接使用，不需要先导入视频才会显示侧边栏。*

### 参数面板

![macOS 版参数面板：VideoToolbox 硬件 HEVC、质量滑条与命令预览](docs/screenshots/macos-parameter-panel.png)

*参数分组侧栏与表单；以 VideoToolbox 硬件 HEVC 为例，质量 1–100 与软件编码器 CRF 采用不同的控件和说明，改动即时反映到右侧命令。*

### 性能监控

![macOS 版性能监控：Apple M1 的 CPU、内存与 GPU 原生采样](docs/screenshots/macos-performance.png)

*原生采样 CPU 总体与每核心、内存/交换、Apple GPU 与系统信息；不安装内核扩展或提权辅助程序。*

## 这个 macOS 版是什么

| 项目 | 上游 Windows 版 | 本仓库 macOS 版 |
|---|---|---|
| 定位 | 官方、Windows 专业 FFmpeg 交互外壳 | **非官方**、Apple Silicon 原生 macOS 重写版 |
| 界面 | VB.NET WinForms + LakeUI（DirectX 11/12 渲染） | Swift 6 + SwiftUI + AppKit 原生控件与系统材质 |
| 执行引擎 | 调用外部 FFmpeg 进程（用户自备） | 调用 FFmpeg 子进程，**内置**固定打包的 FFmpeg 9.1 / ffprobe |
| 硬件编码 | NVENC / QSV / AMF / D3D12VA / Vulkan Video / Media Foundation | **VideoToolbox H.264 / HEVC / ProRes**，AudioToolbox AAC |
| 软件编码 | 完整 Windows 编码器目录 | x264 / x265 / SVT-AV1 / libaom-av1 / VP9 / ProRes / FFV1 等 |
| 任务列表 | 编码队列 + 自恢复 | 并发队列、暂停/继续/停止、日志、两遍编码、**强杀应用后重连 FFmpeg** |
| 插件 | Windows `.3fui.dll`（.NET 程序集） | 原生 **命令行插件**协议（`plugin.json` + 可执行文件）；**不加载旧 DLL** |
| 远程调用 | UDP 端口监听 | 兼容协议的 UDP 监听，**仅绑定 `127.0.0.1`**，默认关闭 |
| 许可 | MIT（LakeUI 单独 GPL-3.0） | MIT；不包含/不链接 LakeUI；内置 FFmpeg 按 GPL 分发 |

## 功能总览

| 模块 | 状态 | 说明 |
|---|---|---|
| **准备文件** | ✅ 已实现 | 选择文件/文件夹、拖放、递归添加、后台 ffprobe 读取媒体信息与流详情 |
| **参数面板** | ✅ 已实现 | 输出容器与命名、视频编码、质量/码率、画面、音频、滤镜与字幕、剪辑、高级参数；实时命令预览与校验 |
| **预设管理** | ✅ 已实现 | 9 个面向 Mac 的内置预设、新建/复制/另存为/保存/删除/还原/导入导出；尽力导入 Windows 版 3FUI 预设并列出兼容性提示 |
| **编码队列** | ✅ 已实现 | 并发上限、自动开始、单任务与全部操作、日志筛选/自动滚动、两遍编码、系统提示音、Dock 提请注意 |
| **自恢复与日志** | ✅ 已实现 | PID + 内核启动时间识别；stdout 进度 / stderr 日志直接落盘；应用退出后 FFmpeg 继续运行，重启自动重连或归档 |
| **合并 / 混流 / 抽流** | ✅ 已实现 | concat demuxer 无损合并；主视频 + 多路音频/字幕流复制混流；视频/音频/字幕逐流抽取 |
| **比特率可视化** | ✅ 已实现 | ffprobe 逐包统计，0.1–5 秒区间聚合；多文件多流叠加曲线、图例与平均/最低/最高/时长/数据包/总大小 |
| **质量评测** | ✅ 已实现 | PSNR / SSIM / VMAF（libvmaf）；模型自动/HD/HD 负向/4K/4K 负向/本地 JSON、汇总方式、子采样、剪辑区间、硬件解码；逐帧曲线与完整命令 |
| **Whisper 字幕** | ✅ 已实现 | FFmpeg `whisper` 滤镜（含 VAD/GPU/queue/max_len）或 `whisper-cli`（whisper.cpp，Metal GPU 或 `-ng`）两种后端；模型需自备 |
| **性能监控** | ✅ 已实现 | 原生 CPU 总体/每核心、内存/缓存/交换、Apple GPU（IOAccelerator）利用率与使用内存、负载与运行时间；90 秒滚动曲线 |
| **插件与远程** | ✅ 已实现（原生重设计） | 命令行插件目录与模板参数 `{input}` `{output}` `{extra}`；UDP 本机远程调用（`-test`、预设任务、原始 FFmpeg 命令） |
| **Agent 智能体** | ⏳ 未移植 | 侧边栏保留“规划中”；需要独立设计 macOS 权限模型、端点客户端与 zsh 工具层 |
| 社区 / Supporter Pack | — | 上游社区页原本为“敬请期待”占位；Supporter 依赖闭源源码与激活服务，无法移植 |
| Sparkle 自动更新 | ⏳ 未接入 | 需要签名 appcast 与更新托管 |
| 高级参数页 | ⏳ 未逐项移植 | 插帧、动态模糊、胶片颗粒、完整色彩管理、章节/附件/封面、VapourSynth 等；可用自定义滤镜/额外参数/远程 FFmpeg 命令覆盖 |

更详细的模块说明、快捷键、插件格式、远程协议与排障见 **[macOS/README.md](macOS/README.md)**。

## 界面与交互特性

- 原生三栏布局：**左侧固定导航 + 中央工作区 + 右侧命令预览**。启动即可用，不依赖导入文件后才渲染；右侧预览可一键隐藏，让工作区占满剩余宽度。
- 菜单快捷键：`⌘1–⌘6` 切换准备文件 / 参数面板 / 编码队列 / 集成工具 / 性能监控 / 插件与远程；`⌥⌘1–⌥⌘6` 直达合并 / 混流 / 抽流 / 比特率可视化 / 质量评测 / Whisper 字幕；`⌘↩` 把准备文件按当前预设加入队列；`⇧⌘R` 开始全部任务。
- 原生文件面板、拖放、Finder 显示、打开方式（把视频/音频交给 FFmpegFreeUI 即加入准备文件）、系统提示音与 Dock 提请注意。
- 一切参数修改即时反映到右侧命令预览；命令以 argv 数组直接传给 FFmpeg，不经过 shell，路径含空格/中文/引号不会出错。
- 诊断命令：`FFmpegFreeUI --diagnose` 会列出实际找到的 FFmpeg/ffprobe、版本、编码器与数据目录，便于排障。

## 内置编解码器矩阵（FFmpeg 9.1）

| 类别 | 编码器 / 能力 |
|---|---|
| **VideoToolbox 硬件视频编码** | `h264_videotoolbox`、`hevc_videotoolbox`、`prores_videotoolbox`（支持质量 / 目标码率、配置文件、`-allow_sw 1` 回退；ProRes 预设默认允许 Apple 软件回退） |
| **软件视频编码** | `libx264`、`libx265`（含 10-bit）、`libsvtav1`、`libaom-av1`、`libvpx-vp9`、`prores_ks`、`ffv1` |
| **硬件音频编码** | `aac_at`（AudioToolbox） |
| **软件音频编码** | 原生 `aac`、`alac`、`flac`、`libopus`、`libmp3lame`、`ac3`、`eac3`、PCM 16/24-bit、复制流、禁用 |
| **硬件解码** | `-hwaccel videotoolbox` 可选，失败可关闭回退软件解码 |
| **容器** | MP4、QuickTime MOV、Matroska MKV、WebM、M4A、MP3、FLAC、WAV、Opus、Ogg |
| **滤镜与字幕** | 缩放、裁剪、帧率、旋转/翻转、hqdn3d 降噪、unsharp 锐化、libass 字幕烧录、任意自定义 `-vf` 链 |
| **质量分析** | `libvmaf`、`psnr`、`ssim`；真实测试验证全部 9 个内置预设可用 |

> VideoToolbox 的“质量 1–100”与 x264/x265 的 CRF 刻度完全不同；导入 Windows 预设时不会把 CRF 数字直接塞给硬件编码器，而是换算并给出警告。FFmpeg 能力全部来自启动时的真实 `-encoders/-decoders/-hwaccels/-filters/-muxers/-pix_fmts` 探测。

## 与 Windows 源项目的差异

**已移除 / 不再适用**：WinForms 设计器、LakeUI、DirectX/WPF/Vortice、.NET 运行时、NVENC/QSV/AMF/D3D12VA/Vulkan Video/Media Foundation 编码器、AviSynth、WMI/LibreHardwareMonitor、注册表、Windows 文件对话框/资源管理器、任务栏/托盘/跳转列表、PowerShell 更新器、Supporter DLL、ffplay（用 Finder/默认播放器打开输出）。

**macOS 新增 / 重设计**：

- Apple 芯片硬件编码与解码（VideoToolbox）、AudioToolbox AAC，以及内置的 FFmpeg 9.1 开箱即用方案。
- 原生 SwiftUI/AppKit 界面、系统菜单快捷键、原生文件面板与拖放、Dock/系统提示音、`--diagnose`。
- 应用数据放在 `~/Library/Application Support/FFmpegFreeUI`、日志放在 `~/Library/Logs/FFmpegFreeUI`，不再写入应用包或当前目录。
- 原生性能采样（host_processor_info / host_statistics64 / IOKit IOAccelerator），不使用 SMC 或提权辅助程序。
- 原生命令行插件协议替代 Windows `.3fui.dll`；UDP 远程调用仅本机回环，避免无认证 LAN 暴露。
- 任务步骤支持按步指定可执行文件（例如 FFmpeg 提音频 + whisper-cli 识别）。

## 技术栈与工程结构

| 层 | 技术 |
|---|---|
| 界面 | Swift 6、SwiftUI、AppKit、Observation、Canvas 图表 |
| 配置/状态 | `@Observable` / `@MainActor`、值类型预设、Codable JSON 版本化存储 |
| 任务内核 | Foundation `Process`、argv 直接执行、文件尾随（stdout/stderr 分离落盘）、POSIX 信号、PID + 启动时间身份校验 |
| 媒体 | FFmpeg 9.1 / ffprobe 9.1（独立子进程、自包含内置动态库） |
| 系统监控 | Darwin Mach APIs、sysctlbyname、IOKit、getloadavg |
| 网络 | Network.framework（UDP 监听，仅 127.0.0.1） |
| 测试 | XCTest，78 个核心/真实集成测试 |

```text
macOS/
├── Package.swift                  Swift 6 + macOS 14+，核心库 + 应用 + 测试
├── Sources/FFmpegFreeUICore/      预设、命令生成、FFmpeg 探测、队列与恢复、工具分析、监控、插件、远程协议
├── Sources/FFmpegFreeUI/          SwiftUI 应用、AppModel、RemoteControlServer、Diagnostics、Views
├── Tests/FFmpegFreeUICoreTests/   78 个测试（含真实 FFmpeg / whisper-cli 集成测试）
├── Scripts/                       fetch-ffmpeg / build-ffmpeg / bundle-ffmpeg / build-app / package-dmg / sign-notarize
└── README.md                      详细的 macOS 版文档
```

## 从源码构建

要求：Apple Silicon Mac、macOS 14+、Xcode 16+ / Swift 6（本仓库使用 Xcode 27.3 / Swift 6.4.4 验证）；可选 Homebrew 用于准备 FFmpeg 或 whisper.cpp。

```bash
cd macOS

# 开发便利：使用 Homebrew FFmpeg 并自包含打包（会自动 brew install ffmpeg）
./Scripts/fetch-ffmpeg.sh

# 发布推荐：从固定版本 FFmpeg 源码构建（示例版本 9.1）
# FFMPEG_VERSION=9.1 FFMPEG_SHA256=<校验值> ./Scripts/build-ffmpeg.sh

# 生成 .app（release + ad-hoc 签名；配置 CODESIGN_IDENTITY 可用 Developer ID 签名）
./Scripts/build-app.sh release

# 生成 DMG 与 .sha256
./Scripts/package-dmg.sh

open dist/FFmpegFreeUI.app
```

不先运行 FFmpeg 脚本也能构建，此时应用会按“自定义路径 → 内置 → Homebrew → `/usr/bin`”的顺序查找 FFmpeg。运行测试：

```bash
cd macOS
swift test

# 额外运行真实 whisper-cli 字幕集成测试（需 brew install whisper.cpp 与 ggml 模型）
FFMPEGFREEUI_TEST_WHISPER_MODEL=/path/to/ggml-tiny.bin swift test
```

当前验证环境：Apple M1、macOS 27.3、Swift 6.4.4、FFmpeg 9.1（Homebrew）、whisper.cpp 1.9.6、`ggml-tiny.bin`。设置模型环境变量后 **78 个测试全部运行并通过**；未设置时真实 Whisper 测试自动跳过；无真实 FFmpeg 时相关真实测试自动跳过。

## 致谢

**衷心感谢源项目 [Lake1059/FFmpegFreeUI](https://github.com/Lake1059/FFmpegFreeUI)：**

- 感谢 **Lake1059** 开源并长期维护 FFmpegFreeUI（3FUI）——一个真正面向进阶用户、参数透明、交互专业、无广告且生产力功能全部免费的 FFmpeg 压制工作站。
- 感谢 FFmpegFreeUI 的所有贡献者、文档作者、教程作者、插件作者与社区成员。macOS 版的编码器说明、预设理念、参数分组、队列与自恢复思路、集成工具规划都直接受益于源项目。
- 本仓库只包含 macOS 原生重写代码，不包含上游 Windows 工程与源码；请通过[上游仓库](https://github.com/Lake1059/FFmpegFreeUI)与[上游官网](https://ffmpegfreeui.top)支持原作者、查看 Windows 版说明。

**同时感谢以下开源项目与社区：**

- [FFmpeg](https://ffmpeg.org/) 及所有贡献者；x264、x265、SVT-AV1、libaom、libvpx、Opus、LAME、libass、dav1d、libvmaf、OpenSSL、xz 等编解码与媒体库。
- [whisper.cpp](https://github.com/ggml-org/whisper.cpp)（Georgi Gerganov 与贡献者）与 OpenAI Whisper 模型；模型文件不随应用分发。
- [Homebrew](https://brew.sh/) 提供 macOS FFmpeg 打包与开发构建生态。
- Apple 的 Swift、SwiftUI、AppKit、Network、IOKit、VideoToolbox、AudioToolbox 等框架。
- 所有在 macOS 版开发、测试与反馈中提供帮助的人。

## 许可与第三方组件

- 本仓库中 FFmpegFreeUI macOS 重写代码与上游 FFmpegFreeUI 代码采用 **MIT** 许可，全文见 [LICENSE.txt](LICENSE.txt)。
- 本仓库**不包含、不链接 LakeUI**（GPL-3.0-only）；macOS 界面完全由 SwiftUI/AppKit 实现。
- 发布用 `.app` 内置的 FFmpeg 9.1 为 **GPL 构建**（`--enable-gpl`，包含 x264/x265 等）。再次分发该 `.app` 或 DMG 时，请遵守 GPL：随附许可文本、构建信息与对应源码获取方式。相关文本位于 `FFmpegFreeUI.app/Contents/Resources/THIRD-PARTY-NOTICES.txt`、`FFmpegLicenses/`；构建信息见 `macOS/Helpers/FFMPEG-BUILD-INFO.txt`。
- 对应 FFmpeg 9.1 源码：<https://ffmpeg.org/releases/ffmpeg-9.1.tar.xz>；Homebrew 依赖源码信息：<https://github.com/Homebrew/homebrew-core>；上游各编码库源码见其官方仓库。macOS 侧的固定源码构建脚本为 `macOS/Scripts/build-ffmpeg.sh`。
- whisper.cpp、模型文件与 Homebrew 不属于应用包内容；应用不捆绑任何 Whisper 模型。

## 友情链接

- 上游仓库：[Lake1059/FFmpegFreeUI](https://github.com/Lake1059/FFmpegFreeUI)
- 上游官网：[ffmpegfreeui.top](https://ffmpegfreeui.top)
- 上游 FFmpeg 教程：[知乎 · 终末诗](https://zhuanlan.zhihu.com/p/2053530841180009271)、[ARXChem 的博客](https://www1.arxchem.top/docs/1)
- 源项目生态：FFF.Player / 3FP、FFF.Recorder / 3FR、3FCompare、VS Player、VideoEnhancer 等（详见[上游 README](https://github.com/Lake1059/FFmpegFreeUI#readme)）

> macOS 版是独立的社区非官方重写项目，与 Lake1059 及 FFmpegFreeUI 官方没有隶属关系。请勿就 macOS 版的问题向上游作者或上游社区群提问。
