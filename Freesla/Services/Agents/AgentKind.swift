//
//  AgentKind.swift
//  Freesla
//
//  Agentes de código que Freesla sabe seguir.
//
//  Claude Code y Codex CLI usan el mismo sistema de hooks (mismos eventos, mismos campos, mismo formato de
//  respuesta para los permisos), así que el estado y los permisos se resuelven igual para todos en
//  `AgentEventWatcher` y `PermissionService`. Lo que cambia de un agente a otro está en su `AgentProvider`
//  (uso de la suscripción) y en su `AgentHookInstaller` (dónde y qué hooks instalar).
//
//  Para añadir un agente: un `case` aquí, completar los `switch` (el compilador avisa de cada uno que falte)
//  y crear su proveedor en `AppDelegate`.
//

import Foundation

nonisolated enum AgentKind: String, CaseIterable, Identifiable, Sendable {
    case claude
    case codex

    var id: Self { self }

    var displayName: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        }
    }

    /// De qué agente es un archivo que dejó un hook (evento o permiso). Los scripts de Freesla ponen el agente
    /// delante del nombre ("codex-1733…json"). Los que no llevan prefijo son de Claude: así se escribían
    /// antes de la 0.6, y así los siguen escribiendo los hooks puestos a mano siguiendo el README.
    static func from(fileName: String) -> AgentKind {
        let prefix = fileName.split(separator: "-", maxSplits: 1).first.map(String.init) ?? ""
        return AgentKind(rawValue: prefix) ?? .claude
    }
}
