import SwiftUI
import FFmpegFreeUICore

enum ChartFormat {
    static func bitrate(kbps: Double) -> String {
        if kbps >= 1000 {
            return String(format: "%.1f Mbps", kbps / 1000)
        }
        return String(format: "%.0f kbps", kbps)
    }

    static func axisBitrate(kbps: Double) -> String {
        if kbps >= 1000 {
            let mbps = kbps / 1000
            return mbps == mbps.rounded() ? String(format: "%.0fM", mbps) : String(format: "%.1fM", mbps)
        }
        return String(format: "%.0fk", kbps)
    }

    static func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }

    static func percent(_ fraction: Double) -> String {
        String(format: "%.1f%%", fraction * 100)
    }

    static func metricValue(_ value: Double, metric: QualityMetric) -> String {
        if value.isInfinite { return "∞" }
        switch metric {
        case .psnr:
            return String(format: "%.2f dB", value)
        case .ssim:
            return String(format: "%.4f", value)
        case .vmaf:
            return String(format: "%.2f", value)
        }
    }
}

struct BitrateSeries: Identifiable {
    let id: String
    let name: String
    let color: Color
    let analysis: BitrateAnalysis
}

/// Multi-series bitrate chart with axes, grid and adaptive downsampling.
struct BitrateChartView: View {
    let series: [BitrateSeries]
    var height: CGFloat = 300

