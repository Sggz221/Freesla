//
//  ExpandedIslandView.swift
//  Freesla
//
//  Isla expandida: la fila del notch arriba (común a todas las categorías), la barra de categorías
//  a la izquierda y el contenido de la categoría elegida a la derecha.
//

import SwiftUI

struct ExpandedIslandView: View {
    @Environment(IslandModel.self) private var model

    var body: some View {
        VStack(spacing: IslandModel.headerSpacing) {
            IslandHeader()
            HStack(alignment: .top, spacing: 12) {
                CategoryRail()
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, IslandModel.bottomPadding)
    }

    @ViewBuilder
    private var content: some View {
        switch model.activeCategory {
        case .media: MediaCategoryView()
        case .files: FilesCategoryView()
        case .tools: ToolsCategoryView()
        case .system: SystemCategoryView()
        case .agents: AgentsCategoryView()
        }
    }
}

/// Fila a la altura del notch: el centro queda libre porque el notch lo tapa.
struct IslandHeader: View {
    @Environment(IslandModel.self) private var model

    var body: some View {
        HStack(spacing: 10) {
            BatteryLabel()
            if !model.battery.isLow { BluetoothBatteryLabels() }
            if !model.battery.isLow && model.bluetooth.devices.isEmpty {
                Text(model.activeCategory.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: model.notchSize.width + 24)
            AgentStatusText()
                .font(.system(size: 11, weight: .semibold))
            LockButton()
        }
        .frame(height: model.notchSize.height)
    }
}

/// Candado: deja la isla abierta aunque saques el ratón.
struct LockButton: View {
    @Environment(IslandModel.self) private var model

