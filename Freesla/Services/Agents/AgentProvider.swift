//
//  AgentProvider.swift
//  Freesla
//
//  Lo que cambia de un agente de código a otro: de dónde salen su uso (ventanas de la suscripción, tokens) y su
//  plan, y si está instalado en este Mac. El estado de las sesiones y los permisos son comunes (ver `AgentKind`).
//  Los tipos del uso son comunes a todos (ver AgentUsage.swift), así que una sola vista los muestra para cualquiera.
//
//  Es un protocolo (como una interfaz de C#). Las vistas lo usan como `any AgentProvider`, sin saber qué agente
//  hay detrás. Como cada proveedor es un objeto `@Observable`, SwiftUI sigue repintando al cambiar el uso
//  aunque se lea a través del protocolo.
//

import Foundation

protocol AgentProvider: AnyObject {
    var kind: AgentKind { get }
    /// Límites de la suscripción, de la ventana más corta a la más larga. Dependen del plan; vacío si no se sabe.
    var windows: [UsageWindow] { get }
    /// Tokens por día y de la sesión actual, de los logs locales; nil hasta la primera lectura.
    var stats: UsageSnapshot? { get }
    /// Nombre del plan para mostrar ("Max", "Gratuito"…), si se conoce.
    var plan: String? { get }
    /// Texto corto si la última lectura del uso falló.
    var usageProblem: String? { get }
    /// true si el agente está instalado en este Mac (existe su carpeta de configuración).
    var isAvailable: Bool { get }

    func start()
    /// Deja de releer los logs locales (pantalla apagada) o los retoma.
    func setPaused(_ paused: Bool)
    /// Vuelve a leer el uso. Sin `force`, cada proveedor limita la frecuencia (se llama al terminar cada tarea).
    func refreshUsage(force: Bool)
}

extension AgentProvider {
    /// La ventana más corta: la que más se mueve, y la que se ve en el anillo de la oreja.
    var shortestWindow: UsageWindow? { windows.first }
}

/// Claude Code: el uso sale del mismo endpoint que su comando /usage, y las estadísticas de tokens de sus logs.
@Observable
final class ClaudeProvider: AgentProvider {
    let kind = AgentKind.claude
    let usage = ClaudeUsageService()
    let logStats = ClaudeLogStats()

    var windows: [UsageWindow] { usage.windows }
    var stats: UsageSnapshot? { logStats.snapshot }
    var plan: String? { AgentPlan.displayName(usage.plan) }
    var usageProblem: String? { usage.problem }
    var isAvailable: Bool { FileManager.default.fileExists(atPath: URL.homeDirectory.appending(path: ".claude").path) }

    func start() {
        usage.start()
        logStats.start()
    }

    func setPaused(_ paused: Bool) {
        paused ? logStats.stop() : logStats.start()
    }

    func refreshUsage(force: Bool) {
        usage.refresh(force: force)
        logStats.refresh()
    }
}
