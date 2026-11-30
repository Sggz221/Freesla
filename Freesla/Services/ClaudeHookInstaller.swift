//
//  ClaudeHookInstaller.swift
//  Freesla
//
//  Instala (y quita) el hook `PermissionRequest` de Claude Code, que permite contestar los permisos desde la isla.
//
//  Cómo funciona de punta a punta:
//    1. Claude Code va a pedir un permiso y ejecuta el script `permission-hook.sh` pasándole la petición por stdin.
//    2. El script la deja en `permission-requests/` y espera a que aparezca la respuesta en `permission-responses/`.
//    3. Freesla (PermissionService) ve la petición, abre la isla y, al pulsar un botón, escribe la respuesta.
//    4. El script imprime esa respuesta y Claude Code la aplica. Si Freesla no está abierto, si no contestas a tiempo o
//       si pulsas "En el terminal", el script no imprime nada y Claude Code te pregunta en el terminal como siempre.
//

import Foundation

enum ClaudeHookInstaller {
    private static let support = URL.applicationSupportDirectory.appending(path: "Freesla", directoryHint: .isDirectory)
    static let scriptURL = support.appending(path: "hooks/permission-hook.sh")
    private static let waitURL = support.appending(path: "permission-wait")
    static let settingsURL = URL.homeDirectory.appending(path: ".claude/settings.json")

    /// Con `$HOME` y entre comillas, como los demás hooks de Freesla: la ruta lleva un espacio ("Application Support").
    private static let command = "\"$HOME/Library/Application Support/Freesla/hooks/permission-hook.sh\""
    /// Para reconocer nuestra entrada en settings.json sin tocar las demás.
    private static let marker = "Freesla/hooks/permission-hook.sh"
    /// Tiempo máximo que Claude Code deja correr el hook; mayor que el máximo de espera configurable (90 s).
    private static let hookTimeout = 120

    // MARK: - Script

    /// Se reescribe en cada arranque, así las actualizaciones de Freesla actualizan el script.
    /// `FREESLA_DIR` permite probarlo con otra carpeta sin tocar la de verdad.
    private static let script = #"""
    #!/bin/bash
    # Freesla: contestar los permisos de Claude Code desde la isla. Lo genera Freesla en cada arranque; no lo edites.
    base="${FREESLA_DIR:-$HOME/Library/Application Support/Freesla}"

    # Si Freesla no está abierto, no hacemos nada: Claude Code pregunta en el terminal como siempre.
    pgrep -x Freesla >/dev/null 2>&1 || exit 0

    input=$(cat)

    # Estas herramientas piden una decisión del usuario (una pregunta, aprobar un plan): contestarlas desde aquí
    # las saltaría sin que las vieras. Se dejan siempre para el terminal.
    tool=$(printf '%s' "$input" | grep -o '"tool_name"[[:space:]]*:[[:space:]]*"[^"]*"' | head -1 | sed 's/.*"\([^"]*\)"$/\1/')
    case "$tool" in AskUserQuestion|ExitPlanMode) exit 0 ;; esac

    req="$base/permission-requests"
    res="$base/permission-responses"
    mkdir -p "$req" "$res"

    wait=$(cat "$base/permission-wait" 2>/dev/null)
    case "$wait" in ''|*[!0-9]*) wait=30 ;; esac

    id="$(date +%s)-$$-$RANDOM"
    printf '%s' "$input" > "$req/$id.tmp" && mv "$req/$id.tmp" "$req/$id.json"

    # Al salir (también si Claude Code nos mata porque contestaste en el terminal) se borra la petición:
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

    /// Escribe el script y el tiempo de espera. Idempotente.
    static func writeScript(waitSeconds: Int) {
        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: scriptURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        // `script` está indentado 4 espacios por el literal multilínea de Swift; el delimitador de cierre ya los quita.
        if (try? String(contentsOf: scriptURL, encoding: .utf8)) != script {
            try? script.write(to: scriptURL, atomically: true, encoding: .utf8)
            try? fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
        }
        writeWait(seconds: waitSeconds)
    }

    static func writeWait(seconds: Int) {
        try? String(seconds).write(to: waitURL, atomically: true, encoding: .utf8)
    }

    // MARK: - settings.json

    enum InstallError: LocalizedError {
        case unreadableSettings

        var errorDescription: String? {
            "No se pudo leer ~/.claude/settings.json (¿tiene un error de sintaxis?). No se ha modificado."
        }
    }

    static var isInstalled: Bool {
        guard let settings = try? readSettings(),
              let hooks = settings["hooks"] as? [String: Any],
              let entries = hooks["PermissionRequest"] as? [[String: Any]] else { return false }
        return entries.contains(where: isOurs)
    }

    /// Añade o quita nuestra entrada de `hooks.PermissionRequest`, sin tocar el resto del archivo.
    /// La primera vez deja una copia en `settings.json.freesla-backup`.
    static func setInstalled(_ install: Bool) throws {
        var settings = try readSettings()
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        var entries = (hooks["PermissionRequest"] as? [[String: Any]] ?? []).filter { !isOurs($0) }

        if install {
            entries.append([
                "matcher": "*",
                "hooks": [["type": "command", "command": command, "timeout": hookTimeout]],
            ])
        }
        if entries.isEmpty { hooks["PermissionRequest"] = nil } else { hooks["PermissionRequest"] = entries }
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

    private static func isOurs(_ entry: [String: Any]) -> Bool {
        (entry["hooks"] as? [[String: Any]] ?? []).contains { ($0["command"] as? String)?.contains(marker) == true }
    }

    /// Un settings.json que no existe es válido (vacío); uno que existe pero no se puede interpretar, no.
    private static func readSettings() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: settingsURL.path) else { return [:] }
        guard let data = try? Data(contentsOf: settingsURL),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw InstallError.unreadableSettings
        }
        return object
    }
}
