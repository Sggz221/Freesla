//
//  IslandModel.swift
//  Freesla
//
//  Estado de la isla (expandida o no, qué categoría) y acceso a los servicios.
//  Las vistas lo reciben con `.environment(model)` y lo leen con `@Environment(IslandModel.self)`
//  (parecido a la inyección de dependencias de .NET, pero por el árbol de vistas).
//

import SwiftUI

/// Lo que ocupa la isla expandida: una categoría (con su barra de navegación) o, por encima de todo,
/// una petición de permiso de Claude Code. Los `case` pueden llevar datos, como un discriminated union.
enum IslandPage: Equatable {
    case category(IslandCategory)
    case permission
}

@Observable
final class IslandModel {
    let nowPlaying: NowPlayingService
    /// Proveedores de los agentes de código (uso de cada uno). El estado de las sesiones está en `agent`.
    let claude: ClaudeProvider
    let codex: CodexProvider
    let agent: AgentEventWatcher
    let shelf: ShelfStore
    let battery: BatteryService
    let bluetooth: BluetoothBatteryService
    let clipboard: ClipboardStore
    let timer: TimerService
    let permission: PermissionService
    let system: SystemMonitorService
    let keepAwake: KeepAwakeService

    var notchSize = CGSize(width: 190, height: 32)
    /// false en monitores sin notch: ahí no hay cámara que tape el centro, así que mostramos la hora.
    var hasNotch = true
    private(set) var isExpanded = false
    /// Categoría elegida en la barra. Se conserva al contraer: al volver a abrir sigues donde estabas.
    var category: IslandCategory = .media
    var filesTab: FilesTab = .shelf
    var agentsTab: AgentsTab = .sessions
    var isDropTargeted = false
    /// Candado de la cabecera: la isla no se cierra al sacar el ratón. Se quita con el propio candado
    /// o cerrando la isla a mano (atajo global o menú), y no sobrevive a un cierre.
    var isLocked = false

    /// Radio de los "hombros" cóncavos de arriba, que funden la isla con el borde de la pantalla.
    static let shoulderMax: CGFloat = 10
    /// Ancho de la isla expandida, común a todas las categorías (el alto lo da cada una).
    static let expandedWidth: CGFloat = 580
    static let permissionSize = CGSize(width: expandedWidth, height: 250)
    /// Márgenes de la isla expandida: entre la fila del notch y el contenido, y bajo el contenido
    /// (deja sitio a las esquinas redondeadas de abajo para que no recorten nada).
    static let headerSpacing: CGFloat = 10
    static let bottomPadding: CGFloat = 16
    /// Tamaño fijo del panel: cabe la isla más grande (con un notch de hasta ~44 pt) y margen para el rebote del spring.
    static let panelSize = CGSize(width: expandedWidth + 2 * shoulderMax + 60,
                                  height: max(IslandCategory.maxContentHeight + 44 + headerSpacing + bottomPadding,
                                              permissionSize.height) + 40)

    init(nowPlaying: NowPlayingService, claude: ClaudeProvider, codex: CodexProvider,
         agent: AgentEventWatcher, shelf: ShelfStore, battery: BatteryService, bluetooth: BluetoothBatteryService, clipboard: ClipboardStore, timer: TimerService,
         permission: PermissionService, system: SystemMonitorService, keepAwake: KeepAwakeService) {
        self.nowPlaying = nowPlaying
        self.claude = claude
        self.codex = codex
        self.agent = agent
        self.shelf = shelf
        self.battery = battery
        self.bluetooth = bluetooth
        self.clipboard = clipboard
        self.timer = timer
        self.permission = permission
        self.system = system
        self.keepAwake = keepAwake
    }

    /// Proveedor de un agente. `any AgentProvider` es un valor de "algún tipo que cumple el protocolo",
    /// como una variable de tipo interfaz en C#.
    func provider(_ kind: AgentKind) -> any AgentProvider {
        switch kind {
        case .claude: claude
        case .codex: codex
        }
    }

    /// Agentes que se muestran: Claude Code siempre (como hasta ahora) y los demás si están instalados en este Mac.
    var visibleAgents: [AgentKind] {
        AgentKind.allCases.filter { $0 == .claude || provider($0).isAvailable }
    }

    /// Ancho de cada "oreja" que asoma a los lados del notch cuando está contraída. Las dos miden lo mismo
    /// para que el notch quede centrado; con portada, y más aún con portada y temporizador a la vez,
    /// la izquierda necesita más sitio.
    /// La derecha crece con las sesiones de agentes en marcha (hasta dos insignias y "+N").
    var earWidth: CGFloat {
        var left = notchSize.height + 12
        if showsMusicEar && nowPlaying.info?.artwork != nil { left += notchSize.height - 12 + 5 }
        if showsMusicEar && showsTimerEar { left += 22 }
        let right = showsAgentEar ? AgentEar.width(active: agent.activeCount, notchHeight: notchSize.height) : 0
        return max(left, right)
    }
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
    /// La categoría que se ve: la elegida, salvo que el usuario la haya desactivado en ajustes.
    var activeCategory: IslandCategory {
        category.isEnabled ? category : IslandCategory.enabledCases.first ?? .media
    }
    /// Una petición de permiso pendiente manda sobre la categoría elegida; al contestarla se vuelve a ella.
    var activePage: IslandPage { permission.current != nil ? .permission : .category(activeCategory) }
    var expandedSize: CGSize {
        switch activePage {
        case .category(let category):
            // Lo que pida el contenido, pero nunca menos que la barra de categorías (si no, se corta).
            let rail = CategoryRail.height(for: IslandCategory.enabledCases.count)
            let content = max(category.contentHeight, rail)
            return CGSize(width: Self.expandedWidth,
                          height: notchSize.height + Self.headerSpacing + content + Self.bottomPadding)
        case .permission: return Self.permissionSize
        }
    }
    /// Tamaño del cuerpo de la isla (sin contar los hombros).
    var currentSize: CGSize { isExpanded ? expandedSize : collapsedSize }

    func expand() {
        guard !isExpanded else { return }
        isExpanded = true
        bluetooth.refresh() // niveles al día justo al abrir
        system.setLive(true) // mide ya y pasa a muestrear cada segundo
    }

    func collapse() {
        guard isExpanded else { return }
        isExpanded = false
        isLocked = false
        system.setLive(false) // cerrada nadie mira las gráficas: cada 5 s basta
    }
}
