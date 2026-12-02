//
//  AgentHookInstaller.swift
//  Freesla
//
//  Instala (y quita) los hooks de Freesla en cada agente de código. Claude Code y Codex usan el mismo esquema:
//
//      { "hooks": { "<Evento>": [ { "matcher": "*", "hooks": [ { "type": "command", "command": "…", "timeout": 10 } ] } ] } }
//
//  Claude Code lo lee de ~/.claude/settings.json (junto a otros ajustes que no tocamos) y Codex de ~/.codex/hooks.json.
//
//  Dos integraciones por agente, independientes:
//  - **Estado**: un hook por evento (`agent-event.sh <agente>`) deja el JSON en agent-events/ (ver AgentEventWatcher).
//  - **Permisos**: `permission-hook.sh <agente>` en `PermissionRequest` deja la petición en permission-requests/ y espera
//    la respuesta que escribe PermissionService. Cómo funciona de punta a punta:
//      1. El agente va a pedir un permiso y ejecuta el script pasándole la petición por stdin.
//      2. El script la deja en `permission-requests/` y espera a que aparezca la respuesta en `permission-responses/`.
//      3. Freesla ve la petición, abre la isla y, al pulsar un botón, escribe la respuesta.
//      4. El script imprime esa respuesta y el agente la aplica. Si Freesla no está abierto, si no contestas a tiempo o
//         si pulsas "En el terminal", no imprime nada y el agente pregunta en el terminal como siempre.
//
//  Los scripts se reescriben en cada arranque (así las actualizaciones de Freesla los actualizan), pero el comando que
//  queda en la configuración del agente no cambia: Codex exige aceptar cada hook nuevo o modificado con /hooks.
//

import Foundation

struct AgentHookInstaller {
    let kind: AgentKind
    /// Otro archivo en vez del del agente (los tests usan uno temporal para no tocar el de verdad).
    private let customSettingsURL: URL?

    init(kind: AgentKind, settingsURL: URL? = nil) {
        self.kind = kind
        self.customSettingsURL = settingsURL
    }

    /// Instaladores de todos los agentes, en el orden de `AgentKind`.
    static let all = AgentKind.allCases.map { AgentHookInstaller(kind: $0) }

    /// Archivo de configuración del agente donde van los hooks.
    var settingsURL: URL {
        if let customSettingsURL { return customSettingsURL }
        switch kind {
        case .claude: return URL.homeDirectory.appending(path: ".claude/settings.json")
        case .codex: return URL.homeDirectory.appending(path: ".codex/hooks.json")
        }
    }

    /// Eventos que hacen falta para seguir el estado. Claude avisa de que espera tu permiso con `Notification`;
    /// Codex no tiene ese evento, pero sí `PermissionRequest` justo antes de pedirlo.
    var statusEvents: [String] {
        switch kind {
        case .claude: ["UserPromptSubmit", "Stop", "Notification", "PostToolUse"]
        case .codex: ["UserPromptSubmit", "Stop", "PermissionRequest", "PostToolUse", "SessionEnd"]
        }
    }

    /// Codex no ejecuta hooks nuevos o modificados hasta que los aceptas dentro de Codex con /hooks.
    var needsTrustInAgent: Bool { kind == .codex }

    // MARK: - Estado

    var isConnected: Bool {
        guard let hooks = try? readHooks() else { return false }
        return statusEvents.allSatisfy { event in Self.entries(hooks, event).contains(where: Self.isStatusEntry) }
    }

    /// Añade o quita los hooks de estado. Quita también los que se pusieron a mano siguiendo el README
    /// (`…/Freesla/agent-events`), para que no lleguen los eventos dos veces.
    func setConnected(_ connect: Bool) throws {
        try update { hooks in
            for event in statusEvents {
                var list = Self.entries(hooks, event).filter { !Self.isStatusEntry($0) }
                if connect { list.append(Self.entry(command: "\(Self.eventCommand) \(kind.rawValue)", timeout: 10)) }
                hooks[event] = list.isEmpty ? nil : list
            }
        }
    }

    // MARK: - Permisos

    var answersPermissions: Bool {
        guard let hooks = try? readHooks() else { return false }
        return Self.entries(hooks, "PermissionRequest").contains(where: Self.isPermissionEntry)
    }

