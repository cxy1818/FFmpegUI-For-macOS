import SwiftUI
import FFmpegFreeUICore

struct CommandPreviewView: View {
    @Bindable var model: AppModel

    var body: some View {
        let preview = model.commandPreview
        VStack(alignment: .leading, spacing: 0) {
            header(preview: preview)
            DividerLine()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !model.ffmpegReady {
                        ffmpegWarning
                    }

                    targetCard(preview: preview)

                    if let error = preview.errorText {
                        errorCard(error)
                    }

                    if !preview.issues.isEmpty {
                        issuesCard(preview.issues)
                    }

                    if let built = preview.built {
                        ForEach(Array(built.steps.enumerated()), id: \.element.id) { index, step in
                            stepCard(step: step, index: index, total: built.steps.count)
                        }
                    }

                    Text("命令以 argv 数组直接传给 FFmpeg，不经过 shell；上方显示文本中的单引号只是为了可读和复制。")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 8)
                }
                .padding(14)
            }
        }
        .background(.regularMaterial)
    }

    private func header(preview: CommandPreviewState) -> some View {
        HStack(spacing: 9) {
            Image(systemName: "terminal.fill")
                .foregroundStyle(AppTheme.brand)
                .font(.system(size: 13, weight: .semibold))
            VStack(alignment: .leading, spacing: 1) {
                Text("命令预览")
                    .font(.system(size: 13, weight: .semibold))
                Text(preview.isPlaceholderInput ? "尚无输入文件，使用示例路径" : "基于第一个准备文件实时生成")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button {
                if let built = preview.built {
                    model.copyToPasteboard("ffmpeg " + built.steps.enumerated().map { index, step in
                        let command = ArgumentTokenizer.shellDisplay(step.arguments)
                        return stepsPrefix(index: index, total: built.steps.count) + command
                    }.joined(separator: "\n\n"))
                }
            } label: {
                Label("复制", systemImage: "doc.on.doc")
                    .labelStyle(.titleAndIcon)
                    .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(preview.built == nil)
            .help("复制完整命令（多遍编码会复制多行）")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private var ffmpegWarning: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(AppTheme.warning)
            VStack(alignment: .leading, spacing: 3) {
                Text("尚未找到可用的 FFmpeg")
                    .font(.system(size: 12, weight: .semibold))
                Text("仍可预览参数，但无法读取媒体信息或执行编码。请先在设置里配置自定义路径，或使用内置 FFmpeg 的打包版。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.warning.opacity(0.10), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func targetCard(preview: CommandPreviewState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            InspectorLabel(title: "输入", value: preview.inputURL.path)
            InspectorLabel(title: "输出", value: preview.outputURL?.path ?? "—")
            HStack(spacing: 12) {
                InspectorLabel(title: "预设", value: model.preset.name)
                InspectorLabel(title: "视频", value: model.preset.video.codec.displayName)
            }
            HStack(spacing: 12) {
                InspectorLabel(title: "音频", value: model.preset.audio.codec.displayName)
                InspectorLabel(title: "容器", value: model.preset.output.format.displayName)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.65))
        )
    }

    private func errorCard(_ error: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.octagon.fill")
                .foregroundStyle(AppTheme.danger)
            VStack(alignment: .leading, spacing: 3) {
                Text("无法生成命令")
                    .font(.system(size: 12, weight: .semibold))
                Text(error)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.danger.opacity(0.09), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(AppTheme.danger.opacity(0.25), lineWidth: 1)
        )
    }

    private func issuesCard(_ issues: [PresetIssue]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "checklist")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("校验提示")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("\(issues.count)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            ForEach(issues) { issue in
                HStack(alignment: .top, spacing: 7) {
                    Image(systemName: issue.severity == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(issue.severity == .error ? AppTheme.danger : AppTheme.warning)
                        .padding(.top, 1)
                    Text(issue.message)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.primary.opacity(0.88))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55))
        )
    }

    private func stepCard(step: TaskStep, index: Int, total: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Text(stepBadge(index: index, total: total))
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(AppTheme.brand)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(AppTheme.brand.opacity(0.13), in: Capsule())
                Text(step.title)
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                if step.isNullOutput {
                    Badge(text: "仅分析", color: AppTheme.warning)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                Text(step.displayCommandLine())
                    .font(.system(size: 11.5, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(10)
            }
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor).opacity(0.86))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
            )
        }
    }

    private func stepBadge(index: Int, total: Int) -> String {
        total > 1 ? "PASS \(index + 1)/\(total)" : "RUN"
    }

    private func stepsPrefix(index: Int, total: Int) -> String {
        total > 1 ? "# pass \(index + 1)/\(total)\n" : ""
    }
}
