//
//  ClaudeLogStats.swift
//  Freesla
//
//  Tokens por día, por sesión y velocidad de salida (tok/s), calculados a partir de los
//  logs locales de Claude Code (~/.claude/projects/**/*.jsonl). Cada línea es un JSON;
//  las respuestas del modelo traen `message.usage` con los tokens.
//

import Foundation

// Los tipos (`UsageSnapshot`, `TokenResponse`…) y el cálculo de días y sesión son comunes a todos los agentes:
// ver Services/Agents/AgentUsage.swift. Aquí solo se leen los logs de Claude.

@Observable
final class ClaudeLogStats {
    private(set) var snapshot = UsageSnapshot()

    @ObservationIgnored private let scanner = LogScanner()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var scanning = false

    func start() {
        guard timer == nil else { return }
        refresh()
        let timer = Timer(timeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer.tolerance = 3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        guard !scanning else { return }
        scanning = true
        Task {
            // `await` sobre un actor: el trabajo se hace en su propio hilo y volvemos aquí con el resultado.
            let result = await scanner.scan()
            if result != snapshot { snapshot = result }
            scanning = false
        }
    }
}

/// Un `actor` es una clase cuyo estado solo toca un hilo a la vez (como un objeto con un lock
/// en cada método, pero comprobado por el compilador). Lee los logs de forma incremental:
/// recuerda hasta qué byte leyó cada fichero y solo procesa lo nuevo.
actor LogScanner {
    private struct FileState {
        var offset: UInt64 = 0
        /// Hora de la última línea que no es del asistente (prompt o resultado de herramienta):
        /// la respuesta siguiente empieza a generarse ahí.
        var lastRequestTime: Date?
    }

    /// Carpeta con los logs (`~/.claude/projects`; los tests usan una temporal).
    private let root: URL
    private var files: [String: FileState] = [:]
    /// Respuestas por requestId: Claude Code escribe una línea por bloque de contenido, con el
    /// mismo uso repetido, así que hay que deduplicar.
    private var responses: [String: TokenResponse] = [:]
    private let formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    init(root: URL = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/projects")) {
        self.root = root
    }

    func scan() -> UsageSnapshot {
        let cutoff = Date.now.addingTimeInterval(-8 * 86_400)
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]

        if let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys) {
            for case let url as URL in enumerator where url.pathExtension == "jsonl" {
                guard let values = try? url.resourceValues(forKeys: Set(keys)),
                      let modified = values.contentModificationDate, modified > cutoff else { continue }
                read(url, size: UInt64(values.fileSize ?? 0))
            }
        }
        responses = responses.filter { $0.value.time > cutoff }
        return makeSnapshot()
    }

    private func read(_ url: URL, size: UInt64) {
        var state = files[url.path] ?? FileState()
        if size < state.offset { state = FileState() } // el fichero se reescribió: empezar de cero
        guard size > state.offset, let handle = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? handle.close() }
        try? handle.seek(toOffset: state.offset)
        guard let data = try? handle.readToEnd(), !data.isEmpty else { return }

        // Solo procesamos hasta el último salto de línea; una línea a medio escribir se lee la próxima vez.
        guard let lastNewline = data.lastIndex(of: UInt8(ascii: "\n")) else { return }
        let complete = data[data.startIndex...lastNewline]
        state.offset += UInt64(complete.count)

        let usageMarker = Data(#""usage""#.utf8)
        for line in complete.split(separator: UInt8(ascii: "\n")) where !line.isEmpty {
            guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let stamp = object["timestamp"] as? String,
                  let time = formatter.date(from: stamp) else { continue }

            guard object["type"] as? String == "assistant",
                  line.range(of: usageMarker) != nil,
                  let message = object["message"] as? [String: Any],
                  let usage = message["usage"] as? [String: Any] else {
                if object["type"] as? String == "user" { state.lastRequestTime = time }
                continue
            }

            let key = (object["requestId"] as? String) ?? (message["id"] as? String) ?? UUID().uuidString
            func int(_ name: String) -> Int { (usage[name] as? NSNumber)?.intValue ?? 0 }
            var response = responses[key] ?? TokenResponse(
                time: time,
                started: state.lastRequestTime,
                session: object["sessionId"] as? String ?? "",
                project: ((object["cwd"] as? String) as NSString?)?.lastPathComponent ?? "—"
            )
            response.time = max(response.time, time)
            response.input = max(response.input, int("input_tokens"))
            response.output = max(response.output, int("output_tokens"))
            response.cacheCreation = max(response.cacheCreation, int("cache_creation_input_tokens"))
            response.cacheRead = max(response.cacheRead, int("cache_read_input_tokens"))
            responses[key] = response
        }
        files[url.path] = state
    }

    private func makeSnapshot() -> UsageSnapshot {
        UsageSnapshot.make(from: responses.values)
    }
}
