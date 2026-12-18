# FFmpegFreeUI for macOS

这是 FFmpegFreeUI（3FUI）的原生 macOS 重写版：界面使用 **Swift 6 + SwiftUI + AppKit**，编码仍由 **FFmpeg 子进程**执行。它不依赖 .NET、WinForms、LakeUI、DirectX 或 Wine，也不尝试加载 Windows 版 DLL。

当前仓库中的 macOS 工程位于 `macOS/`，与 Windows 版源码并存，互不影响。

## 当前已实现

**核心编码工作流**

- 准备文件：拖放、选择文件/文件夹、递归添加、后台 `ffprobe` 读取时长/分辨率/编码/流信息、媒体信息面板
- 参数面板（7 个分组，实时写入命令预览）：
  - 输出：MP4 / MOV / MKV / WebM / M4A / MP3 / FLAC / WAV / Opus / Ogg，模板命名 `{name}` `{codec}` `{date}` `{time}`，输出目录，faststart，HEVC `hvc1` 标签，移除字幕流
  - 视频：VideoToolbox 硬件 H.264 / HEVC / ProRes，软件 x264 / x265 / SVT-AV1 / libaom-av1 / VP9 / ProRes / FFV1，复制流/禁用视频；CRF 或质量 1–100 或目标码率，x264/x265 两遍编码，配置文件、像素格式、编码取向、`-allow_sw` 回退、硬件解码
  - 画面：缩放（保持比例/拉伸）、帧率、旋转、水平/垂直翻转、画面裁剪
  - 音频：AudioToolbox AAC、FFmpeg AAC、ALAC、FLAC、Opus、LAME MP3、AC-3/E-AC-3、PCM 16/24-bit、复制/禁用
  - 滤镜与字幕：hqdn3d 降噪、unsharp 锐化、libass 字幕烧录（字体/字号）、自定义 `-vf` 滤镜
  - 剪辑：精确到毫秒的起止时间（`HH:MM:SS.mmm`、`MM:SS` 或秒数）
  - 高级：自定义 FFmpeg 参数（按 POSIX 引号拆分，不经过 shell）、当前 FFmpeg 状态、任务恢复说明
- 预设管理：9 个面向 Mac 的内置预设、新建、复制、另存为、保存、删除、还原、导入导出
- Windows 版 3FUI 预设 JSON 的尽力导入：NVENC/QSV/AMF/Media Foundation 映射到 VideoToolbox 或可用的软件编码器，并列出未迁移项与刻度换算提示
- 命令预览检查器：实时显示每一步命令、校验错误/警告、一键复制
- 编码队列：并发上限、自动开始、手动开始、暂停/继续/停止全部、单任务操作、日志筛选、自动滚动、完整命令查看、重试/重置/移除/清除已完成
- 任务内核：argv 直接执行（无 shell）、stdout 进度解析、stderr 日志落盘、SIGSTOP/SIGCONT 暂停、SIGINT→SIGTERM→SIGKILL 停止升级、进度/预计剩余时间/输出大小
- 崩溃恢复：记录 PID、进程启动时间、可执行路径、当前步骤和 stdout 偏移；重新打开应用时自动重连仍在运行的 FFmpeg，确认已正常结束的任务，标记异常中断的任务
- FFmpeg 版本管理：内置优先、自定义路径、Homebrew、系统路径；启动时实际探测编码器/解码器/硬件加速/滤镜/封装器/像素格式（不是只看文件是否存在）
- 集成工具（6 个）：
  - **合并**：concat demuxer 无损拼接同规格文件
  - **混流**：主视频 + 多路音频/字幕，流复制
  - **抽流**：视频/音频/字幕逐流提取，每条流一个队列任务
  - **比特率可视化**：ffprobe 读取每个数据包的真实大小，按 0.1 / 0.25 / 0.5 / 1 / 2 / 5 秒区间聚合；支持多文件、多流叠加曲线、图例与平均/最低/最高/时长/数据包/总大小统计
  - **质量评测**：参考视频 vs 一个或多个对比视频，逐帧 PSNR、SSIM、VMAF（libvmaf）；VMAF 模型自动/HD/HD 负向/4K/4K 负向/本地 JSON、mean / harmonic_mean / min 汇总、子采样、起止时间、硬件解码开关；结果表、逐帧曲线、完整命令与一键复制。PSNR/SSIM 解析逐帧 stats（缺失时回退解析 FFmpeg 摘要），VMAF 解析 libvmaf JSON 的 pooled metrics
  - **Whisper 字幕**：两种后端——FFmpeg `whisper` 滤镜（完整移植 Windows 版参数：模型、语言、翻译、queue、片段最大字符、GPU 模式/设备、VAD 模型与阈值/最短语音/最短静音，SRT/文本/JSON）与 `whisper-cli`（whisper.cpp：FFmpeg 提取 16 kHz 单声道 WAV → whisper-cli 生成 SRT/文本，支持 Metal GPU 或 `-ng`）。自动检测 FFmpeg 是否含 whisper 滤镜以及 `/opt/homebrew/bin/whisper-cli`，默认自动选择可用后端
