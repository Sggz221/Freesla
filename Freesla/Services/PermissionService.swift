//
//  PermissionService.swift
//  Freesla
//
//  Peticiones de permiso de los agentes de código. El hook (ver AgentHookInstaller) deja cada petición como un JSON
//  en `permission-requests/` y espera; aquí las leemos, las mostramos en la isla y, al decidir, escribimos la
//  respuesta en `permission-responses/` con el formato de un hook `PermissionRequest`, que es el mismo en
//  Claude Code y en Codex.
//

import Foundation

nonisolated struct PermissionRequest: Identifiable, Equatable, Sendable {
    /// Nombre del archivo de la petición (sin extensión): también nombra el de la respuesta.
    let id: String
    /// Agente que pide el permiso (va delante del nombre del archivo).
    let kind: AgentKind
    let sessionID: String?
    let project: String?
    let toolName: String
    let symbol: String
    /// Lo principal que quiere hacer: el comando, el archivo, la URL...
    let primary: String
    let secondary: String?
    /// La entrada de la herramienta en forma canónica: así reconocemos el `PostToolUse` de esta misma llamada.
    let inputFingerprint: String
    /// Regla que "Permitir siempre" añadiría (p. ej. "Bash(npm test)"), si Claude Code sugirió una.
    /// Codex no manda sugerencias (no admite "Permitir siempre"), así que para él siempre es nil.
    let alwaysRule: String?
    /// Las sugerencias `addRules` tal cual llegaron, para devolverlas como `updatedPermissions`.
    let alwaysUpdates: Data?

    init?(id: String, data: Data) {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let tool = object["tool_name"] as? String else { return nil }
        let input = object["tool_input"] as? [String: Any] ?? [:]

        self.id = id
        kind = AgentKind.from(fileName: id)
        sessionID = object["session_id"] as? String
        inputFingerprint = Self.fingerprint(of: input)
        toolName = tool
        project = (object["cwd"] as? String).map { ($0 as NSString).lastPathComponent }
        (symbol, primary, secondary) = Self.describe(tool: tool, input: input)

        // Solo las sugerencias que añaden una regla: las de "añadir directorio" o "aceptar ediciones en la sesión"
        // conceden bastante más que lo que se ve en pantalla, así que se dejan para el terminal.
        let suggestions = (object["permission_suggestions"] as? [[String: Any]] ?? [])
            .filter { $0["type"] as? String == "addRules" && $0["behavior"] as? String == "allow" }
        alwaysUpdates = suggestions.isEmpty ? nil : try? JSONSerialization.data(withJSONObject: suggestions)
        alwaysRule = suggestions.first.flatMap(Self.ruleText)
    }

    static func fingerprint(of input: [String: Any]) -> String {
        (try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys, .withoutEscapingSlashes]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    private static func ruleText(_ suggestion: [String: Any]) -> String? {
        let rules = (suggestion["rules"] as? [[String: Any]] ?? []).compactMap { rule -> String? in
            guard let name = rule["toolName"] as? String else { return nil }
            guard let content = rule["ruleContent"] as? String, !content.isEmpty else { return name }
            return "\(name)(\(content))"
        }
        return rules.isEmpty ? nil : rules.joined(separator: ", ")
    }

    private static func describe(tool: String, input: [String: Any]) -> (symbol: String, primary: String, secondary: String?) {
        // Codex a veces pasa el comando como lista de argumentos (["git", "push"]): la unimos con espacios.
        func string(_ key: String) -> String? {
            let value = (input[key] as? String) ?? (input[key] as? [String])?.joined(separator: " ")
            return value.flatMap { $0.isEmpty ? nil : $0 }
        }
        func path(_ key: String) -> String? { string(key).map { ($0 as NSString).abbreviatingWithTildeInPath } }

        switch tool {
        case "Bash", "shell", "local_shell", "exec_command": // los tres últimos, nombres de Codex
            return ("terminal", string("command") ?? string("cmd") ?? "—", string("description") ?? string("justification"))
        case "apply_patch": // Codex: edita archivos con un parche
            return ("pencil", String(localized: "Aplicar cambios a archivos"), (string("input") ?? string("patch")).map { String($0.prefix(160)) })
        case "Write":
            return ("doc.badge.plus", path("file_path") ?? "—", string("content").map { String($0.prefix(160)) })
        case "Edit", "MultiEdit", "NotebookEdit":
            return ("pencil", path("file_path") ?? path("notebook_path") ?? "—", string("old_string").map { String(localized: "Sustituye: \(String($0.prefix(120)))") })
        case "Read":
            return ("doc.text", path("file_path") ?? "—", nil)
        case "WebFetch":
            return ("globe", string("url") ?? "—", string("prompt"))
        case "WebSearch":
            return ("magnifyingglass", string("query") ?? "—", nil)
        case "Glob", "Grep":
            return ("magnifyingglass", string("pattern") ?? "—", path("path"))
        case "Task", "Agent":
            return ("person.2", string("description") ?? string("prompt") ?? "—", nil)
        default:
            // Herramientas de servidores MCP u otras: enseñamos la entrada tal cual, recortada.
            let json = (try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys, .withoutEscapingSlashes]))
                .flatMap { String(data: $0, encoding: .utf8) } ?? ""
            return ("wrench.and.screwdriver", json == "{}" ? "—" : String(json.prefix(400)), nil)
        }
    }
}

