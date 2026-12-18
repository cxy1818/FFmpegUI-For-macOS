# 3FUI macOS 6.6.12 · 首个 macOS 原生 Swift 重写版

> **非官方 macOS 重写版说明**
>
> 这是基于 [Lake1059/FFmpegFreeUI](https://github.com/Lake1059/FFmpegFreeUI) 的**社区非官方 macOS 原生重写版**，不是源项目的官方 Windows 发行版，也不由 Lake1059 维护。
>
> 衷心感谢 **Lake1059** 与 FFmpegFreeUI 全体贡献者开源了如此专业、完整的 MIT 项目。macOS 版的编码器说明、预设理念、参数分组、队列自恢复思路与集成工具规划都直接受益于源项目。请通过[上游仓库](https://github.com/Lake1059/FFmpegFreeUI)与[上游官网](https://ffmpegfreeui.top)支持原作者；macOS 版的问题请反馈到[本仓库 Issues](https://github.com/cxy1818/FFmpegFreeUI-macOS/issues)。

## 🖼️ 界面截图

以下截图来自当前 macOS 6.6.12 构建（Apple Silicon，深色模式）。

### 准备文件

![macOS 版准备文件页面](https://raw.githubusercontent.com/cxy1818/FFmpegFreeUI-macOS/main/docs/screenshots/macos-prepare-files.png)

*原生三栏界面：左侧导航、中央拖放区、右侧实时命令预览。*

### 参数面板

![macOS 版参数面板](https://raw.githubusercontent.com/cxy1818/FFmpegFreeUI-macOS/main/docs/screenshots/macos-parameter-panel.png)

*参数分组与 VideoToolbox 硬件 HEVC 设置；改动即时反映到命令预览。*

### 性能监控

![macOS 版性能监控](https://raw.githubusercontent.com/cxy1818/FFmpegFreeUI-macOS/main/docs/screenshots/macos-performance.png)

*Apple M1 的 CPU、内存与 GPU 原生采样；不安装内核扩展或提权辅助程序。*

## 📦 安装包

| 文件 | 大小 | 说明 |
|---|---|---|
| `FFmpegFreeUI-macOS-6.6.12-arm64.dmg` | 21 MB | Apple Silicon 安装镜像（应用拖入 Applications 即可） |
| `FFmpegFreeUI-macOS-6.6.12-arm64.dmg.sha256` | — | SHA-256 校验值 |

**SHA-256**

```text
6c114beb7f70d729dac9d7891e98a14741a8ec73669005183785a076cddd83a2  FFmpegFreeUI-macOS-6.6.12-arm64.dmg
```

校验命令：

```bash
shasum -a 256 FFmpegFreeUI-macOS-6.6.12-arm64.dmg
```

**系统要求**：Apple Silicon Mac（arm64，M1 / M2 / M3 / M4 等），macOS 14 Sonoma 或更新版本；不支持 Intel Mac。应用已内置 FFmpeg 9.1 / ffprobe 与全部核心动态库，无需安装 Homebrew 或额外解码器。

> **修订说明**：安装包与源码仓库已移除上游 3FUI 图标，应用改用 macOS 默认应用图标；上面的 SHA-256 对应移除图标后重新生成的镜像。

## ⚠️ 首次打开（重要）

当前安装包使用 **ad-hoc 本地签名，未经过 Apple Developer ID 公证**。从网络下载后，macOS 可能提示“无法验证开发者”或“已损坏，无法打开”，这不是文件损坏。

1. 打开 DMG，把 `FFmpegFreeUI` 拖入 `Applications`。
2. 在“应用程序”中**右键点击 FFmpegFreeUI → 打开 → 在弹窗中再次点击“打开”**。
3. 如仍提示“已损坏”或无法验证，在“终端”执行：

```bash
xattr -dr com.apple.quarantine /Applications/FFmpegFreeUI.app
```

DMG 内附有离线版 `首次启动说明（必读）.txt`。仓库已提供 `macOS/Scripts/sign-notarize.sh`，拥有 Apple Developer 证书的维护者可自行完成正式签名、公证与分发。

## ✨ 本版内容

这是 macOS 原生重写版的**首个公开版本**，对应上游 FFmpegFreeUI 6.6.12 的功能范围与预设理念，界面使用 **Swift 6 + SwiftUI + AppKit** 完全重写，不依赖 .NET、WinForms、LakeUI、DirectX 或 Wine。

### 核心编码工作流

- **准备文件**：拖放 / 选择文件与文件夹、递归添加、后台 ffprobe 读取时长/分辨率/编码/流信息、媒体信息面板。
- **参数面板**（7 个分组，修改即时反映到右侧命令预览）：
  - 输出：MP4 / MOV / MKV / WebM / M4A / MP3 / FLAC / WAV / Opus / Ogg，`{name}` `{codec}` `{date}` `{time}` 命名模板，输出目录、faststart、HEVC `hvc1` 标签、移除字幕流。
  - 视频：VideoToolbox 硬件 H.264 / HEVC / ProRes；软件 x264 / x265 / SVT-AV1 / libaom-av1 / VP9 / ProRes / FFV1；CRF 或质量 1–100 或目标码率、两遍编码、配置文件、像素格式、编码取向、`-allow_sw` 回退、硬件解码。
  - 画面：缩放（保持比例/拉伸）、帧率、旋转、翻转、裁剪。
  - 音频：AudioToolbox AAC、FFmpeg AAC、ALAC、FLAC、Opus、LAME MP3、AC-3/E-AC-3、PCM 16/24-bit、复制/禁用。
  - 滤镜与字幕：hqdn3d 降噪、unsharp 锐化、libass 字幕烧录（字体/字号）、自定义 `-vf`。
  - 剪辑：毫秒级起止时间；高级：自定义 FFmpeg 参数（按 POSIX 引号拆分，不经过 shell）。
- **预设管理**：9 个面向 Mac 的内置预设；新建、复制、另存为、保存、删除、还原、导入导出；**尽力导入 Windows 版 3FUI 预设**并提示兼容性/刻度换算。
- **命令预览**：实时展示每一步命令、校验错误与警告、一键复制；以 argv 数组直接执行，不经过 shell。
- **编码队列**：并发上限、自动开始、开始/暂停/继续/停止全部、单任务操作、日志筛选与自动滚动、完整命令查看、重试/重置/移除/清除已完成。
- **崩溃恢复**：记录 PID、内核启动时间、可执行路径、当前步骤与 stdout 偏移；退出应用后 FFmpeg 继续运行，重新打开时自动重连并继续解析进度，已正常结束的自动归档。
- **FFmpeg 版本管理**：内置优先、自定义路径、Homebrew、系统路径；启动时真实探测编码器/解码器/硬件加速/滤镜/封装器/像素格式。
- **原生三栏界面**：固定左侧导航 + 中央工作区 + 右侧命令预览（可一键隐藏）；`⌘1–⌘6` 切换页面，`⌥⌘1–⌥⌘6` 直达工具；支持 Finder 打开方式、拖放、系统提示音、Dock 提请注意、`--diagnose` 诊断模式。

### 集成工具（6 个）

| 工具 | 说明 |
|---|---|
| **合并** | concat demuxer 无损拼接同规格文件 |
| **混流** | 主视频 + 多路音频/字幕，流复制；默认 MKV，可选 MP4/MOV |
| **抽流** | 视频/音频/字幕逐流提取；每条流生成一个独立队列任务 |
| **比特率可视化** | ffprobe 逐包统计；0.1 / 0.25 / 0.5 / 1 / 2 / 5 秒区间聚合；多文件多流叠加曲线与统计表 |
| **质量评测** | PSNR / SSIM / VMAF（libvmaf）；模型自动/HD/HD 负向/4K/4K 负向/本地 JSON、汇总方式、子采样、剪辑区间、硬件解码；逐帧曲线与完整命令 |
| **Whisper 字幕** | ① FFmpeg `whisper` 滤镜（模型/语言/翻译/queue/max_len/GPU/VAD/SRT/文本/JSON）；② `whisper-cli`（FFmpeg 提取 16 kHz 单声道 WAV → whisper.cpp，SRT/文本、Metal GPU 或 `-ng`）。自动检测后端，模型自备 |

### 性能监控

- 原生采样：CPU 总使用率与每核心使用率（`host_processor_info`）、内存/缓存/交换（`host_statistics64` + `vm.swapusage`）、Apple GPU 利用率与使用内存（IOKit `IOAccelerator` PerformanceStatistics）、系统型号、负载均值、运行时间。
- 90 秒滚动曲线，每秒采样，可暂停/继续；显示当前编码队列活动。
- 不使用 SMC/内核扩展/提权辅助程序，不伪造温度、风扇、功耗或独立显存。

### 插件与远程调用

- **原生命令行插件**：`Plugins/<目录>/plugin.json` + 可执行文件；`arguments` 模板支持 `{input}` `{output}` `{extra}`；拒绝绝对路径与 `..` 越界；任务进入统一编码队列并显示完整命令。**旧版 Windows `.3fui.dll` 不加载。**
- **UDP 远程调用**：兼容 Windows 版文本协议——`-test`、`-i <input> -3fui_file <preset>`（可带入点/出点）、`-ffmpeg ...` 原始命令；**仅监听 `127.0.0.1`**，默认关闭；成功回复 `OK:`、失败回复 `ERROR:`，界面显示最近请求与回复。

### 内置编解码器（FFmpeg 9.1，已随包内置）

- **硬件视频编码**：`h264_videotoolbox`、`hevc_videotoolbox`、`prores_videotoolbox`（ProRes 预设默认允许 Apple 软件回退）
- **软件视频编码**：`libx264`、`libx265`、`libsvtav1`、`libaom-av1`、`libvpx-vp9`、`prores_ks`、`ffv1`
- **音频**：`aac_at`、原生 `aac`、`alac`、`flac`、`libopus`、`libmp3lame`、`ac3`、`eac3`、`pcm_s16le`、`pcm_s24le`
- **硬件解码**：可选 `-hwaccel videotoolbox`
- **容器**：MP4 / MOV / MKV / WebM / M4A / MP3 / FLAC / WAV / Opus / Ogg

### 验证

- **78 个测试全部通过**（真实 whisper-cli 测试需设置 `FFMPEGFREEUI_TEST_WHISPER_MODEL`；未设置时自动跳过）。
- 真实 FFmpeg 测试覆盖：能力/媒体探测、全部 9 个内置预设真实编码 + ffprobe 校验、真实两遍 x264、真实 PSNR/SSIM/VMAF 对比、真实比特率分析、真实 whisper-cli 字幕生成。
- 真实验证环境：Apple M1、macOS 27.3、Swift 6.4.4、FFmpeg 9.1（Homebrew）、whisper.cpp 1.9.6、`ggml-tiny.bin`。
- DMG 经 `hdiutil verify` 校验、挂载后应用经 `codesign --verify --deep --strict`、`--diagnose` 确认内置 FFmpeg 可用。

## 🚫 暂未包含

- **Agent 智能体**：未移植，侧边栏标记“规划中”；需要独立设计 macOS 权限模型、端点客户端与 zsh 工具层。
- 社区页面（上游本身为“敬请期待”占位）与 Supporter Pack / 付费个性化（上游闭源 DLL 与激活服务，无法移植）。
- Sparkle 自动更新（尚无更新源与签名 appcast）。
- XPSNR、HDR 专用 VMAF 预处理；whisper-cli 的 JSON/VAD 输出（FFmpeg whisper 滤镜后端已支持这些参数）。
- 高级参数页：插帧、动态模糊、胶片颗粒、完整色彩管理（zscale/tonemap）、章节/附件/封面、VapourSynth 帧服务器等；当前可用自定义滤镜、额外 FFmpeg 参数或远程原始命令覆盖。
- 跨设备远程调用（为保证安全仅绑定本机回环地址）。

## 🙏 致谢

- **Lake1059 与 FFmpegFreeUI 全体贡献者**：感谢开源 3FUI 与完整的编码器知识库、预设体系、工作流设计。源项目：<https://github.com/Lake1059/FFmpegFreeUI>（MIT）。本仓库只包含 macOS 原生重写版代码，不包含上游 Windows 工程与源码；Windows 版说明请见上游仓库。
- **FFmpeg 与所有贡献者**，以及 x264、x265、SVT-AV1、libaom、libvpx、Opus、LAME、libass、dav1d、libvmaf、OpenSSL、xz 等开源媒体组件。
- **whisper.cpp 作者 Georgi Gerganov 与贡献者**、OpenAI Whisper 模型（模型文件不随应用分发）。
- **Homebrew** 提供 macOS FFmpeg 打包与开发构建生态。
- **Apple** 的 Swift、SwiftUI、AppKit、Network、IOKit、VideoToolbox、AudioToolbox 等框架。

## 📄 许可与第三方组件

- 应用自身代码与上游 FFmpegFreeUI 代码：**MIT**（见仓库 `LICENSE.txt`）。
- 本项目不包含、不链接 LakeUI（GPL-3.0-only）。
- 安装包内置的 FFmpeg 9.1 为 **GPL 构建**（`--enable-gpl`，含 x264/x265 等）。许可文本与第三方声明位于 `FFmpegFreeUI.app/Contents/Resources/FFmpegLicenses/` 和 `THIRD-PARTY-NOTICES.txt`。
- 对应 FFmpeg 9.1 源码：<https://ffmpeg.org/releases/ffmpeg-9.1.tar.xz>；Homebrew 依赖源码：<https://github.com/Homebrew/homebrew-core>；固定源码构建脚本：`macOS/Scripts/build-ffmpeg.sh`。
- 应用不收集遥测，不联网；设置、预设、队列与日志只写入当前用户的 `~/Library/Application Support/FFmpegFreeUI` 与 `~/Library/Logs/FFmpegFreeUI`。

## 🔗 相关链接

- **macOS 版本仓库**：<https://github.com/cxy1818/FFmpegFreeUI-macOS>
- **macOS 版详细文档**：<https://github.com/cxy1818/FFmpegFreeUI-macOS/blob/main/macOS/README.md>
- **问题反馈（macOS 版）**：<https://github.com/cxy1818/FFmpegFreeUI-macOS/issues>
- **上游源项目**：<https://github.com/Lake1059/FFmpegFreeUI> ｜ <https://ffmpegfreeui.top>
- **对应上游版本**：3FUI 6.6.12 <https://github.com/Lake1059/FFmpegFreeUI/releases/tag/6.6.12>