- **性能监控**：原生 `SystemSampler` + 仪表盘页面——CPU 总使用率/用户/系统/空闲、每核心使用率、内存已用/可用/缓存/压缩/交换、Apple GPU 设备/渲染器/分块器利用率与使用内存（IOKit IOAccelerator PerformanceStatistics）、系统型号/负载均值/运行时间；最近 90 秒滚动曲线；每秒采样，可暂停/继续；显示队列中活动任务
- **插件与远程**：
  - 原生命令行插件：扫描 `Application Support/FFmpegFreeUI/Plugins/<插件目录>/plugin.json`，`arguments` 模板支持 `{input}`、`{output}`、`{extra}`，可自动生成输出文件名；插件任务进入统一队列，界面显示完整命令预览；自动写入插件目录 README
  - UDP 远程调用：兼容 Windows 版文本协议（`-test`、`-i <input> -3fui_file <preset>` + 入点/出点、`-ffmpeg ...` 原始命令），仅绑定 `127.0.0.1`，默认关闭；回复 `OK:` / `ERROR:`，最近请求与回复展示在界面；预设支持 Mac 导出格式和 Windows 3FUI 预设导入
- 内置 FFmpeg 打包：`Scripts/fetch-ffmpeg.sh`（开发便利）或 `Scripts/build-ffmpeg.sh`（固定源码构建），生成的 `.app` 可在没有 Homebrew 的机器上运行
- 原生体验：系统文件面板、拖放、Finder 显示、菜单快捷键（⌘1–6 切换页面、⌥⌘1–6 直达六个集成工具）、Dock 通知/系统声音、打开方式（把媒体文件拖到 `.app` 或“打开方式”加入准备文件）、设置窗口、`--diagnose` 诊断模式

**测试**：`swift test` 共 78 个测试，覆盖命令生成/转义/校验、输出命名、进度解析、Windows 预设导入、合并/混流/抽流、比特率分析、PSNR/SSIM/VMAF、Whisper 参数、远程协议、插件扫描、系统采样、队列暂停恢复/停止/并发/持久化/重连、每步可执行文件覆盖，以及真实 FFmpeg 端到端测试（全部内置预设、两遍 x264、真实质量评测与比特率分析，设置模型环境变量后还包括真实 whisper-cli 字幕生成）。

## 尚未移植 / 不适用

除 Agent 智能体外，计划中的其他模块都已移植。当前剩余项：

