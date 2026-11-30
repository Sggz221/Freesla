//
//  IslandModel.swift
//  Freesla
//
//  Estado de la isla (expandida o no, qué página) y acceso a los servicios.
//  Las vistas lo reciben con `.environment(model)` y lo leen con `@Environment(IslandModel.self)`
//  (parecido a la inyección de dependencias de .NET, pero por el árbol de vistas).
//

import SwiftUI

enum IslandPage {
    case home
    case usage
    case permission
}

/// Qué se ve en la franja inferior de la pantalla principal.
enum BottomTab {
    case shelf
    case clipboard
    case timer
}

@Observable
final class IslandModel {
    let nowPlaying: NowPlayingService
    let usage: ClaudeUsageService
    let stats: ClaudeLogStats
    let agent: AgentEventWatcher
    let shelf: ShelfStore
    let battery: BatteryService
    let bluetooth: BluetoothBatteryService
    let clipboard: ClipboardStore
    let timer: TimerService
    let permission: PermissionService

    var notchSize = CGSize(width: 190, height: 32)
    /// false en monitores sin notch: ahí no hay cámara que tape el centro, así que mostramos la hora.
    var hasNotch = true
    private(set) var isExpanded = false
    var page: IslandPage = .home
    var bottomTab: BottomTab = .shelf
    var isDropTargeted = false

    /// Radio de los "hombros" cóncavos de arriba, que funden la isla con el borde de la pantalla.
    static let shoulderMax: CGFloat = 10
    static let homeSize = CGSize(width: 580, height: 232)
    static let usageSize = CGSize(width: 580, height: 330)
    static let permissionSize = CGSize(width: 580, height: 250)
    /// Tamaño fijo del panel: cabe la isla más grande con margen para el rebote del spring.
    static let panelSize = CGSize(width: 580 + 2 * shoulderMax + 60, height: 330 + 40)

    init(nowPlaying: NowPlayingService, usage: ClaudeUsageService, stats: ClaudeLogStats,
         agent: AgentEventWatcher, shelf: ShelfStore, battery: BatteryService, bluetooth: BluetoothBatteryService, clipboard: ClipboardStore, timer: TimerService,
         permission: PermissionService) {
        self.nowPlaying = nowPlaying
        self.usage = usage
        self.stats = stats
        self.agent = agent
        self.shelf = shelf
        self.battery = battery
        self.bluetooth = bluetooth
        self.clipboard = clipboard
        self.timer = timer
        self.permission = permission
    }

    /// Ancho de cada "oreja" que asoma a los lados del notch cuando está contraída. Las dos miden lo mismo
    /// para que el notch quede centrado; si hay música y temporizador a la vez, la izquierda necesita más.
    var earWidth: CGFloat { notchSize.height + 12 + (showsMusicEar && showsTimerEar ? 22 : 0) }
    /// Solo hay "oreja" cuando hay algo que contar: un reproductor con canción (sonando o en pausa; las barras
    /// quedan quietas) o el agente activo/terminando. Así la isla no se encoge ni se mueve al pausar.
    /// Sin reproductor, se encoge al tamaño del notch para no tapar el menú de las apps.
    var showsMusicEar: Bool { nowPlaying.info != nil }
    var showsAgentEar: Bool { agent.activity != .idle || agent.justFinished || permission.current != nil }
    /// Temporizador en marcha, en pausa o recién terminado (si el usuario no lo ha desactivado en ajustes).
    var showsTimerEar: Bool { timer.isActive && UserDefaults.standard.value(Setting.showTimer) }
    var hasEars: Bool { showsMusicEar || showsAgentEar || showsTimerEar }

    /// Radio de los "hombros" de arriba. En un Mac con notch y sin orejas es 0: la isla mide exactamente
    /// lo mismo que el notch y queda oculta tras él, sin asomar por los lados.
    var shoulder: CGFloat { !isExpanded && hasNotch && !hasEars ? 0 : Self.shoulderMax }

    var collapsedSize: CGSize {
        return CGSize(width: notchSize.width + (hasEars ? earWidth * 2 : 0), height: notchSize.height)
    }
    /// Una petición de permiso pendiente manda sobre la página elegida; al contestarla se vuelve a ella.
    var activePage: IslandPage { permission.current != nil ? .permission : page }
    var expandedSize: CGSize {
        switch activePage {
        case .home: Self.homeSize
        case .usage: Self.usageSize
        case .permission: Self.permissionSize
        }
    }
    /// Tamaño del cuerpo de la isla (sin contar los hombros).
    var currentSize: CGSize { isExpanded ? expandedSize : collapsedSize }

    func expand() {
        guard !isExpanded else { return }
        isExpanded = true
        bluetooth.refresh() // niveles al día justo al abrir
    }

    func collapse() {
        guard isExpanded else { return }
        isExpanded = false
        page = .home
    }
}
