//
//  CodexProvider.swift
//  Freesla
//
//  Codex CLI. Su estado y sus permisos llegan por hooks, como los de Claude Code (ver `AgentKind`).
//  El uso no tiene API documentada: sale de los archivos de sesión, ~/.codex/sessions/AAAA/MM/DD/rollout-*.jsonl,
//  donde Codex apunta una línea JSON por cosa que pasa. Las que usamos:
//
//      {"type": "session_meta", "payload": {"id": "…", "cwd": "/ruta/proyecto", …}}
//      {"type": "response_item", "payload": {"type": "message", "role": "user", …}}          ← empieza una respuesta
//      {"type": "response_item", "payload": {"type": "custom_tool_call_output", …}}           ← (o tras una herramienta)
//      {"type": "token_usage_record", "payload": {"response_id": "…", "usage": {"input_tokens": 13925,
//          "cached_input_tokens": 10624, "cache_write_input_tokens": 0, "output_tokens": 88, …}}}
//      {"type": "event_msg", "payload": {"type": "token_count", "info": {"total_token_usage": {…}},
//          "rate_limits": {"primary": {"used_percent": 1.0, "window_minutes": 43200, "resets_at": 1798719263},
//                          "secondary": null, "plan_type": "free"}}}
//
//  Como no es un formato oficial, el código es tolerante: si una versión no escribe `token_usage_record`, los tokens
//  se calculan restando los totales acumulados de `token_count`; las ventanas se nombran por su duración
//  (`window_minutes`) y no por si son primary/secondary, porque cada plan tiene las suyas (el gratuito, una de 30 días).
//

import Foundation

@Observable
final class CodexProvider: AgentProvider {
    let kind = AgentKind.codex

    private(set) var windows: [UsageWindow] = []
    private(set) var stats: UsageSnapshot?
    private(set) var usageProblem: String?
    /// Plan para mostrar ("Gratuito", "Plus"…), de `plan_type`.
    private(set) var plan: String?

    var isAvailable: Bool { FileManager.default.fileExists(atPath: Self.home.path) }

    @ObservationIgnored private let scanner = CodexLogScanner()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var scanning = false
    @ObservationIgnored private var lastScan: Date?

    nonisolated static let home = URL.homeDirectory.appending(path: ".codex", directoryHint: .isDirectory)

    func start() {
        guard timer == nil else { return }
        refreshUsage(force: true)
        // Leer es incremental (solo lo nuevo de cada archivo), así que es barato repetirlo.
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshUsage(force: false) }
        }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func setPaused(_ paused: Bool) {
        guard paused else { return start() }
        timer?.invalidate()
        timer = nil
    }

    func refreshUsage(force: Bool) {
        guard isAvailable, !scanning else { return }
        if !force, let lastScan, Date.now.timeIntervalSince(lastScan) < 5 { return }
        scanning = true
        lastScan = .now
        Task {
            // `await` sobre un actor: el trabajo se hace en su propio hilo y volvemos aquí con el resultado.
            let result = await scanner.scan()
            scanning = false
            if result.snapshot != stats { stats = result.snapshot }
            if result.windows != windows { windows = result.windows }
            plan = AgentPlan.displayName(result.plan)
            usageProblem = result.windows.isEmpty ? String(localized: "Usa Codex para ver tus límites") : nil
        }
    }
}