| 功能 | 状态与原因 |
|---|---|
| **Agent 智能体**（OpenAI 兼容端点、工具调用、zsh 终端、Skills、会话存储） | 未移植；侧边栏标记为“规划中”。Windows 版约 1 万行核心逻辑，需要单独设计 macOS 权限模型、终端工具与端点客户端 |
| 社区页面 | Windows 版本身就是“敬请期待”占位页面，没有实际功能可移植，因此 macOS 侧栏不增加空入口 |
| Supporter Pack / 付费个性化 | 依赖上游闭源 `FFmpegFreeUISupporter_v6.dll` 与后端激活服务，仓库中没有实现，无法移植；macOS 版没有激活/账号系统 |
| Sparkle 自动更新 | 尚未接入；更新源与签名 appcast 属于发布运维工作，`sign-notarize.sh` 已提供公证分发基础 |
| XPSNR 指标 | 质量评测已支持 PSNR / SSIM / VMAF；XPSNR 暂未加入界面（FFmpeg 的 xpsnr 滤镜存在，但加权汇总公式与兼容性验证另行处理） |
| HDR 专用 VMAF 模型 / CUDA 滤镜 | macOS 版 VMAF 在缩放到参考分辨率并转为 yuv420p 后对比；`libvmaf_cuda` 与 HDR 专用预处理不适用/未实现 |
| whisper-cli 的 JSON 输出、VAD、片段长度 | 这些参数由 FFmpeg whisper 滤镜后端完整支持；whisper-cli 后端支持 SRT/纯文本、语言、翻译、禁用 GPU |
| 性能监控的温度/风扇/功耗/独立显卡引擎 | Apple Silicon 没有等价的公开无特权接口，不用 SMC 内核扩展或提权辅助程序；GPU 只展示 IOAccelerator 可用字段 |
| 远程调用跨设备访问 | UDP 监听只绑定 `127.0.0.1`，避免无认证的公网/LAN 命令注入；跨设备远程调用需后续独立认证方案 |
| Windows `.3fui.dll` 插件 | 不加载 .NET 程序集；改用原生命令行插件协议，旧插件需要按新格式重写 |
| 旧版 `ffplay` 调试播放器 | 不打包 `ffplay`；用 Finder/默认播放器打开输出文件 |
| 更多参数页 | Windows 版中的超分插件、插帧（NV-FRUC）、动态模糊、胶片颗粒、去隔行、完整色彩管理（zscale/tonemap）、章节/附件/封面、stream disposition 等参数面板尚未逐项移植；当前可用“自定义 `-vf`”“额外 FFmpeg 参数”以及远程原始 FFmpeg 命令覆盖这些高级用法 |
| VapourSynth / AviSynth 帧服务器 | 未包含；AviSynth 仅 Windows。VapourSynth 在 macOS 上可作为外部工具链单独使用，尚未集成到参数面板 |

Windows 专属且已移除的东西：WinForms 设计器、LakeUI、DirectX/WPF/Vortice、NVENC/QSV/AMF/D3D12VA/Vulkan Video/Media Foundation 编码器、AviSynth、WMI/LibreHardwareMonitor、注册表、Windows 文件对话框、任务栏/托盘/跳转列表、PowerShell 更新器、Supporter DLL。

## 构建

环境要求：

- Apple Silicon Mac（arm64）
- macOS 14 Sonoma 或更新
- Xcode 16+ / Swift 6（本工程用 Swift 6.4.4 / Xcode 27.3 验证）
- 可选：Homebrew（仅用于准备 FFmpeg 构建依赖；生成后的 `.app` 运行时不依赖 Homebrew）

```bash
cd macOS

# 方式 A：开发便利，使用 Homebrew FFmpeg 并把二进制和 19 个 dylib 自包含打包
# （Homebrew 未安装 ffmpeg 时会自动 brew install ffmpeg）
./Scripts/fetch-ffmpeg.sh

# 方式 B：从固定版本 FFmpeg 源码构建（发布构建推荐）
# 会安装构建依赖并下载、编译 FFmpeg 9.1
FFMPEG_VERSION=9.1 ./Scripts/build-ffmpeg.sh

# 生成 dist/FFmpegFreeUI.app（默认 release + ad-hoc 签名）
./Scripts/build-app.sh release

open dist/FFmpegFreeUI.app
```

