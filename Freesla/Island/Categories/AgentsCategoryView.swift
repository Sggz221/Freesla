//
//  AgentsCategoryView.swift
//  Freesla
//
//  Categoría Agentes, con pestañas:
//  - Sesiones: todas las sesiones recientes de todos los agentes, con su estado.
//  - Una por agente instalado: su uso. La de Claude Code añade tokens de la sesión, tok/s y gráfico diario
//    (salen de sus logs); la de Codex, solo las ventanas de 5 h y semanal.
//

import Charts
import SwiftUI

/// Pestaña elegida en la categoría Agentes. Un `case` con dato asociado: `.agent(.codex)`.
enum AgentsTab: Hashable {
    case sessions
    case agent(AgentKind)
}

struct AgentsCategoryView: View {
    @Environment(IslandModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let agents = model.visibleAgents
        VStack(alignment: .leading, spacing: 8) {
            SubTabPicker(selection: $model.agentsTab, tabs:
                [SubTab(value: AgentsTab.sessions, title: "Sesiones", systemImage: "list.bullet")]
                + agents.map { SubTab(value: AgentsTab.agent($0), title: $0.displayName, systemImage: "gauge.with.dots.needle.33percent") })

            switch model.agentsTab {
            case .agent(.claude): ClaudeUsageDetail()
            case .agent(let kind) where agents.contains(kind): AgentUsageSummary(provider: model.provider(kind))
            default: SessionsList() // las sesiones, o un agente que ya no está instalado
            }
        }
    }
}

// MARK: - Sesiones

struct SessionsList: View {
    @Environment(IslandModel.self) private var model

    var body: some View {
        let sessions = model.agent.sessions
        Group {
            if sessions.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "moon.zzz").font(.title2)
                    Text("No hay sesiones recientes").font(.system(size: 12, weight: .semibold))
                    Text("Aparecen aquí al escribir a un agente conectado en Ajustes → Agentes de código.")
                        .font(.system(size: 10))
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(sessions) { SessionRow(session: $0) }
                    }
                }
                .scrollIndicators(.never)
            }
        }
        .onAppear { model.agent.prune() } // quita las que caducaron mientras la isla estaba cerrada
    }
}

private struct SessionRow: View {
    let session: AgentSession

