//
//  CodexProvider.swift
//  Freesla
//
//  Codex CLI. Su estado y sus permisos llegan por hooks, como los de Claude Code (ver `AgentKind`).
//  El uso no tiene API documentada: Codex guarda cada sesión en ~/.codex/sessions/AAAA/MM/DD/rollout-*.jsonl,
//  y en cada llamada al modelo añade una línea `token_count` con los límites que le dio el servidor:
//
//      {"timestamp": "…", "type": "event_msg", "payload": {"type": "token_count", …,
//       "rate_limits": {"primary":   {"used_percent": 12.0, "window_minutes": 300,   "resets_at": 1764590000},
//                       "secondary": {"used_percent": 40.0, "window_minutes": 10080, "resets_at": 1765000000}}}}
//
//  Leemos la última línea con `rate_limits` no nulo. Como no es un formato oficial, el código es tolerante:
//  las ventanas se distinguen por `window_minutes` (no por si son primary/secondary), `resets_at` puede faltar
//  y venir `resets_in_seconds`, y el bloque puede estar a otra profundidad.
//

import Foundation

@Observable
final class CodexProvider: AgentProvider {
    let kind = AgentKind.codex

    private(set) var fiveHour: UsageWindow?
    private(set) var sevenDay: UsageWindow?
    private(set) var usageProblem: String?
    /// Momento de la línea de la que salió el uso (Codex solo lo apunta cuando lo usas).
    private(set) var usageDate: Date?

    var isAvailable: Bool { FileManager.default.fileExists(atPath: Self.home.path) }

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var inFlight = false
    @ObservationIgnored private var lastAttempt: Date?

    nonisolated static let home = URL.homeDirectory.appending(path: ".codex", directoryHint: .isDirectory)
    nonisolated static let sessionsDirectory = home.appending(path: "sessions", directoryHint: .isDirectory)

    func start() {
        refreshUsage(force: true)
        let timer = Timer(timeInterval: 180, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshUsage(force: false) }
        }
        timer.tolerance = 30
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func refreshUsage(force: Bool) {
        guard isAvailable, !inFlight else { return }
        if !force, let lastAttempt, Date.now.timeIntervalSince(lastAttempt) < 15 { return }
        inFlight = true
        lastAttempt = .now
        // Leer archivos puede tardar: fuera del hilo principal. `Task.detached` no hereda el MainActor.
        Task {
            let reading = await Task.detached(priority: .utility) { Self.readLatestRateLimits() }.value
            inFlight = false
            guard let reading else {
                if fiveHour == nil && sevenDay == nil { usageProblem = "Usa Codex para ver tu uso" }
                return
            }
            fiveHour = reading.fiveHour
            sevenDay = reading.sevenDay
            usageDate = reading.date
            usageProblem = nil
        }
    }

    // MARK: - Lectura de los archivos de sesión

    private struct Reading: Sendable {
        var fiveHour: UsageWindow?
        var sevenDay: UsageWindow?
        var date: Date?
    }

    /// Recorre los archivos de sesión de los últimos 8 días, del más reciente al más antiguo, hasta encontrar
    /// una línea con límites. Solo mira las carpetas de esos días (no todo el historial).
    nonisolated private static func readLatestRateLimits() -> Reading? {
        let fileManager = FileManager.default
        let calendar = Calendar.current
        var files: [(url: URL, modified: Date)] = []
        for daysAgo in 0..<8 {
            guard let day = calendar.date(byAdding: .day, value: -daysAgo, to: .now) else { continue }
            let parts = calendar.dateComponents([.year, .month, .day], from: day)
            let folder = sessionsDirectory.appending(path: String(format: "%04d/%02d/%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0))
            let urls = (try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            for url in urls where url.pathExtension == "jsonl" {
                let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                files.append((url, modified))
            }
        }

        for file in files.sorted(by: { $0.modified > $1.modified }).prefix(10) {
            if let reading = lastRateLimits(in: file.url) { return reading }
        }
        return nil
    }

    /// Lee el final del archivo (las sesiones largas pesan varios MB) y busca hacia atrás.
    nonisolated private static func lastRateLimits(in url: URL) -> Reading? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let tailSize: UInt64 = 512 * 1024
        guard let size = try? handle.seekToEnd() else { return nil }
        try? handle.seek(toOffset: size > tailSize ? size - tailSize : 0)
        guard let data = try? handle.readToEnd(), let text = String(data: data, encoding: .utf8) else { return nil }

        for line in text.split(separator: "\n").reversed() where line.contains("\"rate_limits\"") {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let limits = find("rate_limits", in: object, depth: 3) as? [String: Any] else { continue }
            let lineDate = (object["timestamp"] as? String).flatMap { try? Date($0, strategy: .iso8601) }
            var reading = Reading(date: lineDate)
            for (key, value) in limits {
                guard let window = value as? [String: Any], let used = number(window["used_percent"]) else { continue }
                var resetsAt = number(window["resets_at"]).map { Date(timeIntervalSince1970: $0) }
                if resetsAt == nil, let seconds = number(window["resets_in_seconds"]) {
                    resetsAt = (lineDate ?? .now).addingTimeInterval(seconds)
                }
                // Si la ventana ya se reinició desde esa línea, ahora mismo el uso es 0.
                let current = UsageWindow(utilization: (resetsAt ?? .distantFuture) < .now ? 0 : used, resetsAt: resetsAt)
                let minutes = number(window["window_minutes"])
                let isWeekly = minutes.map { $0 >= 24 * 60 } ?? (key == "secondary")
                if isWeekly { reading.sevenDay = current } else { reading.fiveHour = current }
            }
            if reading.fiveHour != nil || reading.sevenDay != nil { return reading }
        }
        return nil
    }

    /// Busca una clave en un JSON anidado (hasta `depth` niveles): el formato no está documentado.
    nonisolated private static func find(_ key: String, in object: [String: Any], depth: Int) -> Any? {
        if let value = object[key], !(value is NSNull) { return value }
        guard depth > 0 else { return nil }
        for value in object.values {
            if let nested = value as? [String: Any], let found = find(key, in: nested, depth: depth - 1) { return found }
        }
        return nil
    }

    nonisolated private static func number(_ value: Any?) -> Double? {
        (value as? NSNumber)?.doubleValue
    }
}