    func setAnswersPermissions(_ enable: Bool) throws {
        try update { hooks in
            var list = Self.entries(hooks, "PermissionRequest").filter { !Self.isPermissionEntry($0) }
            if enable {
                // Con un archivo de pruebas no se tocan los scripts de verdad.
                if customSettingsURL == nil {
                    Self.writeScripts(waitSeconds: UserDefaults.standard.value(Setting.permissionWaitSeconds))
                }
                list.append(Self.entry(command: "\(Self.permissionCommand) \(kind.rawValue)", timeout: Self.permissionTimeout))
            }
            hooks["PermissionRequest"] = list.isEmpty ? nil : list
        }
    }

    // MARK: - Lectura y escritura del archivo del agente

    enum InstallError: LocalizedError {
        case unreadableSettings(URL)

        var errorDescription: String? {
            switch self {
            case .unreadableSettings(let url):
                String(localized: "No se pudo leer \((url.path as NSString).abbreviatingWithTildeInPath) (¿tiene un error de sintaxis?). No se ha modificado.")
            }
        }
    }

    private func readHooks() throws -> [String: Any] {
        try readSettings()["hooks"] as? [String: Any] ?? [:]
    }

    /// Un archivo que no existe es válido (vacío); uno que existe pero no se puede interpretar, no.
    private func readSettings() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: settingsURL.path) else { return [:] }
        guard let data = try? Data(contentsOf: settingsURL),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw InstallError.unreadableSettings(settingsURL)
        }
        return object
    }

    /// Modifica solo `hooks` y deja el resto del archivo como estaba. La primera vez guarda una copia
    /// (`<archivo>.freesla-backup`). `inout` es como `ref` en C#: el cierre modifica el diccionario que le pasamos.
    private func update(_ change: (inout [String: Any]) -> Void) throws {
        var settings = try readSettings()
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        change(&hooks)
        settings["hooks"] = hooks.isEmpty ? nil : hooks

        let fileManager = FileManager.default
        let backup = settingsURL.appendingPathExtension("freesla-backup")
        if fileManager.fileExists(atPath: settingsURL.path), !fileManager.fileExists(atPath: backup.path) {
            try? fileManager.copyItem(at: settingsURL, to: backup)
        }
        try fileManager.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: settingsURL, options: .atomic)
    }

    private static func entries(_ hooks: [String: Any], _ event: String) -> [[String: Any]] {
        hooks[event] as? [[String: Any]] ?? []
    }

    private static func entry(command: String, timeout: Int) -> [String: Any] {
        ["matcher": "*", "hooks": [["type": "command", "command": command, "timeout": timeout]]]
    }

    nonisolated private static func commands(of entry: [String: Any]) -> [String] {
        (entry["hooks"] as? [[String: Any]] ?? []).compactMap { $0["command"] as? String }
    }

    /// Nuestro hook de estado, o uno puesto a mano según el README de versiones anteriores.
    nonisolated private static func isStatusEntry(_ entry: [String: Any]) -> Bool {
        commands(of: entry).contains { $0.contains("Freesla/hooks/agent-event.sh") || $0.contains("Freesla/agent-events") }
    }

    nonisolated private static func isPermissionEntry(_ entry: [String: Any]) -> Bool {
        commands(of: entry).contains { $0.contains("Freesla/hooks/permission-hook.sh") }
    }

    // MARK: - Scripts

    private static let support = URL.applicationSupportDirectory.appending(path: "Freesla", directoryHint: .isDirectory)
    private static let eventScriptURL = support.appending(path: "hooks/agent-event.sh")
    private static let permissionScriptURL = support.appending(path: "hooks/permission-hook.sh")
    private static let waitURL = support.appending(path: "permission-wait")

    /// Con `$HOME` y entre comillas: la ruta lleva un espacio ("Application Support").
    private static let eventCommand = "\"$HOME/Library/Application Support/Freesla/hooks/agent-event.sh\""
    private static let permissionCommand = "\"$HOME/Library/Application Support/Freesla/hooks/permission-hook.sh\""
    /// Tiempo máximo que el agente deja correr el hook de permisos; mayor que el máximo de espera configurable (90 s).
    private static let permissionTimeout = 120

    /// Guarda el evento que llega por stdin. Se escribe a un temporal y se renombra: Freesla nunca lee uno a medias.
    /// `FREESLA_DIR` permite probarlo con otra carpeta sin tocar la de verdad.
    private static let eventScript = #"""
    #!/bin/bash
    # Freesla: guarda cada evento de un agente de código para mostrar su estado en la isla. Lo genera Freesla; no lo edites.
    # Si Freesla no está abierta, no se guarda nada: así no se acumulan archivos si se borró la app sin desinstalarla.
    pgrep -x Freesla >/dev/null 2>&1 || exit 0
    agent="${1:-claude}"
    case "$agent" in ''|*[!a-z]*) agent=claude ;; esac
    dir="${FREESLA_DIR:-$HOME/Library/Application Support/Freesla}/agent-events"
    mkdir -p "$dir"
    file="$dir/$agent-$(date +%s)-$$-$RANDOM"
    cat > "$file.tmp" && mv "$file.tmp" "$file.json"
    exit 0
    """#

    private static let permissionScript = #"""
    #!/bin/bash
    # Freesla: contestar los permisos de los agentes de código desde la isla. Lo genera Freesla en cada arranque; no lo edites.
    base="${FREESLA_DIR:-$HOME/Library/Application Support/Freesla}"
    agent="${1:-claude}"
    case "$agent" in ''|*[!a-z]*) agent=claude ;; esac

    # Si Freesla no está abierto, no hacemos nada: el agente pregunta en el terminal como siempre.
    pgrep -x Freesla >/dev/null 2>&1 || exit 0

    input=$(cat)

    # Estas herramientas de Claude Code piden una decisión del usuario (una pregunta, aprobar un plan): contestarlas
    # desde aquí las saltaría sin que las vieras. Se dejan siempre para el terminal.
    tool=$(printf '%s' "$input" | grep -o '"tool_name"[[:space:]]*:[[:space:]]*"[^"]*"' | head -1 | sed 's/.*"\([^"]*\)"$/\1/')
    case "$tool" in AskUserQuestion|ExitPlanMode) exit 0 ;; esac

    req="$base/permission-requests"
    res="$base/permission-responses"
    mkdir -p "$req" "$res"

    wait=$(cat "$base/permission-wait" 2>/dev/null)
    case "$wait" in ''|*[!0-9]*) wait=30 ;; esac

    id="$agent-$(date +%s)-$$-$RANDOM"
    printf '%s' "$input" > "$req/$id.tmp" && mv "$req/$id.tmp" "$req/$id.json"

    # Al salir (también si el agente nos mata porque contestaste en el terminal) se borra la petición:
    # así Freesla sabe que ya no hay nada que contestar.
    trap 'rm -f "$req/$id.json" "$req/$id.tmp" "$res/$id.json"' EXIT
    trap 'exit 0' HUP INT TERM

    n=0
    max=$((wait * 5))
    while [ "$n" -lt "$max" ]; do
      if [ -f "$res/$id.json" ]; then
        [ -s "$res/$id.json" ] && cat "$res/$id.json"   # vacío = "decídelo en el terminal"
        exit 0
      fi
      if [ $((n % 25)) -eq 24 ]; then pgrep -x Freesla >/dev/null 2>&1 || exit 0; fi   # Freesla se cerró
      sleep 0.2
      n=$((n + 1))
    done
    exit 0
    """#

    /// Escribe los scripts (solo si cambiaron) y el tiempo de espera. Idempotente; se llama en cada arranque.
    static func writeScripts(waitSeconds: Int) {
        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: eventScriptURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Los literales multilínea de Swift quitan la sangría hasta el delimitador de cierre.
        for (url, script) in [(eventScriptURL, eventScript), (permissionScriptURL, permissionScript)]
        where (try? String(contentsOf: url, encoding: .utf8)) != script {
            try? script.write(to: url, atomically: true, encoding: .utf8)
            try? fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }
        writeWait(seconds: waitSeconds)
    }

    static func writeWait(seconds: Int) {
        try? String(seconds).write(to: waitURL, atomically: true, encoding: .utf8)
    }
}
