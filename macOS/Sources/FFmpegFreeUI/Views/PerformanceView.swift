import SwiftUI
import Observation
import FFmpegFreeUICore

@MainActor
@Observable
final class PerformanceViewModel {
    private(set) var snapshot: SystemSnapshot?
    private(set) var isSampling = false
    private(set) var lastError: String?
    private(set) var cpuHistory: [Double] = []
    private(set) var memoryHistory: [Double] = []
    private(set) var gpuHistory: [Double] = []

    @ObservationIgnored private let sampler = SystemSampler()
    @ObservationIgnored private var loopTask: Task<Void, Never>?

    func start() {
        guard loopTask == nil else { return }
        isSampling = true
        loopTask = Task { @MainActor [weak self] in
            await self?.runLoop()
        }
    }

    func stop() {
        loopTask?.cancel()
        loopTask = nil
        isSampling = false
    }

    func toggle() {
        if isSampling { stop() } else { start() }
    }

    private func runLoop() async {
        _ = sampler.sample() // prime CPU tick deltas
        do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
        while !Task.isCancelled {
            let sample = sampler.sample()
            apply(sample)
            do { try await Task.sleep(for: .seconds(1)) } catch { break }
        }
    }

    private func apply(_ sample: SystemSnapshot) {
        snapshot = sample
        lastError = nil
        cpuHistory.append(sample.cpu.totalUsage)
        memoryHistory.append(sample.memory.usageFraction)
        gpuHistory.append((sample.primaryGPU?.deviceUtilization ?? 0) / 100.0)
        let cap = 90
        if cpuHistory.count > cap { cpuHistory.removeFirst(cpuHistory.count - cap) }
        if memoryHistory.count > cap { memoryHistory.removeFirst(memoryHistory.count - cap) }
        if gpuHistory.count > cap { gpuHistory.removeFirst(gpuHistory.count - cap) }
    }
}

struct PerformanceView: View {
    @Bindable var model: AppModel
    @State private var viewModel = PerformanceViewModel()

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(
                title: "性能监控",
                subtitle: "使用 macOS 公共 API 原生采样 CPU、内存与 Apple GPU；无需安装驱动、内核扩展或提权",
                systemImage: "gauge.with.dots.needle.67percent"
            ) {
                HStack(spacing: 8) {
                    if let snapshot = viewModel.snapshot {
                        Text("更新于 " + snapshot.timestamp.formatted(date: .omitted, time: .standard))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        viewModel.toggle()
                    } label: {
                        Label(viewModel.isSampling ? "暂停采样" : "继续采样", systemImage: viewModel.isSampling ? "pause.fill" : "play.fill")
                    }
                }
            }
            .padding(.horizontal, AppTheme.pagePadding)
            .padding(.top, 20)
            .padding(.bottom, 12)

