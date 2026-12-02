//
//  AgentUsage.swift
//  Freesla
//
//  Tipos comunes del uso de un agente de código, sea cual sea:
//  - `UsageWindow`: un límite de la suscripción (% usado de una ventana de tiempo). Cada plan tiene las suyas:
//    Claude Pro/Max tiene 5 h y semanal (y a veces semanales por modelo); Codex de pago, 5 h y semanal;
//    Codex gratuito, una sola de 30 días. Por eso son una lista con su nombre y duración, no dos campos fijos.
//  - `UsageSnapshot`: tokens por día y de la sesión actual, calculados de los logs locales del agente.
//    Cada proveedor convierte sus logs en `TokenResponse` (una respuesta del modelo) y `UsageSnapshot.make`
//    hace el resto igual para todos.
//

import Foundation

// MARK: - Ventanas de uso

nonisolated struct UsageWindow: Sendable, Equatable, Identifiable {
    /// Clave del agente ("five_hour", "primary"…), para identificarla entre refrescos.
    let id: String
    /// Nombre para mostrar: "5 h", String(localized: "Semana"), "30 días", "Semana · Opus"…
    let title: String
    /// Duración de la ventana, si se conoce. Sirve para ordenarlas: la más corta es la que se ve en la oreja.
    let minutes: Int?
    /// Porcentaje usado, de 0 a 100.
    var utilization: Double
    var resetsAt: Date?

    /// Nombre de una ventana a partir de su duración: 300 → "5 h", 10080 → String(localized: "Semana"), 43200 → "30 días".
    static func title(forMinutes minutes: Int) -> String {
        switch minutes {
        case 10_080: String(localized: "Semana")
        case ..<60: String(localized: "\(minutes) min")
        case ..<1440: minutes % 60 == 0 ? String(localized: "\(minutes / 60) h") : String(localized: "\(minutes / 60) h \(minutes % 60) min")
        default: minutes % 1440 == 0 ? String(localized: "\(minutes / 1440) días") : String(localized: "\(minutes / 60) h")
        }
    }

    /// De la más corta a la más larga; las de duración desconocida, al final.
    static func sorted(_ windows: [UsageWindow]) -> [UsageWindow] {
        windows.sorted { ($0.minutes ?? .max, $0.title) < ($1.minutes ?? .max, $1.title) }
    }
}

/// Nombre del plan para mostrar ("free" → String(localized: "Gratuito"), "max" → "Max"…).
nonisolated enum AgentPlan {
    static func displayName(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        switch raw.lowercased() {
        case "free": return String(localized: "Gratuito")
        case "go": return "Go"
        default: return raw.prefix(1).uppercased() + raw.dropFirst()
        }
    }
}

// MARK: - Tokens

nonisolated struct DayUsage: Sendable, Identifiable, Equatable {
    let day: Date
    var tokens = 0
    var output = 0
    var id: Date { day }
}

nonisolated struct SessionUsage: Sendable, Equatable {
    var project: String
    var started: Date
    var lastActivity: Date
    var input = 0
    var output = 0
    var cacheCreation = 0
    var cacheRead = 0
    /// tok/s de salida de la última respuesta.
    var lastResponseRate: Double?
    /// tok/s de salida medio de la sesión.
    var averageRate: Double?

    var total: Int { input + output + cacheCreation + cacheRead }
}

nonisolated struct UsageSnapshot: Sendable, Equatable {
    /// Últimos 7 días, del más antiguo a hoy.
    var days: [DayUsage] = []
    var session: SessionUsage?

    var today: DayUsage? { days.last }
    var weekTokens: Int { days.reduce(0) { $0 + $1.tokens } }
}

/// Una respuesta del modelo, tal como la sacamos de los logs de cualquier agente.
nonisolated struct TokenResponse: Sendable {
    var time: Date
    /// Cuándo empezó a generarse (el mensaje o el resultado de herramienta anterior), para calcular tok/s.
    var started: Date?
    var session: String
    var project: String
    /// Entrada sin caché.
    var input = 0
    var output = 0
    var cacheCreation = 0
    var cacheRead = 0

    var tokens: Int { input + output + cacheCreation + cacheRead }
    /// Duración razonable de la respuesta; fuera de ese rango, el dato no sirve para medir velocidad.
    var duration: TimeInterval? {
        guard let started else { return nil }
        let value = time.timeIntervalSince(started)
        return (0.3...900).contains(value) ? value : nil
    }
}

extension UsageSnapshot {
    /// Tokens por día de los últimos 7 días y la sesión de la respuesta más reciente.
    nonisolated static func make(from responses: some Collection<TokenResponse>) -> UsageSnapshot {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        var days = (0..<7).reversed().compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: today).map { DayUsage(day: $0) }
        }
        for response in responses {
            let day = calendar.startOfDay(for: response.time)
            if let index = days.firstIndex(where: { $0.day == day }) {
                days[index].tokens += response.tokens
                days[index].output += response.output
            }
        }

        // Sesión actual = la de la respuesta más reciente.
        var session: SessionUsage?
        if let latest = responses.max(by: { $0.time < $1.time }) {
            let items = responses.filter { $0.session == latest.session }.sorted { $0.time < $1.time }
            var usage = SessionUsage(
                project: latest.project,
                started: items.first?.started ?? items.first?.time ?? latest.time,
                lastActivity: latest.time
            )
            var timedOutput = 0
            var timedDuration: TimeInterval = 0
            for item in items {
                usage.input += item.input
                usage.output += item.output
                usage.cacheCreation += item.cacheCreation
                usage.cacheRead += item.cacheRead
                if let duration = item.duration {
                    timedOutput += item.output
                    timedDuration += duration
                }
            }
            if let last = items.last(where: { $0.duration != nil }), let duration = last.duration {
                usage.lastResponseRate = Double(last.output) / duration
            }
            if timedDuration > 0 { usage.averageRate = Double(timedOutput) / timedDuration }
            session = usage
        }
        return UsageSnapshot(days: days, session: session)
    }
}
