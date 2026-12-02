//
//  ClaudeUsageService.swift
//  Freesla
//
//  % de uso de la suscripción de Claude: ventana de 5 h, semanal y, según el plan, semanales por modelo.
//  Claude Code no está en el plan gratuito de Claude: hace falta Pro o Max (o una clave de API, que no tiene
//  ventanas de uso; entonces solo se ven los tokens de los logs).
//  Usa el mismo endpoint que el comando /usage de Claude Code (no documentado), autenticado
//  con el token OAuth que Claude Code guarda en el Llavero. El token solo se lee en memoria
//  y solo se envía a api.anthropic.com. No lo renovamos nosotros: eso lo hace Claude Code.
//

import Foundation

nonisolated struct UsageError: Error, Sendable {
    let message: String
    /// Espera mínima antes de volver a preguntar (p. ej. la que pide el servidor con `Retry-After`).
    var retryAfter: TimeInterval? = nil
}

@Observable
final class ClaudeUsageService {
    /// Ventanas de uso, de la más corta a la más larga.
    private(set) var windows: [UsageWindow] = []
    /// Plan de la suscripción tal como lo guarda Claude Code ("pro", "max"…).
    private(set) var plan: String?
    private(set) var lastUpdated: Date?
    /// Texto corto si la última consulta falló (se siguen mostrando los últimos datos buenos).
    private(set) var problem: String?

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var inFlight = false
    @ObservationIgnored private var lastAttempt: Date?
    /// Fallos seguidos: cada uno duplica la espera hasta la siguiente consulta.
    @ObservationIgnored private var failures = 0
    /// Antes de esta hora no se pregunta (salvo `force`): tras un fallo, o si el servidor pide esperar.
    @ObservationIgnored private var notBefore: Date?

    /// Cada cuánto se consulta si todo va bien, y la espera máxima tras fallos seguidos.
    private static let normalInterval: TimeInterval = 180
    private static let maxInterval: TimeInterval = 3600

    func start() {
        refresh(force: true)
    }

    /// Consulta el uso. Sin `force`, como mucho una vez cada 30 s (se llama al terminar cada tarea),
    /// y nunca antes de `notBefore`: si el endpoint falla, no tiene sentido insistir al acabar cada tarea.
    func refresh(force: Bool = false) {
        guard !inFlight else { return }
        if !force {
            if let lastAttempt, Date.now.timeIntervalSince(lastAttempt) < 30 { return }
            if let notBefore, Date.now < notBefore { return }
        }
        inFlight = true
        lastAttempt = .now
        Task {
            defer { inFlight = false }
            var retryAfter: TimeInterval?
            do {
                let (windows, plan) = try await Self.fetch()
                self.windows = windows
                self.plan = plan
                lastUpdated = .now
                problem = nil
                failures = 0
            } catch let error as UsageError {
                problem = error.message
                failures += 1
                retryAfter = error.retryAfter
            } catch let error as URLError {
                problem = error.code == .notConnectedToInternet || error.code == .networkConnectionLost
                    ? String(localized: "Sin conexión") : String(localized: "No se pudo consultar el uso")
                failures += 1
            } catch {
                problem = String(localized: "No se pudo consultar el uso")
                failures += 1
            }
            scheduleNext(retryAfter: retryAfter)
        }
    }