    var body: some View {
        HStack(spacing: 10) {
            AgentLogoImage(kind: session.kind).frame(width: 16, height: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(session.project ?? "Sesión").font(.system(size: 12, weight: .semibold))
                Text(session.kind.displayName).font(.system(size: 10)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            status
                .font(.system(size: 11, weight: .semibold))
        }
        .lineLimit(1)
        .padding(.horizontal, 10)
        .frame(height: 38)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private var status: some View {
        switch session.activity {
        case .needsInput:
            Label("Necesita tu atención", systemImage: "exclamationmark.circle.fill").foregroundStyle(.orange)
        case .working:
            Label("Trabajando", systemImage: "circle.dotted").foregroundStyle(session.kind.color)
                .symbolEffect(.rotate, options: .repeating)
        case .idle:
            // `TimelineView` actualiza el "hace X min" cada minuto sin que cambie nada en el modelo.
            TimelineView(.everyMinute) { _ in
                Text("Terminó \((session.finishedAt ?? session.updatedAt), format: .relative(presentation: .named))")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Uso por agente

/// Uso de un agente cualquiera: las dos ventanas que todos comparten.
private struct AgentUsageSummary: View {
    let provider: any AgentProvider

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                PercentTile(title: "Ventana 5 h", window: provider.fiveHour)
                PercentTile(title: "Semana", window: provider.sevenDay)
            }
            .frame(height: 74)
            Text(provider.usageProblem ?? note)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
    }

    private var note: String {
        switch provider.kind {
        case .codex: "Codex apunta su uso en sus archivos de sesión cada vez que lo usas: se actualiza al terminar cada tarea."
        case .claude: ""
        }
    }
}

/// Claude Code: ventanas de uso más lo que sacamos de sus logs (sesión actual, tok/s y gráfico diario).
private struct ClaudeUsageDetail: View {
    @Environment(IslandModel.self) private var model

    var body: some View {
        let snapshot = model.claude.stats.snapshot
        let session = snapshot.session

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                PercentTile(title: "Ventana 5 h", window: model.claude.fiveHour)
                PercentTile(title: "Semana", window: model.claude.sevenDay)
                StatTile(
                    title: "Esta sesión",
                    value: session.map { Fmt.tokens($0.total) } ?? "—",
                    detail: session.map { "\($0.project) · salida \(Fmt.tokens($0.output))" } ?? "Sin sesiones"
                )
                StatTile(
                    title: "Salida",
                    value: session?.lastResponseRate.map { "\(Int($0.rounded())) tok/s" } ?? "—",
                    detail: session?.averageRate.map { "media \(Int($0.rounded())) tok/s" } ?? "última respuesta"
                )
            }
            .frame(height: 74)

            HStack(alignment: .top, spacing: 14) {
                Chart(snapshot.days) { day in
                    BarMark(
                        x: .value("Día", day.day, unit: .day),
                        y: .value("Tokens", day.tokens)
                    )
                    .foregroundStyle(Calendar.current.isDateInToday(day.day) ? Color.agent : Color.agent.opacity(0.5))
                    .cornerRadius(3)
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day)) { _ in
                        AxisValueLabel(format: .dateTime.weekday(.abbreviated))
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                        AxisGridLine().foregroundStyle(.white.opacity(0.1))
                        AxisValueLabel { Text(Fmt.tokens(value.as(Int.self) ?? 0)) }
                    }
                }
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 8) {
                    Metric(title: "Hoy", value: Fmt.tokens(snapshot.today?.tokens ?? 0), detail: "salida \(Fmt.tokens(snapshot.today?.output ?? 0))")
                    Metric(title: "7 días", value: Fmt.tokens(snapshot.weekTokens), detail: nil)
                    if let session {
                        Metric(title: "Sesión", value: session.started.formatted(date: .omitted, time: .shortened),
                               detail: "caché \(Fmt.tokens(session.cacheRead + session.cacheCreation))")
                    }
                }
                .frame(width: 120, alignment: .leading)
            }
            .frame(maxHeight: .infinity)
        }
    }
}

private struct PercentTile: View {
    let title: String
    let window: UsageWindow?

    var body: some View {
        let fraction = min(max((window?.utilization ?? 0) / 100, 0), 1)
        Tile {
            HStack(spacing: 8) {
                ZStack {
                    Circle().stroke(.white.opacity(0.15), lineWidth: 4)
                    Circle().trim(from: 0, to: fraction)
                        .stroke(Color.usage(fraction), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text(window.map { "\(Int($0.utilization.rounded()))" } ?? "–")
                        .font(.system(size: 11, weight: .bold))
                        .monospacedDigit()
                }
                .frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 10)).foregroundStyle(.secondary)
                    Text("\(Int((window?.utilization ?? 0).rounded())) %").font(.system(size: 13, weight: .semibold))
                    Text(Fmt.remaining(until: window?.resetsAt)).font(.system(size: 9)).foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct StatTile: View {
    let title: String
    let value: String
    let detail: String

    var body: some View {
        Tile {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 10)).foregroundStyle(.secondary)
                Text(value).font(.system(size: 15, weight: .semibold)).monospacedDigit()
                Text(detail).font(.system(size: 9)).foregroundStyle(.secondary)
            }
        }
    }
}

private struct Metric: View {
    let title: String
    let value: String
    let detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.system(size: 9)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 13, weight: .semibold)).monospacedDigit()
            if let detail { Text(detail).font(.system(size: 9)).foregroundStyle(.secondary) }
        }
        .lineLimit(1)
    }
}

/// Contenedor común de las tarjetas. `@ViewBuilder` permite pasarle vistas entre llaves.
private struct Tile<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .lineLimit(1)
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
    }
}
