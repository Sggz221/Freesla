//
//  IslandCategory.swift
//  Freesla
//
//  Categorías de la isla expandida. Cada una agrupa funciones afines (no hay una por función),
//  y la barra lateral (`CategoryRail`) cambia entre ellas.
//
//  Para añadir una función: métela en la vista de la categoría que encaje (Categories/…).
//  Para añadir una categoría: un `case` aquí, rellenar los `switch` de abajo y su vista en
//  `ExpandedIslandView.content`. El compilador avisa de cada `switch` que falte (como un enum en C#
//  con el análisis de exhaustividad activado, pero aquí es obligatorio).
//

import SwiftUI

enum IslandCategory: String, CaseIterable, Identifiable {
    /// Música (más adelante: volumen, salida de audio…).
    case media
    /// Estante de archivos, AirDrop y portapapeles.
    case files
    /// Utilidades del día a día: temporizador (más adelante: calendario, notas…).
    case tools
    /// Estado del Mac: gráficas en tiempo real de CPU, GPU, memoria y red.
    case system
    /// Agentes de IA: uso y sesiones de Claude Code.
    case agents

    var id: Self { self }

    var title: String {
        switch self {
        case .media: String(localized: "Música")
        case .files: String(localized: "Archivos")
        case .tools: String(localized: "Herramientas")
        case .system: String(localized: "Sistema")
        case .agents: String(localized: "Agentes")
        }
    }

    var systemImage: String {
        switch self {
        case .media: "music.note"
        case .files: "tray.full.fill"
        case .tools: "timer"
        case .system: "cpu"
        case .agents: "sparkles"
        }
    }

    /// Alto mínimo que necesita el contenido de la categoría (sin la fila del notch ni los márgenes).
    /// El alto final lo calcula `IslandModel.expandedSize`: nunca es menor que la barra de categorías.
    var contentHeight: CGFloat {
        switch self {
        case .media: 120
        case .files, .tools: 116
        case .system: 196
        case .agents: 300 // pestañas + tarjetas + gráfico
        }
    }

    /// false si el usuario ha desactivado en ajustes todo lo que contiene: entonces no sale en la barra.
    /// Lee UserDefaults (no es observable): las vistas que dependan de esto declaran el `@AppStorage`
    /// correspondiente para repintarse al cambiar el ajuste.
    var isEnabled: Bool {
        switch self {
        case .tools: UserDefaults.standard.value(Setting.showTimer)
        case .system: UserDefaults.standard.value(Setting.showSystem)
        case .media, .files, .agents: true
        }
    }

    static var enabledCases: [IslandCategory] { allCases.filter(\.isEnabled) }
    static var maxContentHeight: CGFloat { allCases.map(\.contentHeight).max() ?? 0 }
}
