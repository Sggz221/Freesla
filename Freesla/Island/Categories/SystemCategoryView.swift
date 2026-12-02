//
//  SystemCategoryView.swift
//  Freesla
//
//  Categoría Sistema: datos del Mac y gráficas en tiempo real de CPU, GPU, memoria y red.
//  Las gráficas son de líneas rectas (sin suavizar) con un degradado que baja desde la línea.
//

import Charts
import SwiftUI

struct SystemCategoryView: View {
    @Environment(IslandModel.self) private var model

    var body: some View {
        let monitor = model.system
        let info = monitor.info

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(info.chip).fontWeight(.semibold)
                Text("·")
                Text("\(info.cores) núcleos")
                Text("·")
                Text(Fmt.bytes(info.totalMemory))
                Text("·")
                Text(info.osVersion)
                Spacer(minLength: 0)
                UptimeText()
            }
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
            .lineLimit(1)

            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    MetricTile(title: "CPU", value: percent(monitor.cpu), color: .cpu) {
                        LiveChart(series: [.init(samples: monitor.cpu, color: .cpu)], end: monitor.lastSampleDate, maxY: 100)
                    }
                    MetricTile(title: "GPU", value: monitor.hasGPU ? percent(monitor.gpu) : "n/d", color: .gpu) {
                        LiveChart(series: [.init(samples: monitor.gpu, color: .gpu)], end: monitor.lastSampleDate, maxY: 100)
                    }
                }
                GridRow {
                    MetricTile(title: String(localized: "Memoria"),
                               value: "\(Fmt.bytes(monitor.memoryUsed)) · \(percent(monitor.memory))",
                               color: .memory) {
                        LiveChart(series: [.init(samples: monitor.memory, color: .memory)], end: monitor.lastSampleDate, maxY: 100)
                    }
                    MetricTile(title: String(localized: "Red"),
                               value: "↓ \(rate(monitor.networkIn))  ↑ \(rate(monitor.networkOut))",
                               color: .networkIn) {
                        LiveChart(series: [.init(samples: monitor.networkIn, color: .networkIn),
                                           .init(samples: monitor.networkOut, color: .networkOut)],
                                  end: monitor.lastSampleDate, maxY: nil)
                    }
                }
            }
        }
    }

    private func percent(_ samples: [MetricSample]) -> String {
        samples.last.map { "\(Int($0.value.rounded())) %" } ?? "—"
    }

    private func rate(_ samples: [MetricSample]) -> String {
        samples.last.map { "\(Fmt.bytes(UInt64($0.value)))/s" } ?? "—"
    }
}

/// Tiempo encendido; se actualiza cada minuto.
private struct UptimeText: View {
    var body: some View {
        TimelineView(.everyMinute) { _ in
            Text("encendido \(Fmt.duration(ProcessInfo.processInfo.systemUptime))")
        }
    }
}

/// Tarjeta con título, valor actual y la gráfica debajo.
private struct MetricTile<Chart: View>: View {
    let title: String
    let value: String
    let color: Color
    @ViewBuilder let chart: Chart

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).foregroundStyle(color)
                Spacer(minLength: 4)
                Text(value).monospacedDigit()
            }
            .font(.system(size: 10, weight: .semibold))
            .lineLimit(1)
            chart
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
    }
}

/// Gráfica de líneas en tiempo real. El eje X es tiempo: muestra los últimos `window` segundos hasta
/// `end`, así que la línea entra por la derecha y se desplaza hacia la izquierda. Si las muestras
/// llegan con distinto intervalo (5 s con la isla cerrada, 1 s abierta), cada una cae en su sitio.
struct LiveChart: View {
    struct Series: Identifiable {
        let samples: [MetricSample]
        let color: Color
        var id: Color { color }
    }

    let series: [Series]
    let end: Date
    /// Tope del eje Y (100 para porcentajes); nil = se ajusta al valor máximo visible (p. ej. la red).
    let maxY: Double?

    var body: some View {
        let start = end.addingTimeInterval(-SystemMonitorService.window)
        // Para la escala automática, solo cuentan los puntos visibles.
        let visible = series.flatMap(\.samples).filter { $0.date >= start }.map(\.value)
        let top = maxY ?? max(visible.max() ?? 0, 1024) * 1.15

        Chart {
            ForEach(series) { line in
                ForEach(line.samples) { sample in
                    // Relleno: degradado desde el color de la línea hasta transparente en la base.
                    // `series:` separa las áreas de cada línea, y `stacking: .unstacked` evita que se apilen.
                    AreaMark(
                        x: .value("Hora", sample.date),
                        yStart: .value("Base", 0),
                        yEnd: .value("Valor", sample.value),
                        series: .value("Serie", line.color.description)
                    )
                    .interpolationMethod(.linear)
                    .foregroundStyle(LinearGradient(colors: [line.color.opacity(0.45), line.color.opacity(0)],
                                                    startPoint: .top, endPoint: .bottom))

                    LineMark(
                        x: .value("Hora", sample.date),
                        y: .value("Valor", sample.value),
                        series: .value("Serie", line.color.description)
                    )
                    .interpolationMethod(.linear)
                    .foregroundStyle(line.color)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                }
            }
        }
        .chartXScale(domain: end.addingTimeInterval(-SystemMonitorService.window)...end)
        .chartYScale(domain: 0...top)
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(values: [0, top / 2, top]) { _ in
                AxisGridLine().foregroundStyle(.white.opacity(0.08))
            }
        }
        .chartPlotStyle { $0.clipped() } // que la línea no se salga por la izquierda al desplazarse
        .animation(.linear(duration: 0.3), value: end)
    }
}

extension Color {
    static let cpu = Color(red: 0.36, green: 0.68, blue: 1.0)
    static let gpu = Color(red: 0.70, green: 0.48, blue: 1.0)
    static let memory = Color(red: 1.0, green: 0.72, blue: 0.30)
    static let networkIn = Color(red: 0.30, green: 0.85, blue: 0.75)
    static let networkOut = Color(red: 1.0, green: 0.45, blue: 0.62)
}