不先运行 FFmpeg 脚本也可以构建，此时 `.app` 不含内置 FFmpeg，会按“自定义路径 → 内置 → Homebrew → `/usr/bin`”的顺序查找。应用内置的 FFmpeg 位于 `Contents/Helpers/ffmpeg`，同目录有 `ffprobe` 和 `lib/`。

### 发布签名与公证

```bash
CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
  ./Scripts/build-app.sh release

xcrun notarytool store-credentials "ffmpegfreeui-notary" \
  --apple-id "you@example.com" --team-id "TEAMID" --password "app-specific-password"

CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE="ffmpegfreeui-notary" \
  ./Scripts/sign-notarize.sh
```

- 使用真实 Developer ID 时，`build-app.sh` 会以 hardened runtime + timestamp 签名所有 dylib、辅助程序和主程序。dylib 与主程序必须使用**同一 Team ID**，否则 hardened runtime 的 library validation 会拒绝加载（这也是 ad-hoc 本地构建不加 hardened runtime 的原因）。
- 生成的发布包需要附带 `Resources/FFmpegLicenses`、对应 FFmpeg 源码与构建脚本。详见 `THIRD-PARTY-NOTICES.txt`。
- 本工程不使用 App Sandbox，目标分发方式是 Developer ID 公证的 DMG，不是 Mac App Store。若未来要上架 App Store，需要另做沙盒、权限和许可方案（GPL 编码器与外部进程都需重新评估）。

### 诊断

```bash
./dist/FFmpegFreeUI.app/Contents/MacOS/FFmpegFreeUI --diagnose
```

输出会列出应用实际找到的 FFmpeg/ffprobe 候选、选中的路径、版本、核心编码器是否存在以及数据目录，便于排查“应用找不到 FFmpeg / 缺少编码器”的问题。

## 新模块使用说明

### 比特率可视化

1. 打开“集成工具”（⌘4 / ⌥⌘4）→“比特率可视化”。
2. 添加文件，等待 ffprobe 读取媒体流；勾选需要分析的视频/音频流（默认全选）。
3. 选择采样间隔后点击“开始分析”。每个数据点来自该时间区间内数据包 `size` 之和换算出的平均码率（kbps），曲线下方列出各流平均值/最低/最高/时长/数据包数与总大小。
4. 支持同时叠加多个文件的视频与音频流；移除某个文件会移除它的曲线。

核心函数：`BitrateAnalyzer.streams(from:)`、`BitrateAnalyzer.analyze(ffprobeURL:inputURL:stream:bucketSeconds:)`；真实测试验证了分组码率、零区间、总字节数与真实 MP4 数据包分析。

### 质量评测

1. “集成工具”→“质量评测”，选择参考视频（读取分辨率用于缩放和自动 VMAF 模型）和一个或多个对比视频。
2. 勾选 PSNR / SSIM / VMAF，设置 VMAF 模型、汇总方式、子采样、起止时间、是否优先 VideoToolbox 硬件解码。
3. 点击“开始评测”。每个文件按指标依次执行独立 FFmpeg 进程，结果表显示指标值；点击单元格查看逐帧曲线、平均值/调和平均/最低帧及完整命令。
4. 评测会先把两路视频用 `scale=参考宽:参考高:flags=bicubic,format=yuv420p,setpts=PTS-STARTPTS` 对齐，再用 `psnr` / `ssim` / `libvmaf` 滤镜比较；VMAF 使用 libvmaf 的 JSON 日志与 pooled metrics。当前不包含 XPSNR 与 HDR 专用 VMAF 预处理。

核心函数：`QualityAnalyzer.makeInvocation(...)`、`QualityAnalyzer.run(...)`、`QualityAnalyzer.parseResult(...)`。真实 FFmpeg 测试会对生成的高低码率视频实际跑 PSNR、SSIM、VMAF 并检查帧数与数值范围。

### Whisper 字幕