            ScrollView {
                if let snapshot = viewModel.snapshot {
                    VStack(alignment: .leading, spacing: 14) {
                        overviewGrid(snapshot)
                        perCoreCard(snapshot)
                        activeTasksCard
                        sourceNote
                    }
                    .padding(.horizontal, AppTheme.pagePadding)
                    .padding(.bottom, AppTheme.pagePadding)
                } else {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("正在进行首次采样…")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 360)
                }
            }
        }
        .onAppear { viewModel.start() }
        .onDisappear { viewModel.stop() }
    }

    // MARK: - Overview cards

    private func overviewGrid(_ snapshot: SystemSnapshot) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(minimum: 280), spacing: 14), GridItem(.flexible(minimum: 280), spacing: 14)], alignment: .leading, spacing: 14) {
            cpuCard(snapshot)
            memoryCard(snapshot)
            gpuCard(snapshot)
            systemCard(snapshot)
        }
    }

    private func cpuCard(_ snapshot: SystemSnapshot) -> some View {
        PerfCard(title: "CPU", subtitle: snapshot.cpuModel, icon: "cpu", accent: AppTheme.brand) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(String(format: "%.1f", snapshot.cpu.totalUsage * 100))
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.brand)
                    Text("%")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(snapshot.coreCount) 核心")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                SparklineView(values: viewModel.cpuHistory, color: AppTheme.brand, height: 62, yMax: 1.0)
                HStack(spacing: 8) {
                    legendValue("用户", ChartFormat.percent(snapshot.cpu.userUsage), color: AppTheme.brand)
                    legendValue("系统", ChartFormat.percent(snapshot.cpu.systemUsage), color: .orange)
                    legendValue("空闲", ChartFormat.percent(max(0, 1 - snapshot.cpu.userUsage - snapshot.cpu.systemUsage - snapshot.cpu.niceUsage)), color: .secondary)
                }
            }
        }
    }

    private func memoryCard(_ snapshot: SystemSnapshot) -> some View {
        let memory = snapshot.memory
        return PerfCard(title: "内存", subtitle: "物理内存 \(ChartFormat.bytes(Int64(memory.totalBytes)))", icon: "memorychip", accent: .blue) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(String(format: "%.1f", memory.usageFraction * 100))
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.blue)
                    Text("%")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("已用 \(ChartFormat.bytes(Int64(memory.usedBytes)))")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                SparklineView(values: viewModel.memoryHistory, color: .blue, height: 62, yMax: 1.0)
                HStack(spacing: 8) {
                    legendValue("可用", ChartFormat.bytes(Int64(memory.availableBytes)), color: .blue)
                    legendValue("缓存", ChartFormat.bytes(Int64(memory.cachedBytes)), color: .secondary)
                    legendValue("交换", "\(ChartFormat.bytes(Int64(memory.swapUsedBytes))) / \(ChartFormat.bytes(Int64(memory.swapTotalBytes)))", color: .purple)
                }
                Text("已用 ≈ 活跃 + 联动 + 压缩；交换分区使用量来自 vm.swapusage。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
            }
        }
    }

    private func gpuCard(_ snapshot: SystemSnapshot) -> some View {
        let gpu = snapshot.primaryGPU
        let utilization = gpu?.deviceUtilization
        return PerfCard(title: "GPU", subtitle: gpu?.name ?? "未发现 IOAccelerator 设备", icon: "cpu.fill", accent: .orange) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(utilization.map { String(format: "%.0f", $0) } ?? "--")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.orange)
                    Text("% 设备利用率")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if gpu == nil {
                        Text("无 GPU 性能统计")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }
                SparklineView(values: viewModel.gpuHistory, color: .orange, height: 62, yMax: 1.0)
                HStack(spacing: 8) {
                    legendValue("渲染器", gpu?.rendererUtilization.map { String(format: "%.0f%%", $0) } ?? "--", color: .orange)
                    legendValue("分块器", gpu?.tilerUtilization.map { String(format: "%.0f%%", $0) } ?? "--", color: .secondary)
                    legendValue("使用内存", gpu?.inUseMemoryBytes.map { ChartFormat.bytes($0) } ?? "--", color: .red)
                }
                Text("GPU 利用率来自 IOAccelerator 的 Device Utilization %；视频编码器/解码器引擎占用没有独立公开字段，硬件编码时以整体设备利用率为参考。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func systemCard(_ snapshot: SystemSnapshot) -> some View {
        PerfCard(title: "系统", subtitle: snapshot.hardwareModel, icon: "desktopcomputer", accent: .purple) {
            VStack(alignment: .leading, spacing: 9) {
                InfoRow(label: "芯片", value: snapshot.cpuModel)
                InfoRow(label: "核心数", value: "\(snapshot.coreCount) 逻辑核心")
                InfoRow(label: "物理内存", value: ChartFormat.bytes(Int64(snapshot.physicalMemoryBytes)))
                InfoRow(label: "负载均值", value: snapshot.loadAverage.map { String(format: "%.2f", $0) }.joined(separator: "  /  "))
                InfoRow(label: "已运行", value: Timecode.compact(snapshot.uptime))
                DividerLine()
                HStack(spacing: 8) {
                    Image(systemName: viewModel.isSampling ? "dot.radiowaves.left.and.right" : "pause.circle")
                        .foregroundStyle(viewModel.isSampling ? AppTheme.brand : .secondary)
                    Text(viewModel.isSampling ? "每秒采样一次，保留最近 90 秒曲线" : "采样已暂停，显示最后一次快照")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
        }
    }

    private func legendValue(_ title: String, _ value: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Per-core

    private func perCoreCard(_ snapshot: SystemSnapshot) -> some View {
        Card("每核心 CPU 使用率", systemImage: "square.grid.3x3.fill", subtitle: "来自 host_processor_info 的累计 tick 差值；核心编号从 0 开始") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 10)], alignment: .leading, spacing: 10) {
                ForEach(Array(snapshot.cpu.perCore.enumerated()), id: \.offset) { index, usage in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text("核心 \(index)")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "%.0f%%", usage * 100))
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(coreColor(usage))
                        }
                        ProgressView(value: min(max(usage, 0), 1))
                            .progressViewStyle(.linear)
                            .tint(coreColor(usage))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.03)))
                }
            }
        }
    }

    private func coreColor(_ usage: Double) -> Color {
        if usage >= 0.85 { return AppTheme.danger }
        if usage >= 0.6 { return AppTheme.warning }
        return AppTheme.brand
    }

    // MARK: - Active tasks

    private var activeTasksCard: some View {
        let active = model.queue.tasks.filter { $0.status.isActive || $0.status == .queued }
        return Card("编码队列活动", systemImage: "bolt.horizontal.circle", subtitle: "正在运行或等待中的任务；更详细的进度、日志与控制请前往“编码队列”") {
            if active.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "moon.zzz")
                        .foregroundStyle(.secondary)
                    Text("当前没有正在运行或等待的编码任务。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.vertical, 4)
            } else {
                VStack(spacing: 8) {
                    ForEach(active) { task in
                        HStack(spacing: 10) {
                            Image(systemName: task.status == .running ? "bolt.fill" : (task.status == .paused ? "pause.circle.fill" : "clock"))
                                .foregroundStyle(task.status == .running ? AppTheme.brand : (task.status == .paused ? AppTheme.warning : .secondary))
                                .frame(width: 18)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(task.name)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Text("\(task.status.displayName) · \(task.presetName)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if task.status.isActive {
                                Text("\(task.speedText) · 剩余 \(task.etaText)")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Text(String(format: "%.0f%%", task.progress.fraction * 100))
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(AppTheme.brand)
                                    .frame(width: 44, alignment: .trailing)
                            }
                        }
                        .cardSurface()
                    }
                    HStack {
                        Spacer()
                        Button {
                            model.sidebarSelection = .queue
                        } label: {
                            Label("打开编码队列", systemImage: "list.bullet.rectangle")
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    private var sourceNote: some View {
        Text("数据来源：host_processor_info（CPU 每核心 tick）、host_statistics64（虚拟内存统计）、vm.swapusage、getloadavg、IOKit IOAccelerator 的 PerformanceStatistics。Windows 版的 LibreHardwareMonitor 传感器（温度、风扇、功耗、独立显卡引擎）在 Apple Silicon 上没有等价公共接口，未移植；本页不安装任何特权辅助程序。")
            .font(.system(size: 11))
            .foregroundStyle(.tertiary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
    }
}

private struct PerfCard<Content: View>: View {
    let title: String
    let subtitle: String
    let icon: String
    let accent: Color
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(accent.opacity(0.14))
                        .frame(width: 30, height: 30)
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(accent)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .semibold))
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
            }
            content()
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: AppTheme.cornerRadius, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.72))
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppTheme.cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        )
    }
}