/// Lee los archivos de sesión de Codex de forma incremental: recuerda hasta qué byte leyó cada uno.
/// (Un `actor` es una clase cuyo estado solo toca un hilo a la vez; ver `LogScanner`, el de Claude).
actor CodexLogScanner {
    struct Result: Sendable {
        var snapshot: UsageSnapshot
        var windows: [UsageWindow]
        var plan: String?
    }

    private struct FileState {
        var offset: UInt64 = 0
        var session = ""
        var project = "—"
        /// Hora del último mensaje del usuario o resultado de herramienta: ahí empieza la respuesta siguiente.
        var lastRequestTime: Date?
        /// Si el archivo trae `token_usage_record`; si no, se usan las diferencias de `total_token_usage`.
        var hasRecords = false
        var lastTotal: (input: Int, cached: Int, output: Int)?
    }

    private var files: [String: FileState] = [:]
    /// Respuestas por id (o por archivo + hora, en el modo de diferencias).
    private var responses: [String: TokenResponse] = [:]
    /// Último `rate_limits` no nulo visto, con su hora.
    private var latestLimits: (time: Date, limits: [String: Any])?

    private let formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    func scan() -> Result {
        let cutoff = Date.now.addingTimeInterval(-8 * 86_400)
        for (url, size) in recentFiles() { read(url, size: size) }
        responses = responses.filter { $0.value.time > cutoff }

        var windows: [UsageWindow] = []
        var plan: String?
        if let latestLimits {
            plan = latestLimits.limits["plan_type"] as? String
            for (key, value) in latestLimits.limits {
                if let window = Self.window(key: key, value: value) { windows.append(window) }
            }
        }
        return Result(snapshot: UsageSnapshot.make(from: responses.values), windows: UsageWindow.sorted(windows), plan: plan)
    }

    /// Archivos de las carpetas de los últimos 8 días (no todo el historial).
    private func recentFiles() -> [(URL, UInt64)] {
        let fileManager = FileManager.default
        let calendar = Calendar.current
        let root = CodexProvider.home.appending(path: "sessions", directoryHint: .isDirectory)
        var result: [(URL, UInt64)] = []
        for daysAgo in 0..<8 {
            guard let day = calendar.date(byAdding: .day, value: -daysAgo, to: .now) else { continue }
            let parts = calendar.dateComponents([.year, .month, .day], from: day)
            let folder = root.appending(path: String(format: "%04d/%02d/%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0))
            for url in (try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
            where url.pathExtension == "jsonl" {
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                result.append((url, UInt64(size)))
            }
        }
        return result
    }

    private func read(_ url: URL, size: UInt64) {
        var state = files[url.path] ?? FileState()
        if size < state.offset { state = FileState() } // el archivo se reescribió: empezar de cero
        guard size > state.offset, let handle = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? handle.close() }
        try? handle.seek(toOffset: state.offset)
        guard let data = try? handle.readToEnd(), !data.isEmpty,
              let lastNewline = data.lastIndex(of: UInt8(ascii: "\n")) else { return }
        // Solo hasta el último salto de línea: una línea a medio escribir se lee la próxima vez.
        let complete = data[data.startIndex...lastNewline]
        state.offset += UInt64(complete.count)

        for line in complete.split(separator: UInt8(ascii: "\n")) where !line.isEmpty {
            guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let stamp = object["timestamp"] as? String,
                  let time = formatter.date(from: stamp) else { continue }
            let payload = object["payload"] as? [String: Any] ?? [:]
            let payloadType = payload["type"] as? String

            switch object["type"] as? String {
            case "session_meta":
                state.session = payload["id"] as? String ?? state.session
                if let cwd = payload["cwd"] as? String { state.project = (cwd as NSString).lastPathComponent }
            case "turn_context":
                if let cwd = payload["cwd"] as? String { state.project = (cwd as NSString).lastPathComponent }
            case "response_item":
                if payload["role"] as? String == "user" || payloadType?.hasSuffix("_output") == true {
                    state.lastRequestTime = time
                }
            case "token_usage_record":
                guard let usage = payload["usage"] as? [String: Any] else { break }
                state.hasRecords = true
                let key = payload["response_id"] as? String ?? "\(url.lastPathComponent)#\(stamp)"
                responses[key] = response(time: time, state: state, usage: usage)
                state.lastRequestTime = time // la siguiente respuesta empieza, como pronto, cuando acaba esta
            case "event_msg" where payloadType == "token_count":
                if let limits = payload["rate_limits"] as? [String: Any], latestLimits.map({ time >= $0.time }) ?? true {
                    latestLimits = (time, limits)
                }
                // Modo de diferencias, para versiones de Codex sin `token_usage_record`.
                if !state.hasRecords,
                   let total = (payload["info"] as? [String: Any])?["total_token_usage"] as? [String: Any] {
                    let current = (Self.int(total["input_tokens"]), Self.int(total["cached_input_tokens"]), Self.int(total["output_tokens"]))
                    let previous = state.lastTotal ?? (0, 0, 0)
                    if current.0 > previous.0 || current.2 > previous.2 {
                        let delta: [String: Any] = ["input_tokens": current.0 - previous.0,
                                                    "cached_input_tokens": max(current.1 - previous.1, 0),
                                                    "output_tokens": current.2 - previous.2]
                        responses["\(url.lastPathComponent)#\(stamp)"] = response(time: time, state: state, usage: delta)
                        state.lastRequestTime = time
                    }
                    state.lastTotal = current
                }
            default:
                break
            }
        }
        files[url.path] = state
    }

    /// En OpenAI, `input_tokens` incluye los que vienen de caché: los separamos para no contarlos dos veces.
    private func response(time: Date, state: FileState, usage: [String: Any]) -> TokenResponse {
        let cached = Self.int(usage["cached_input_tokens"])
        let cacheWrite = Self.int(usage["cache_write_input_tokens"])
        var response = TokenResponse(time: time, started: state.lastRequestTime, session: state.session, project: state.project)
        response.input = max(Self.int(usage["input_tokens"]) - cached - cacheWrite, 0)
        response.cacheRead = cached
        response.cacheCreation = cacheWrite
        response.output = Self.int(usage["output_tokens"])
        return response
    }

    /// Una ventana de `rate_limits` ("primary", "secondary"…). Si ya se reinició desde que Codex la apuntó, va a 0.
    private static func window(key: String, value: Any) -> UsageWindow? {
        guard let window = value as? [String: Any],
              let used = (window["used_percent"] as? NSNumber)?.doubleValue else { return nil }
        let minutes = (window["window_minutes"] as? NSNumber)?.intValue
        var resetsAt = (window["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
        if resetsAt == nil, let seconds = (window["resets_in_seconds"] as? NSNumber)?.doubleValue {
            resetsAt = Date.now.addingTimeInterval(seconds) // aproximado: cuenta desde que se leyó
        }
        let title = minutes.map(UsageWindow.title(forMinutes:)) ?? (key == "primary" ? String(localized: "Principal") : key.capitalized)
        let utilization = (resetsAt ?? .distantFuture) < .now ? 0 : used
        return UsageWindow(id: key, title: title, minutes: minutes, utilization: utilization, resetsAt: resetsAt)
    }

    private static func int(_ value: Any?) -> Int { (value as? NSNumber)?.intValue ?? 0 }
}