- **后端 A：FFmpeg `whisper` 滤镜**：需要所用 FFmpeg 编译了 whisper 滤镜（`ffmpeg -filters` 中能看到 `whisper`）。Homebrew 的常规 `ffmpeg` 9.1 构建不包含它；界面会显示“当前 FFmpeg 未包含 whisper 滤镜”。此路径的选项与 Windows 版一致：模型 `model=`、语言、翻译、`queue`、`use_gpu`/`gpu_device`、`destination`、`format`（srt/text/json）、`max_len`、`vad_model`/`vad_threshold`/`vad_min_speech_duration`/`vad_min_silence_duration`；FFmpeg 媒体输出丢弃到 null。
- **后端 B：whisper.cpp（whisper-cli）**：`brew install whisper.cpp` 后自动找到 `/opt/homebrew/bin/whisper-cli`（也可在界面指定路径或设置 `WHISPER_CLI_PATH`）。任务包含两步：FFmpeg 提取 16 kHz 单声道 WAV，然后由队列用该步的 `executablePath` 直接启动 whisper-cli 生成 SRT/文本。该后端不启用 VAD、片段长度与 JSON 输出。
- **模型**：不自带，需要从 [whisper.cpp 模型页](https://huggingface.co/ggerganov/whisper.cpp/tree/main) 下载 ggml 模型（如 `ggml-tiny.bin`、`ggml-base.bin`），在“模型文件”处选择。VAD 模型下载页也提供按钮。
- 任务进入编码队列，可暂停/继续/停止；识别完成条件是最终字幕文件存在。真实集成测试（设置 `FFMPEGFREEUI_TEST_WHISPER_MODEL` 后运行）会用 `say` 合成语音，经 FFmpeg 提音频、whisper-cli 识别并验证 SRT 内容。

### 性能监控

- 侧边栏“性能监控”或 ⌘5。首次采样需要约 0.5 秒建立 CPU tick 差值，之后每秒更新。
- CPU：`host_processor_info` 每核心 user/system/nice/idle tick 差值；内存：`host_statistics64` + `vm.swapusage` + `sysctlbyname`；GPU：IOKit `IOAccelerator` 的 `PerformanceStatistics`（Device / Renderer / Tiler Utilization %、In use / Alloc system memory）；负载：`getloadavg`。
- 不使用 SMC 或任何特权辅助程序，也不伪造温度、风扇、功耗或独立显存数据。若某台机器没有 IOAccelerator 性能统计，GPU 卡片显示“无 GPU 性能统计”。

### 插件

插件目录：`~/Library/Application Support/FFmpegFreeUI/Plugins/`。每个插件一个子目录：

```
Plugins/
└── com.example.mytool/
    ├── plugin.json
    └── run.sh          # 需要 chmod +x
```

`plugin.json`：

```json
{
  "id": "com.example.mytool",
  "name": "我的工具",
  "version": "1.0.0",
  "description": "把输入文件交给自己的脚本处理",
  "executable": "run.sh",
  "arguments": ["{input}", "{output}", "{extra}"],
  "outputExtension": "mp4"
}
```

- `executable` 必须是插件目录内的相对路径且可执行；不允许绝对路径或 `..` 跳出目录（扫描时会拒绝并报告原因）。
- `arguments` 可选，支持 `{input}`、`{output}`、`{extra}` 占位符；没有模板时默认传 `<input> <output> [extra...]`；模板没有 `{extra}` 时额外参数追加在末尾。
- 在“插件与远程”页选择插件、输入/输出文件与额外参数，可看到完整命令预览并加入编码队列。插件进程直接运行（不经 shell），使用用户权限；只安装可信插件。
- 首次打开“插件与远程”页或点击“打开插件目录”会在插件目录生成 `README.md` 说明。

### 远程调用（UDP）

- “插件与远程”页开启监听（默认关闭），端口默认 `10591`，仅绑定 `127.0.0.1`。配置保存在 `settings.json` 的 `remoteEnabled` / `remotePort`。
- 每条 UDP 文本报文遵循以下格式之一：
  - `-test` → 回复 `OK: FFmpegFreeUI macOS remote control ready`
  - `-i /abs/input.mp4 -3fui_file /abs/preset.json [-3fuiVideoHelperInPointTime 00:00:10 -3fuiVideoHelperOutPointTime 00:01:00]` → 读取 Mac 导出预设或尽力导入 Windows 3FUI 预设，应用入点/出点后按模板重新命名并加入队列；回复 `OK: queued encode task <UUID>`
  - `-ffmpeg -i /abs/in.mp4 ... /abs/out.mp4` → 原始 FFmpeg 参数任务；自动补齐缺失的 `-hide_banner`、`-nostdin`、`-y`、`-progress pipe:1`、`-nostats`，最后一个参数作为输出路径。也兼容把完整命令作为一个带引号的参数传入；开头的 `ffmpeg` 可执行文件名会被去掉。
- 成功回复以 `OK:` 开头，失败回复以 `ERROR:` 开头并带中文原因；最近一次请求与回复会显示在界面。
- 用 `printf '%s' '-test' | nc -u -w1 127.0.0.1 10591` 测试。任务是否立即执行取决于队列的“自动开始”设置。
- 因为 UDP 无认证，监听不暴露到局域网；如果需要跨设备控制，应在认证/白名单/独立进程层另行实现。

## 工程结构

```
macOS/
├── Package.swift                      Swift 6，macOS 14+，两个 target + 测试
├── Sources/
│   ├── FFmpegFreeUICore/              可独立测试的核心库（不依赖 UI）
│   │   ├── Models/                    Preset、AppSettings、EncodingTask 等值类型
│   │   ├── Media/                     FFmpegLocator、FFmpegProbe、CommandRunner、
│   │   │                              CommandBuilder、OutputPlanner、MediaInfo、PresetValidator
│   │   ├── Presets/                   BuiltinPresets、PresetStore、WindowsPresetImporter
│   │   ├── Queue/                     QueueCoordinator、ProgressParser、ProcessIdentity
│   │   ├── Monitoring/                SystemSampler（CPU/内存/IOKit GPU 原生采样）
│   │   ├── Tools/                     IntegrationBuilders、BitrateAnalyzer、QualityAnalyzer、
│   │   │                              WhisperBuilder、RemoteCommand、PluginManager
│   │   └── Utilities/                 Timecode、ArgumentTokenizer、AtomicJSON/AppPaths
│   └── FFmpegFreeUI/                  SwiftUI 应用
│       ├── FFmpegFreeUIApp.swift      Window + Settings + 菜单命令（含 ⌥⌘1–6 工具快捷键）
│       ├── AppModel.swift             @MainActor @Observable 应用状态与远程请求处理
│       ├── RemoteControlServer.swift  Network.framework UDP 监听（127.0.0.1）
│       ├── Diagnostics.swift          --diagnose
│       ├── Theme.swift / FileDialogs.swift
│       └── Views/                     ContentView、PrepareFiles、ParameterPanel、CommandPreview、
│                                      Queue、Tools（6 个工具）、BitrateTool、QualityTool、WhisperTool、
│                                      Performance、Extensions、Charts、Settings
├── Tests/FFmpegFreeUICoreTests/       78 个测试
├── Scripts/                           FFmpeg 打包/构建、.app 构建、签名公证
├── Helpers/                           构建中间产物（被 .gitignore 忽略）：自包含 FFmpeg
└── dist/                              生成的 .app（被 .gitignore 忽略）
```

### 核心设计

- **命令即 argv**：`CommandBuilder` 生成 `[String]`，`Process` 直接执行，不拼接 shell 字符串。额外参数用 `ArgumentTokenizer` 解析（支持引号与反斜杠），没有变量展开或命令替换。
- **预设只是数据**：`EncodingPreset` 是可 Codable/Sendable 的纯值类型。`CommandBuilder` 是无状态纯函数，容易做黄金测试；Agent 阶段可以直接复用同一套字段与命令模型。
- **能力探测驱动**：`FFmpegProbe` 通过实际的 `-encoders`、`-decoders`、`-hwaccels`、`-filters`、`-muxers`、`-pix_fmts` 输出构建集合；界面据此标记可用/缺失编码器，校验器据此给出错误。
- **输出落盘分离**：每个任务的 `stdout`（`-progress pipe:1`）和 `stderr`（FFmpeg 日志）分别直接写入日志文件；应用只做文件尾随（增量读取 + 行解码）。这使应用退出后子进程仍可继续写，重启后也能从偏移恢复，同时避免管道缓冲与背压问题。
- **身份识别**：重启恢复时用 PID + 内核记录的进程启动时间判断是否为同一进程；启动时间不可读时才退化为可执行路径比较。这防止 PID 复用误连，也允许包装脚本/重新 exec 的进程保持同一身份。
- **每任务快照**：加入队列时保存完整参数与步骤；之后修改预设不会影响已入队任务。执行时二进制路径随任务保存，避免切换 FFmpeg 后语义漂移。
- **主线程模型**：`QueueCoordinator` 是 `@MainActor @Observable`，每 200ms 尾随一次日志并更新进度；文件读取量很小，且所有状态变更都在主 actor 上串行化，避免数据竞争。耗时编码全部在 FFmpeg 子进程中。

## 数据位置

| 内容 | 路径 |
|---|---|
| 设置 | `~/Library/Application Support/FFmpegFreeUI/settings.json` |
| 自定义预设 | `~/Library/Application Support/FFmpegFreeUI/presets.json` |
| 队列快照 | `~/Library/Application Support/FFmpegFreeUI/queue.json` |
| 任务 stdout/stderr | `~/Library/Logs/FFmpegFreeUI/queue/<UUID>.stdout.log` / `.stderr.log` |
| 两遍编码统计文件 | `~/Library/Caches/FFmpegFreeUI/passlog/<UUID>/` |
| 合并工具 concat 列表 | `~/Library/Caches/FFmpegFreeUI/tools/concat-<UUID>.txt` |

不写注册表、不写应用包内部、不把数据放到当前目录（`.app` 从 Finder 启动时通常不可写）。

## 内置编解码器矩阵

**视频硬件编码（VideoToolbox）**

- `h264_videotoolbox` — 高兼容硬件 H.264
- `hevc_videotoolbox` — 主力硬件 HEVC，支持质量 1–100 / 目标码率、main / main10 / main42210 配置
- `prores_videotoolbox` — 硬件 ProRes（Proxy / LT / 422 / 422 HQ / 4444 / 4444 XQ）；内置预设默认带 `-allow_sw 1`，在没有可用硬件 ProRes 会话的 Mac 上自动回退到 Apple 软件 ProRes

**视频软件编码**

- `libx264`（含 8/10-bit 与 4:2:2/4:4:4 像素格式选项）、`libx265`（含 main10）、`libsvtav1`、`libaom-av1`、`libvpx-vp9`、`prores_ks`、`ffv1`

**音频**

- `aac_at`（AudioToolbox 硬件）、原生 `aac`、`alac`、`flac`、`libopus`、`libmp3lame`、`ac3`、`eac3`、`pcm_s16le`、`pcm_s24le`、`copy`、禁用

**解码/滤镜**

- 解码：`-hwaccel videotoolbox` 可选；失败时关闭即可回退软件解码
- 滤镜：`scale`、`crop`、`fps`、`transpose`、`hflip`/`vflip`、`hqdn3d`、`unsharp`、`subtitles`/`ass`（libass）、任意自定义 `-vf` 链；不可用的滤镜会在探测与校验阶段提示

**不包含**：NVENC / QSV / AMF / D3D12VA / Vulkan Video / Media Foundation 编码器、AviSynth、D3D/CUDA/QSV 滤镜、Windows Media Foundation AAC/MP3。自定义 FFmpeg 若包含其中某些编码器，目前界面只暴露 Mac 相关编码器目录，不会显示 Windows 硬件编码器项。

> 注意：VideoToolbox 的质量刻度与 x264/x265 的 CRF 完全不同，不能直接照搬数字。Windows 预设导入器在把软件编码器质量值换算到硬件编码器时会给出警告，请按实际效果重新调整。

## 后续路线

1. **Agent 智能体**：OpenAI 兼容端点客户端、流式输出、模型/推理级别设置、工具调用（参数面板、队列、文件读写、质量评测、Whisper）、`/bin/zsh` 终端（明确权限等级与工作目录限制）、Skills/会话存储；复用 `FFmpegFreeUICore` 的预设字段、队列与远程任务 API。
2. **Sparkle 2 自动更新**：EdDSA 签名 appcast、更新源与回滚策略。
3. **更多参数页**：完整色彩管理（zscale/tonemap）、抽帧/插帧、动态模糊、胶片颗粒、扫描方式、平滑断层、章节/附件/封面、stream disposition、LUT 与超分插件。
4. **远程认证层**：在可信网络中提供带 token/白名单的可选跨设备 API。
5. **XPSNR / HDR VMAF**：在 libvmaf 与 ffmpeg 构建验证后加入合适的汇总和 HDR 色彩传递。

## 测试

```bash
cd macOS
swift test

# 额外运行真实 whisper-cli 字幕集成测试（需要 brew install whisper.cpp 与 ggml 模型）
FFMPEGFREEUI_TEST_WHISPER_MODEL=/path/to/ggml-tiny.bin swift test
```

- 纯逻辑/伪 FFmpeg 测试覆盖：命令生成/转义/校验、输出命名、进度解析、Windows 预设导入、合并/混流/抽流、比特率分桶解析、质量结果/命令/VMAF JSON 解析、Whisper 参数与路径转义、远程命令解析、插件扫描/模板展开/路径逃逸拒绝、系统采样、队列暂停恢复/停止/并发/持久化/重连、每步可执行文件覆盖。
- 真实 FFmpeg 测试（机器上没有 FFmpeg 时自动跳过）覆盖：能力与媒体探测、全部 9 个内置预设真实编码 + ffprobe 校验、真实两遍 x264、真实 PSNR/SSIM/VMAF 对比与真实比特率分析、真实 whisper-cli 字幕生成（需显式设置模型环境变量，否则跳过）。
- 验证环境：Apple Silicon（Apple M1）、macOS 27.3、Swift 6.4.4、FFmpeg 9.1（Homebrew）、whisper.cpp 1.9.6、`ggml-tiny.bin`。在 FFmpeg 存在且设置 `FFMPEGFREEUI_TEST_WHISPER_MODEL` 时，**78 个测试全部运行并通过**；不设置模型环境变量时，真实 Whisper 测试自动跳过（77 个运行、0 失败）；没有真实 FFmpeg 时，相关真实测试自动跳过。

## 许可

- FFmpegFreeUI 上游工程与 macOS 重写代码使用 MIT 许可（见根目录 `LICENSE.txt`）。
- 内置 FFmpeg 含 `--enable-gpl`（x264/x265），属于 GPL 构建。分发带内置 FFmpeg 的 `.app` 时，必须同时提供对应 FFmpeg 源码、构建脚本与许可文本；详见 `THIRD-PARTY-NOTICES.txt` 与 `Helpers/FFMPEG-BUILD-INFO.txt`。
- 本工程不包含或链接 LakeUI（GPL-3.0-only）；macOS 界面完全由 SwiftUI/AppKit 实现。
- `Scripts/fetch-ffmpeg.sh` 是开发便利脚本，直接打包本机 Homebrew 的 FFmpeg 及其动态库；正式发布请使用 `Scripts/build-ffmpeg.sh` 固定版本与校验值，或自行准备满足 GPL 义务的 FFmpeg 构建。
