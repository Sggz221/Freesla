//
//  AgentEventWatcher.swift
//  Freesla
//
//  Estado de los agentes de código (Claude Code, Codex) a partir de sus hooks. Cada hook escribe el JSON del
//  evento como un archivo en ~/Library/Application Support/Freesla/agent-events/, con el agente delante del
//  nombre (ver `AgentKind.from(fileName:)`). Aquí vigilamos esa carpeta, leemos cada archivo y lo borramos.
//
//  Se lleva la cuenta por sesión: puede haber varias a la vez, de uno o de varios agentes.
//

import Foundation

/// Ordenado de menos a más urgente: el estado general de la isla es el máximo de todas las sesiones.
nonisolated enum AgentActivity: Int, Comparable, Sendable {
    case idle
    case working
    case needsInput

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Una sesión de un agente (una conversación abierta en un terminal).
struct AgentSession: Identifiable, Equatable {
    /// Agente + id de sesión: dos agentes nunca comparten id, pero así no dependemos de ello.
    let id: String
    let kind: AgentKind
    let sessionID: String
    var project: String?
    var activity: AgentActivity
    /// Último evento recibido de esta sesión.
    var updatedAt: Date
    var finishedAt: Date?
}

@Observable
final class AgentEventWatcher {
    /// Sesiones recientes, la más urgente primero (y, a igualdad, la que dio señales más tarde).
    private(set) var sessions: [AgentSession] = []
    private(set) var lastFinishedAt: Date?
    /// true durante unos segundos tras terminar una tarea (para el aviso en la isla).
    private(set) var justFinished = false
    /// Último evento recibido de cada agente: los ajustes lo muestran para saber si la integración funciona.
    private(set) var lastEventAt: [AgentKind: Date] = [:]
    /// Agente que dio señales por última vez (para el logo de la oreja cuando no hay nada en marcha).
    private(set) var lastKind: AgentKind = .claude

    /// Estado general: el de la sesión más urgente.
    var activity: AgentActivity { sessions.first?.activity ?? .idle }
    /// La sesión que "manda" en la isla: la más urgente.
    var current: AgentSession? { sessions.first }
    var project: String? { current?.project }
    /// Agente que se muestra en la oreja: el de la sesión que manda o, si no hay ninguna, el último que habló.
    var primaryKind: AgentKind { current?.kind ?? lastKind }
    /// Sesiones trabajando o esperando (no las que ya terminaron), la más urgente primero.
    var activeSessions: [AgentSession] { sessions.filter { $0.activity != .idle } }
    var activeCount: Int { activeSessions.count }

    /// Hasta cuándo se da por bueno que algún agente trabaja; nil si no trabaja ninguno. Tiene fin porque una sesión
    /// cerrada a lo bruto nunca avisa de que terminó.
    var workingUntil: Date? {
        sessions.filter { $0.activity == .working }.map(\.updatedAt).max()?.addingTimeInterval(Self.workingTimeout)
    }

    /// Se llama con el agente, el nombre del evento ("Stop", ...) y su JSON completo (`session_id`, `tool_name`...).
    /// El AppDelegate lo usa para refrescar el uso y para descartar permisos ya contestados en el terminal.
    @ObservationIgnored var onEvent: ((AgentKind, String, [String: Any]) -> Void)?

    @ObservationIgnored private var source: DispatchSourceFileSystemObject?
    @ObservationIgnored private var flashTask: Task<Void, Never>?
    @ObservationIgnored private var retryScheduled = false

    static let directory = URL.applicationSupportDirectory.appending(path: "Freesla/agent-events", directoryHint: .isDirectory)
    /// Una sesión terminada se sigue listando este tiempo; luego desaparece.
    private static let idleLifetime: TimeInterval = 30 * 60
    /// Una sesión "trabajando" sin noticias durante este tiempo se da por muerta (terminal cerrado a lo bruto).
    private static let workingTimeout: TimeInterval = 2 * 60 * 60

    func start() {
        try? FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        drain(discardOlderThan: 120) // eventos de cuando Freesla no estaba abierto: solo los recientes

        // Un DispatchSource sobre la carpeta avisa cuando se crea o borra un fichero dentro
        // (equivalente a FileSystemWatcher de .NET).
        let descriptor = open(Self.directory.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.drain() }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source
    }

    /// Quita las sesiones caducadas. Se llama con cada evento y al abrir la lista de sesiones.
    func prune(now: Date = .now) {
        var changed = false
        var list = sessions.compactMap { session -> AgentSession? in
            var session = session
            if session.activity != .idle, now.timeIntervalSince(session.updatedAt) > Self.workingTimeout {
                session.activity = .idle
                changed = true
            }
            if session.activity == .idle, now.timeIntervalSince(session.updatedAt) > Self.idleLifetime {
                changed = true
                return nil
            }
            return session
        }
        guard changed else { return }
        list.sort(by: Self.order)
        sessions = list
    }

    private func drain(discardOlderThan maxAge: TimeInterval? = nil) {
        let fileManager = FileManager.default
        guard let urls = try? fileManager.contentsOfDirectory(at: Self.directory, includingPropertiesForKeys: [.creationDateKey]) else { return }
        var needsRetry = false

        for url in urls.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where url.pathExtension == "json" {
            let created = (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
            let age = Date.now.timeIntervalSince(created)
            if let maxAge, age > maxAge {
                try? fileManager.removeItem(at: url)
                continue
            }
            guard let data = try? Data(contentsOf: url),
                  let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                // Los hooks antiguos (puestos a mano) crean el fichero y luego escriben: puede que aún esté vacío.
                if age < 5 { needsRetry = true } else { try? fileManager.removeItem(at: url) }
                continue
            }
            try? fileManager.removeItem(at: url)
            apply(event, from: AgentKind.from(fileName: url.lastPathComponent))
        }

        if needsRetry && !retryScheduled {
            retryScheduled = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                MainActor.assumeIsolated {
                    self?.retryScheduled = false
                    self?.drain()
                }
            }
        }
    }

    private func apply(_ event: [String: Any], from kind: AgentKind) {
        guard let name = event["hook_event_name"] as? String else { return }
        let sessionID = event["session_id"] as? String ?? "?"
        let id = "\(kind.rawValue):\(sessionID)"
        let now = Date.now
        lastEventAt[kind] = now
        lastKind = kind

        var list = sessions
        let index = list.firstIndex { $0.id == id }
        var session = index.map { list[$0] }
            ?? AgentSession(id: id, kind: kind, sessionID: sessionID, activity: .idle, updatedAt: now)
        session.updatedAt = now
        if let cwd = event["cwd"] as? String { session.project = (cwd as NSString).lastPathComponent }

        switch name {
        case "UserPromptSubmit":
            session.activity = .working
        case "Stop":
            session.activity = .idle
            session.finishedAt = now
            lastFinishedAt = now
            flashFinished()
        case "Notification":
            // Claude Code. Solo cuenta si estaba trabajando (pedir permiso para una herramienta).
            // El aviso de "esperando tu respuesta" que llega tras un rato inactivo se ignora.
            if session.activity == .working { session.activity = .needsInput }
        case "PermissionRequest":
            // Codex no tiene `Notification`: va a pedir aprobación, así que necesita tu atención.
            session.activity = .needsInput
        case "PostToolUse":
            // Una herramienta acaba de ejecutarse: si estábamos esperando tu permiso, ya contestaste
            // y el agente sigue trabajando. Solo salimos de .needsInput (no de .idle) para que un
            // PostToolUse que llegue tarde, tras el Stop, no deje la isla "trabajando" para siempre.
            if session.activity == .needsInput { session.activity = .working }
        case "SessionEnd":
            // La sesión se cerró: fuera de la lista.
            if let index { list.remove(at: index) }
            sessions = list.sorted(by: Self.order)
            onEvent?(kind, name, event)
            return
        default:
            break
        }

        if let index { list[index] = session } else { list.append(session) }
        sessions = list.sorted(by: Self.order)
        prune(now: now)
        onEvent?(kind, name, event)
    }

    /// Más urgente primero; a igualdad, la que dio señales más tarde.
    nonisolated private static func order(_ a: AgentSession, _ b: AgentSession) -> Bool {
        a.activity != b.activity ? a.activity > b.activity : a.updatedAt > b.updatedAt
    }

    private func flashFinished() {
        flashTask?.cancel()
        justFinished = true
        flashTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            justFinished = false
        }
    }
}
