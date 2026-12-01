//
//  AgentProvider.swift
//  Freesla
//
//  Lo que cambia de un agente de código a otro: de dónde sale su uso (ventana de 5 h y semanal) y si está
//  instalado en este Mac. El estado de las sesiones y los permisos son comunes (ver `AgentKind`).
//
//  Es un protocolo (como una interfaz de C#). Las vistas lo usan como `any AgentProvider`, sin saber qué agente
//  hay detrás. Como cada proveedor es un objeto `@Observable`, SwiftUI sigue repintando al cambiar el uso
//  aunque se lea a través del protocolo.
//

import Foundation

protocol AgentProvider: AnyObject {
    var kind: AgentKind { get }
    /// Uso de la ventana de 5 h y de la semanal; nil si aún no se sabe o el agente no lo da.
    var fiveHour: UsageWindow? { get }
    var sevenDay: UsageWindow? { get }
    /// Texto corto si la última lectura del uso falló.
    var usageProblem: String? { get }
    /// true si el agente está instalado en este Mac (existe su carpeta de configuración).
    var isAvailable: Bool { get }

    func start()
    /// Vuelve a leer el uso. Sin `force`, cada proveedor limita la frecuencia (se llama al terminar cada tarea).
    func refreshUsage(force: Bool)
}

/// Claude Code: el uso sale del mismo endpoint que su comando /usage, y las estadísticas de tokens de sus logs.
@Observable
final class ClaudeProvider: AgentProvider {
    let kind = AgentKind.claude
    let usage = ClaudeUsageService()
    let stats = ClaudeLogStats()

    var fiveHour: UsageWindow? { usage.fiveHour }
    var sevenDay: UsageWindow? { usage.sevenDay }
    var usageProblem: String? { usage.problem }
    var isAvailable: Bool { FileManager.default.fileExists(atPath: URL.homeDirectory.appending(path: ".claude").path) }

    func start() {
        usage.start()
        stats.start()
    }

    func refreshUsage(force: Bool) {
        usage.refresh(force: force)
        stats.refresh()
    }
}
