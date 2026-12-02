//
//  AgentHookInstallerTests.swift
//  FreeslaTests
//
//  El instalador edita el archivo de configuración del agente (p. ej. ~/.claude/settings.json), que tiene más
//  ajustes del usuario: lo importante es que nunca los pierda. Cada test usa un archivo temporal.
//

import Foundation
import Testing
@testable import Freesla

// `@MainActor`: el código de la app está aislado en el hilo principal por defecto (SWIFT_DEFAULT_ACTOR_ISOLATION);
// el target de tests no, así que se lo indicamos a la suite.
@MainActor
struct AgentHookInstallerTests {
    /// Configuración de ejemplo con ajustes y un hook propios del usuario.
    private static let userSettings: [String: Any] = [
        "model": "opus",
        "permissions": ["allow": ["Bash(git status)"]],
        "hooks": [
            "Stop": [["matcher": "*", "hooks": [["type": "command", "command": "say listo"]]]],
        ],
    ]

    private func commands(_ settings: [String: Any], _ event: String) -> [String] {
        let hooks = settings["hooks"] as? [String: Any] ?? [:]
        let entries = hooks[event] as? [[String: Any]] ?? []
        return entries.flatMap { ($0["hooks"] as? [[String: Any]] ?? []).compactMap { $0["command"] as? String } }
    }

    @Test func connectingKeepsTheUserSettingsAndHooks() throws {
        let dir = try TemporaryDirectory()
        let url = dir.file("settings.json")
        try writeJSON(Self.userSettings, to: url)
        let installer = AgentHookInstaller(kind: .claude, settingsURL: url)

        try installer.setConnected(true)

        let settings = try readJSON(url)
        #expect(settings["model"] as? String == "opus")
        #expect((settings["permissions"] as? [String: Any])?["allow"] as? [String] == ["Bash(git status)"])
        let stop = commands(settings, "Stop")
        #expect(stop.contains("say listo"))
        #expect(stop.contains { $0.contains("agent-event.sh") && $0.hasSuffix(" claude") })
        #expect(installer.isConnected)
    }

    @Test func connectingTwiceDoesNotDuplicateHooks() throws {
        let dir = try TemporaryDirectory()
        let url = dir.file("settings.json")
        let installer = AgentHookInstaller(kind: .claude, settingsURL: url)

        try installer.setConnected(true)
        try installer.setConnected(true)

        for event in installer.statusEvents {
            #expect(commands(try readJSON(url), event).count == 1, "evento \(event)")
        }
    }

    @Test func disconnectingRemovesOnlyFreeslaHooks() throws {
        let dir = try TemporaryDirectory()
        let url = dir.file("settings.json")
        try writeJSON(Self.userSettings, to: url)
        let installer = AgentHookInstaller(kind: .claude, settingsURL: url)

        try installer.setConnected(true)
        try installer.setConnected(false)

        let settings = try readJSON(url)
        #expect(commands(settings, "Stop") == ["say listo"])
        // Los eventos que solo tenían nuestro hook desaparecen en vez de quedarse como listas vacías.
        #expect((settings["hooks"] as? [String: Any])?["UserPromptSubmit"] == nil)
        #expect(!installer.isConnected)
    }

    @Test func disconnectingTheOnlyHooksRemovesTheHooksKey() throws {
        let dir = try TemporaryDirectory()
        let url = dir.file("settings.json")
        try writeJSON(["model": "opus"], to: url)
        let installer = AgentHookInstaller(kind: .claude, settingsURL: url)

        try installer.setConnected(true)
        try installer.setConnected(false)

        let settings = try readJSON(url)
        #expect(settings["hooks"] == nil)
        #expect(settings["model"] as? String == "opus")
    }

    @Test func backupKeepsTheOriginalFileAndIsWrittenOnlyOnce() throws {
        let dir = try TemporaryDirectory()
        let url = dir.file("settings.json")
        try writeJSON(Self.userSettings, to: url)
        let original = try Data(contentsOf: url)
        let installer = AgentHookInstaller(kind: .claude, settingsURL: url)

        try installer.setConnected(true)
        try installer.setConnected(false)
        try installer.setConnected(true)

        let backup = url.appendingPathExtension("freesla-backup")
        #expect(try Data(contentsOf: backup) == original)
    }

    @Test func missingFileIsCreatedWithoutBackup() throws {
        let dir = try TemporaryDirectory()
        let url = dir.file("nueva/hooks.json")
        let installer = AgentHookInstaller(kind: .codex, settingsURL: url)

        try installer.setConnected(true)

        #expect(installer.isConnected)
        #expect(!FileManager.default.fileExists(atPath: url.appendingPathExtension("freesla-backup").path))
    }

    @Test func invalidJSONIsNotTouched() throws {
        let dir = try TemporaryDirectory()
        let url = dir.file("settings.json")
        let broken = Data(#"{ "model": "opus""#.utf8) // sin cerrar: JSON no válido
        try broken.write(to: url)
        let installer = AgentHookInstaller(kind: .claude, settingsURL: url)

        #expect(throws: AgentHookInstaller.InstallError.self) { try installer.setConnected(true) }
        #expect(try Data(contentsOf: url) == broken)
        #expect(!installer.isConnected)
    }

    @Test func legacyManualHookIsReplacedNotDuplicated() throws {
        let dir = try TemporaryDirectory()
        let url = dir.file("settings.json")
        // Hook puesto a mano siguiendo el README de versiones anteriores.
        let legacy = #"cat > "$HOME/Library/Application Support/Freesla/agent-events/$(date +%s).json""#
        try writeJSON(["hooks": ["Stop": [["matcher": "*", "hooks": [["type": "command", "command": legacy]]]]]], to: url)
        let installer = AgentHookInstaller(kind: .claude, settingsURL: url)

        try installer.setConnected(true)

        let stop = commands(try readJSON(url), "Stop")
        #expect(stop.count == 1)
        #expect(!stop.contains(legacy))
    }

    /// En Codex, `PermissionRequest` lleva a la vez el hook de estado y el de permisos: quitar uno no debe quitar el otro.
    @Test func codexStatusAndPermissionHooksAreIndependent() throws {
        let dir = try TemporaryDirectory()
        let url = dir.file("hooks.json")
        let installer = AgentHookInstaller(kind: .codex, settingsURL: url)

        try installer.setConnected(true)
        try installer.setAnswersPermissions(true)
        #expect(commands(try readJSON(url), "PermissionRequest").count == 2)

        try installer.setAnswersPermissions(false)
        #expect(installer.isConnected)
        #expect(!installer.answersPermissions)

        try installer.setAnswersPermissions(true)
        try installer.setConnected(false)
        #expect(installer.answersPermissions)
        #expect(!installer.isConnected)
    }
}