    var body: some View {
        Button {
            model.isLocked.toggle()
        } label: {
            Image(systemName: model.isLocked ? "lock.fill" : "lock.open")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 22, height: 20)
                .foregroundStyle(model.isLocked ? Color.white : Color.white.opacity(0.4))
                .background(.white.opacity(model.isLocked ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .help(model.isLocked ? String(localized: "Desbloquear: la isla se cerrará al apartar el puntero") : String(localized: "Bloquear la isla abierta"))
    }
}

// MARK: - Navegación

/// Barra vertical de categorías. Solo muestra las activas en ajustes.
struct CategoryRail: View {
    @Environment(IslandModel.self) private var model
    // No se usa directamente: está para que la barra se repinte al activar/desactivar módulos en ajustes
    // (`IslandCategory.isEnabled` lee UserDefaults, que SwiftUI no observa por sí solo).
    @AppStorage(Setting.showTimer.name) private var showTimer = Setting.showTimer.fallback
    @AppStorage(Setting.showSystem.name) private var showSystem = Setting.showSystem.fallback

    private static let itemHeight: CGFloat = 24
    private static let spacing: CGFloat = 4

    /// Alto que ocupa la barra con `count` categorías; el modelo lo usa para que la isla nunca la corte.
    static func height(for count: Int) -> CGFloat {
        CGFloat(count) * itemHeight + CGFloat(max(count - 1, 0)) * spacing
    }

    var body: some View {
        VStack(spacing: Self.spacing) {
            ForEach(IslandCategory.enabledCases) { category in
                button(category)
            }
        }
        .frame(width: 28)
    }

    private func button(_ category: IslandCategory) -> some View {
        let selected = model.activeCategory == category
        return Button {
            model.category = category
        } label: {
            Image(systemName: category.systemImage)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 28, height: Self.itemHeight)
                .foregroundStyle(selected ? .white : .white.opacity(0.4))
                .background(.white.opacity(selected ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(category.title)
    }
}

/// Una pestaña dentro de una categoría (p. ej. Estante / Portapapeles en Archivos).
struct SubTab<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    let systemImage: String
    var id: Value { value }
}

/// Pestañas horizontales para las categorías con varias secciones. Genérica: sirve con el enum de
/// pestañas de cualquier categoría (como un `TabPicker<T>` en C#).
struct SubTabPicker<Value: Hashable>: View {
    @Binding var selection: Value
    let tabs: [SubTab<Value>]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(tabs) { tab in
                let selected = selection == tab.value
                Button {
                    selection = tab.value
                } label: {
                    Label(tab.title, systemImage: tab.systemImage)
                        .labelStyle(CompactLabelStyle())
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 8)
                        .frame(height: 20)
                        .foregroundStyle(selected ? .white : .white.opacity(0.45))
                        .background(.white.opacity(selected ? 0.14 : 0), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Piezas de la cabecera

/// Batería: solo se ve con la isla expandida. Con poca carga (y sin cargador) se pone en rojo.
struct BatteryLabel: View {
    @Environment(IslandModel.self) private var model
    @AppStorage(Setting.showMacBattery.name) private var enabled = Setting.showMacBattery.fallback

    var body: some View {
        let battery = model.battery
        if enabled, let percent = battery.percent {
            Label {
                Text(battery.isLow ? String(localized: "Batería baja · \(percent) %") : "\(percent) %")
                    .monospacedDigit()
            } icon: {
                Image(systemName: symbol(percent: percent, charging: battery.isCharging))
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(battery.isLow ? Color.red : battery.isCharging ? Color.green : Color.secondary)
            .lineLimit(1)
        }
    }

    private func symbol(percent: Int, charging: Bool) -> String {
        if charging { return "battery.100percent.bolt" }
        switch percent {
        case 88...: return "battery.100percent"
        case 63...: return "battery.75percent"
        case 38...: return "battery.50percent"
        case 13...: return "battery.25percent"
        default: return "battery.0percent"
        }
    }
}

/// Dispositivos Bluetooth con batería: icono + porcentaje. Caben dos; si hay más, los dos con menos carga.
struct BluetoothBatteryLabels: View {
    @Environment(IslandModel.self) private var model
    @AppStorage(Setting.showBluetoothBattery.name) private var enabled = Setting.showBluetoothBattery.fallback

    var body: some View {
        let lowest = enabled ? model.bluetooth.devices.sorted { $0.percent < $1.percent }.prefix(2) : []
        ForEach(Array(lowest)) { device in
            Label {
                Text("\(device.percent)%").monospacedDigit()
            } icon: {
                Image(systemName: device.symbol)
            }
            .labelStyle(CompactLabelStyle())
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(device.isLow ? Color.red : Color.secondary)
            .lineLimit(1)
            .help([device.name, device.detail].compactMap { $0 }.joined(separator: " · "))
        }
    }
}

/// Icono y texto pegados (el estilo por defecto de `Label` deja más aire).
struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon
            configuration.title
        }
    }
}

/// Estado de los agentes para la fila superior. Con una sesión en marcha, "Trabajando · proyecto"; con varias,
/// hasta dos con su logo y proyecto (naranja si esperan tu atención) y "+N" si hay más, como en la oreja del notch.
struct AgentStatusText: View {
    @Environment(IslandModel.self) private var model

    var body: some View {
        let agent = model.agent
        let active = agent.activeSessions
        Group {
            if active.count > 1 {
                HStack(spacing: 10) {
                    ForEach(active.prefix(AgentEar.maxBadges)) { session in
                        SessionLabel(session: session)
                    }
                    if active.count > AgentEar.maxBadges {
                        Text("+\(active.count - AgentEar.maxBadges)").foregroundStyle(.secondary).monospacedDigit()
                    }
                }
            } else if let session = active.first {
                switch session.activity {
                case .needsInput:
                    Label("Necesita tu atención", systemImage: "exclamationmark.circle.fill").foregroundStyle(.orange)
                default:
                    Label {
                        Text("Trabajando · \(session.project ?? session.kind.displayName)")
                    } icon: {
                        AgentLogoImage(kind: session.kind).frame(width: 12, height: 12)
                    }
                    .foregroundStyle(session.kind.color)
                }
            } else if agent.justFinished {
                Label("Tarea terminada", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else if let finished = agent.lastFinishedAt {
                Text("Última tarea \(finished, format: .relative(presentation: .named))")
                    .foregroundStyle(.secondary)
            } else {
                Text("Agente en reposo").foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
    }
}

/// Una sesión en la cabecera: logo y proyecto (o el aviso naranja si espera tu atención).
private struct SessionLabel: View {
    let session: AgentSession

    var body: some View {
        let waiting = session.activity == .needsInput
        Label {
            Text(session.project ?? session.kind.displayName)
        } icon: {
            if waiting {
                Image(systemName: "exclamationmark.circle.fill")
            } else {
                AgentLogoImage(kind: session.kind).frame(width: 12, height: 12)
            }
        }
        .labelStyle(CompactLabelStyle())
        .foregroundStyle(waiting ? Color.orange : session.kind.color)
        .frame(maxWidth: 80, alignment: .leading)
        .help("\(session.kind.displayName) · \(session.project ?? "")")
    }
}