@Observable
final class PermissionService {
    /// Peticiones sin contestar, la más antigua primero.
    private(set) var pending: [PermissionRequest] = []
    var current: PermissionRequest? { pending.first }

    /// Se llama al llegar una petición nueva (el AppDelegate abre la isla).
    @ObservationIgnored var onRequest: ((PermissionRequest) -> Void)?

    @ObservationIgnored private var handled: Set<String> = []
    @ObservationIgnored private var source: DispatchSourceFileSystemObject?

    private static let support = URL.applicationSupportDirectory.appending(path: "Freesla", directoryHint: .isDirectory)
    static let requestsDirectory = support.appending(path: "permission-requests", directoryHint: .isDirectory)
    static let responsesDirectory = support.appending(path: "permission-responses", directoryHint: .isDirectory)

    func start() {
        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: Self.requestsDirectory, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: Self.responsesDirectory, withIntermediateDirectories: true)
        // Restos de un cierre brusco: nadie está esperando ya esas peticiones.
        for directory in [Self.requestsDirectory, Self.responsesDirectory] {
            for url in (try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [] {
                try? fileManager.removeItem(at: url)
            }
        }

        let descriptor = open(Self.requestsDirectory.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.rescan() }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source
    }

    /// Compara la carpeta con la lista: entran las nuevas y salen las que el hook ya borró
    /// (contestadas en el terminal, tiempo agotado, o Claude Code cerró el hook).
    private func rescan() {
        let urls = ((try? FileManager.default.contentsOfDirectory(at: Self.requestsDirectory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let ids = Set(urls.map { $0.deletingPathExtension().lastPathComponent })

        handled.formIntersection(ids) // ya no existe el archivo: se puede olvidar
        var list = pending.filter { ids.contains($0.id) }
        var added: [PermissionRequest] = []

        for url in urls {
            let id = url.deletingPathExtension().lastPathComponent
            guard !handled.contains(id), !list.contains(where: { $0.id == id }) else { continue }
            guard let data = try? Data(contentsOf: url), let request = PermissionRequest(id: id, data: data) else {
                handled.insert(id) // ilegible: no insistir
                continue
            }
            list.append(request)
            added.append(request)
        }

        if list != pending { pending = list }
        added.forEach { onRequest?($0) }
    }

    // MARK: - Contestadas fuera de Freesla

    /// El hook sigue esperando aunque contestes en el terminal (Claude Code no lo cancela), así que la petición se
    /// quedaría en la isla hasta agotarse el tiempo. Los eventos del agente nos dicen que ya se resolvió:
    /// - `PostToolUse` de esta misma llamada (misma sesión, herramienta y entrada): la ejecutaron.
    /// - `UserPromptSubmit` o `Stop` de esa sesión: el agente ya no está esperando.
    func resolvedElsewhere(by eventName: String, event: [String: Any]) {
        guard let session = event["session_id"] as? String else { return }
        let stale: [PermissionRequest]
        switch eventName {
        case "UserPromptSubmit", "Stop":
            stale = pending.filter { $0.sessionID == session }
        case "PostToolUse":
            let tool = event["tool_name"] as? String
            let fingerprint = PermissionRequest.fingerprint(of: event["tool_input"] as? [String: Any] ?? [:])
            stale = pending.filter { $0.sessionID == session && $0.toolName == tool && $0.inputFingerprint == fingerprint }
        default:
            return
        }
        stale.forEach(askInTerminal) // respuesta vacía: el hook termina al momento y limpia sus archivos
    }

    // MARK: - Decisiones

    func allow(_ request: PermissionRequest) {
        respond(to: request, decision: ["behavior": "allow"])
    }

    /// "Permitir siempre": aprueba y además guarda la regla que Claude Code sugirió.
    func allowAlways(_ request: PermissionRequest) {
        var decision: [String: Any] = ["behavior": "allow"]
        if let data = request.alwaysUpdates, let updates = try? JSONSerialization.jsonObject(with: data) {
            decision["updatedPermissions"] = updates
        }
        respond(to: request, decision: decision)
    }

    func deny(_ request: PermissionRequest) {
        respond(to: request, decision: ["behavior": "deny", "message": String(localized: "El usuario denegó el permiso desde Freesla.")])
    }

    /// No decide: Claude Code mostrará su diálogo en el terminal como si Freesla no existiera.
    func askInTerminal(_ request: PermissionRequest) {
        respond(to: request, decision: nil)
    }

    private func respond(to request: PermissionRequest, decision: [String: Any]?) {
        handled.insert(request.id) // el hook tarda un instante en borrar la petición: que no reaparezca
        pending.removeAll { $0.id == request.id }

        let body: Data
        if let decision {
            let output: [String: Any] = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]
            body = (try? JSONSerialization.data(withJSONObject: output)) ?? Data()
        } else {
            body = Data() // respuesta vacía = sin decisión
        }
        // Se escribe a un archivo temporal y se renombra: el hook nunca ve una respuesta a medias.
        let temporary = Self.responsesDirectory.appending(path: "\(request.id).tmp")
        let final = Self.responsesDirectory.appending(path: "\(request.id).json")
        try? body.write(to: temporary)
        try? FileManager.default.moveItem(at: temporary, to: final)
    }
}