    var body: some View {
        Canvas { context, size in
            let left: CGFloat = 58
            let right: CGFloat = 14
            let top: CGFloat = 12
            let bottom: CGFloat = 30
            let plotWidth = max(size.width - left - right, 1)
            let plotHeight = max(size.height - top - bottom, 1)

            let maxTime = max(series.flatMap { $0.analysis.points.map { $0.endTime } }.max() ?? 1, 0.001)
            let rawMaxKbps = series.flatMap { $0.analysis.points.map(\.kbps) }.max() ?? 1
            let yMax = niceUpperBound(max(rawMaxKbps, 1))

            let gridColor = GraphicsContext.Shading.color(Color.primary.opacity(0.09))
            let labelColor = Color.secondary

            // Horizontal grid + Y labels
            for step in 0...4 {
                let fraction = Double(step) / 4.0
                let y = top + plotHeight - CGFloat(fraction) * plotHeight
                var line = Path()
                line.move(to: CGPoint(x: left, y: y))
                line.addLine(to: CGPoint(x: left + plotWidth, y: y))
                context.stroke(line, with: gridColor, lineWidth: 1)
                let label = Text(ChartFormat.axisBitrate(kbps: yMax * fraction))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundColor(labelColor)
                context.draw(label, at: CGPoint(x: left - 6, y: y), anchor: .trailing)
            }

            // Vertical grid + X labels
            for step in 0...4 {
                let fraction = Double(step) / 4.0
                let x = left + CGFloat(fraction) * plotWidth
                var line = Path()
                line.move(to: CGPoint(x: x, y: top))
                line.addLine(to: CGPoint(x: x, y: top + plotHeight))
                context.stroke(line, with: gridColor, lineWidth: 1)
                let label = Text(Timecode.compact(maxTime * fraction))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundColor(labelColor)
                context.draw(label, at: CGPoint(x: x, y: top + plotHeight + 6), anchor: .top)
            }

            // Series lines
            for item in series {
                let points = item.analysis.points
                guard !points.isEmpty else { continue }
                let strideCount = max(1, Int(ceil(Double(points.count) / 2400.0)))
                var path = Path()
                var started = false
                var index = 0
                while index < points.count {
                    let point = points[index]
                    let x = left + CGFloat(point.time / maxTime) * plotWidth
                    let y = top + plotHeight - CGFloat(min(point.kbps / yMax, 1)) * plotHeight
                    if started {
                        path.addLine(to: CGPoint(x: x, y: y))
                    } else {
                        path.move(to: CGPoint(x: x, y: y))
                        started = true
                    }
                    index += strideCount
                }
                if let last = points.last {
                    let x = left + CGFloat(last.endTime / maxTime) * plotWidth
                    let y = top + plotHeight - CGFloat(min(last.kbps / yMax, 1)) * plotHeight
                    path.addLine(to: CGPoint(x: x, y: y))
                }
                context.stroke(path, with: .color(item.color), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(height: height)
        .drawingGroup(opaque: false)
    }

    private func niceUpperBound(_ value: Double) -> Double {
        guard value > 0 else { return 1 }
        let exponent = floor(log10(value))
        let base = pow(10, exponent)
        let fraction = value / base
        let niceFraction: Double
        if fraction <= 1 { niceFraction = 1 }
        else if fraction <= 2 { niceFraction = 2 }
        else if fraction <= 5 { niceFraction = 5 }
        else { niceFraction = 10 }
        return niceFraction * base
    }
}

/// Small rolling sparkline used by the performance dashboard.
struct SparklineView: View {
    let values: [Double]
    var color: Color = AppTheme.brand
    var height: CGFloat = 58
    var yMax: Double = 1.0
    var yMin: Double = 0

    var body: some View {
        Canvas { context, size in
            let plotHeight = max(size.height - 6, 1)
            let width = max(size.width, 1)
            let gridColor = GraphicsContext.Shading.color(Color.primary.opacity(0.07))
            for step in 0...2 {
                let y = 3 + plotHeight * CGFloat(step) / 2.0
                var line = Path()
                line.move(to: CGPoint(x: 0, y: y))
                line.addLine(to: CGPoint(x: width, y: y))
                context.stroke(line, with: gridColor, lineWidth: 0.8)
            }
            guard values.count >= 2 else { return }
            let span = max(yMax - yMin, 0.0001)
            var path = Path()
            var fill = Path()
            let denominator = Double(values.count - 1)
            for (index, value) in values.enumerated() {
                let x = width * CGFloat(Double(index) / denominator)
                let clamped = min(max((value - yMin) / span, 0), 1)
                let y = 3 + plotHeight - CGFloat(clamped) * plotHeight
                if index == 0 {
                    path.move(to: CGPoint(x: x, y: y))
                    fill.move(to: CGPoint(x: x, y: 3 + plotHeight))
                    fill.addLine(to: CGPoint(x: x, y: y))
                } else {
                    path.addLine(to: CGPoint(x: x, y: y))
                    fill.addLine(to: CGPoint(x: x, y: y))
                }
            }
            fill.addLine(to: CGPoint(x: width, y: 3 + plotHeight))
            fill.closeSubpath()
            context.fill(fill, with: .color(color.opacity(0.13)))
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
            if let last = values.last {
                let clamped = min(max((last - yMin) / span, 0), 1)
                let y = 3 + plotHeight - CGFloat(clamped) * plotHeight
                let dot = Path(ellipseIn: CGRect(x: width - 4.5, y: y - 3.5, width: 7, height: 7))
                context.fill(dot, with: .color(color))
            }
        }
        .frame(height: height)
        .drawingGroup(opaque: false)
    }
}

/// Per-frame quality metric chart. Y range can be pinned (for example 0–100 for VMAF).
struct MetricLineChart: View {
    let values: [Double]
    var color: Color = AppTheme.brand
    var height: CGFloat = 150
    var pinnedMax: Double?
    var pinnedMin: Double?

    var body: some View {
        let finite = values.filter(\.isFinite)
        let minimum = pinnedMin ?? (finite.min() ?? 0)
        let maximum = pinnedMax ?? (finite.max() ?? 1)
        let span = max(maximum - minimum, 0.0001)

        return Canvas { context, size in
            let left: CGFloat = 46
            let right: CGFloat = 10
            let top: CGFloat = 10
            let bottom: CGFloat = 22
            let plotWidth = max(size.width - left - right, 1)
            let plotHeight = max(size.height - top - bottom, 1)

            let grid = GraphicsContext.Shading.color(Color.primary.opacity(0.08))
            for step in 0...4 {
                let fraction = Double(step) / 4.0
                let y = top + plotHeight - CGFloat(fraction) * plotHeight
                var line = Path()
                line.move(to: CGPoint(x: left, y: y))
                line.addLine(to: CGPoint(x: left + plotWidth, y: y))
                context.stroke(line, with: grid, lineWidth: 1)
                let value = minimum + span * fraction
                let label = Text(String(format: span >= 20 ? "%.0f" : "%.3f", value))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundColor(.secondary)
                context.draw(label, at: CGPoint(x: left - 5, y: y), anchor: .trailing)
            }
            guard !values.isEmpty else { return }

            let strideCount = max(1, Int(ceil(Double(values.count) / 3000.0)))
            var path = Path()
            var started = false
            var index = 0
            let denominator = Double(max(values.count - 1, 1024))
            while index < values.count {
                let value = values[index]
                if value.isFinite {
                    let x = left + CGFloat(Double(index) / denominator) * plotWidth
                    let clamped = min(max((value - minimum) / span, 0), 1)
                    let y = top + plotHeight - CGFloat(clamped) * plotHeight
                    if started { path.addLine(to: CGPoint(x: x, y: y)) }
                    else { path.move(to: CGPoint(x: x, y: y)); started = true }
                }
                index += strideCount
            }
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            let xLabel = Text("帧 1 – \(values.count)")
                .font(.system(size: 9, design: .monospaced))
                .foregroundColor(.secondary)
            context.draw(xLabel, at: CGPoint(x: left, y: top + plotHeight + 5), anchor: .topLeading)
        }
        .frame(height: height)
        .drawingGroup(opaque: false)
    }
}