    /// Programa la siguiente consulta: cada 3 min si va bien; tras fallos seguidos, 6, 12, 24... hasta 1 h.
    private func scheduleNext(retryAfter: TimeInterval?) {
        var delay = failures == 0 ? Self.normalInterval
            : min(Self.normalInterval * pow(2, Double(failures)), Self.maxInterval)
        if let retryAfter { delay = max(delay, retryAfter) }
        notBefore = failures == 0 ? nil : Date.now.addingTimeInterval(delay)

        timer?.invalidate()
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh(force: true) }
        }
        timer.tolerance = delay * 0.1 // margen para que macOS agrupe despertares
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    // `@concurrent`: se ejecuta fuera del hilo principal (leer el Llavero y la red no deben bloquear la UI).
    @concurrent
    private nonisolated static func fetch() async throws -> ([UsageWindow], String?) {
        let (token, plan) = try readToken()
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.setValue("Freesla", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)
        let http = response as? HTTPURLResponse
        let windows = try interpret(status: http?.statusCode ?? 0,
                                    retryAfter: http?.value(forHTTPHeaderField: "Retry-After"),
                                    data: data)
        return (windows, plan)
    }

    /// Convierte la respuesta del endpoint en ventanas de uso, o en un error con un mensaje claro.
    /// Aparte de `fetch` para poder probarla sin red.
    nonisolated static func interpret(status: Int, retryAfter: String?, data: Data) throws -> [UsageWindow] {
        switch status {
        case 200: break
        case 401: throw UsageError(message: String(localized: "Token caducado: abre Claude Code"))
        case 429:
            throw UsageError(message: String(localized: "Demasiadas consultas: se reintentará más tarde"),
                             retryAfter: retryAfter.flatMap(TimeInterval.init))
        // El endpoint no está documentado: si desaparece o cambia, decirlo en vez de un código suelto.
        case 400, 404, 410: throw UsageError(message: String(localized: "El servicio de uso de Claude ha cambiado (error \(status))"))
        case 500...: throw UsageError(message: String(localized: "El servicio de uso de Claude no responde (error \(status))"))
        default: throw UsageError(message: String(localized: "Error \(status) al consultar el uso"))
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw UsageError(message: String(localized: "Respuesta de uso no reconocida: puede que haya cambiado"))
        }
        // Cualquier clave con `utilization` es una ventana: así entran las que añada Anthropic sin tocar el código.
        // Las que no aplican a tu plan vienen con `utilization` nulo y se descartan.
        let windows = json.compactMap { key, value in window(key: key, value: value) }
        // Las ventanas que no aplican vienen con `utilization` nulo, pero la clave está. Si no hay ninguna clave
        // `utilization` en toda la respuesta, el formato ha cambiado.
        let looksLikeUsage = json.values.contains { ($0 as? [String: Any])?.keys.contains("utilization") == true }
        guard looksLikeUsage else {
            throw UsageError(message: String(localized: "Respuesta de uso no reconocida: puede que haya cambiado"))
        }
        return UsageWindow.sorted(windows)
    }

    private nonisolated static func window(key: String, value: Any) -> UsageWindow? {
        guard let dict = value as? [String: Any],
              let utilization = (dict["utilization"] as? NSNumber)?.doubleValue else { return nil }
        let (title, minutes) = describe(key)
        return UsageWindow(id: key, title: title, minutes: minutes, utilization: utilization,
                           resetsAt: (dict["resets_at"] as? String).flatMap(parseDate))
    }

    /// "five_hour" → 5 h, "seven_day" → Semana, "seven_day_opus" → "Semana · Opus"; el resto, la clave legible.
    private nonisolated static func describe(_ key: String) -> (String, Int?) {
        switch key {
        case "five_hour": return (UsageWindow.title(forMinutes: 300), 300)
        case "seven_day": return (UsageWindow.title(forMinutes: 10_080), 10_080)
        default:
            if key.hasPrefix("seven_day_") {
                let model = key.dropFirst("seven_day_".count).replacingOccurrences(of: "_", with: " ").capitalized
                return (String(localized: "Semana · \(model)"), 10_080)
            }
            return (key.replacingOccurrences(of: "_", with: " ").capitalized, nil)
        }
    }

    /// Fechas tipo "2026-11-27T13:40:00.344728+00:00" (microsegundos, que ISO8601DateFormatter no entiende).
    private nonisolated static func parseDate(_ string: String) -> Date? {
        let trimmed = string.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
        return ISO8601DateFormatter().date(from: trimmed)
    }

    /// Lee el token con /usr/bin/security. Claude Code creó la entrada con esa herramienta,
    /// así que el Llavero no nos pide permiso cada vez que recompilamos Freesla.
    /// Devuelve también el plan (`subscriptionType`), que Claude Code guarda junto al token.
    private nonisolated static func readToken() throws -> (String, String?) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = ["find-generic-password", "-s", "Claude Code-credentials", "-w"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = json["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String else {
            throw UsageError(message: String(localized: "Sin suscripción: inicia sesión en Claude Code con Pro o Max para ver los límites"))
        }
        if let expiresAt = (oauth["expiresAt"] as? NSNumber)?.doubleValue,
           Date(timeIntervalSince1970: expiresAt / 1000) < .now {
            throw UsageError(message: String(localized: "Token caducado: abre Claude Code"))
        }
        return (token, oauth["subscriptionType"] as? String)
    }
}
