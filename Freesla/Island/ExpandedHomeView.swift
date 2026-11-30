//
//  ExpandedHomeView.swift
//  Freesla
//
//  Isla expandida: música + agente arriba, estante de archivos abajo (sobre el cristal).
//

import SwiftUI

struct ExpandedHomeView: View {
    @Environment(IslandModel.self) private var model
    @AppStorage(Setting.showClipboard.name) private var showClipboard = Setting.showClipboard.fallback
    @AppStorage(Setting.showTimer.name) private var showTimer = Setting.showTimer.fallback
    @AppStorage(Setting.showAirDrop.name) private var showAirDrop = Setting.showAirDrop.fallback

    var body: some View {
        VStack(spacing: 10) {
            // Fila a la altura del notch: el centro queda libre porque el notch lo tapa.
            HStack(spacing: 10) {
                BatteryLabel()
                if !model.battery.isLow { BluetoothBatteryLabels() }
                if !model.battery.isLow && model.bluetooth.devices.isEmpty {
                    Text(model.nowPlaying.info?.playerName ?? "Freesla")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: model.notchSize.width + 24)
                AgentStatusText()
                    .font(.system(size: 11, weight: .semibold))
            }
            .frame(height: model.notchSize.height)

            HStack(alignment: .center, spacing: 16) {
                NowPlayingCard()
                    .frame(maxWidth: .infinity, alignment: .leading)
                Rectangle()
                    .fill(.white.opacity(0.12))
                    .frame(width: 1, height: 64)
                AgentCard()
                    .frame(width: 180, alignment: .leading)
            }
            .frame(height: 84)

            HStack(spacing: 8) {
                BottomTabPicker()
                switch model.bottomTab {
                case .clipboard where showClipboard: ClipboardView()
                case .timer where showTimer: TimerView()
                default: // el estante, o la pestaña elegida si el usuario la desactivó en ajustes
                    HStack(spacing: 8) {
                        ShelfView()
                        if showAirDrop { AirDropZone().frame(width: 78) }
                    }
                }
            }
            .frame(height: 64)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 12)
    }
}

/// Batería: solo se ve con la isla expandida. Con poca carga (y sin cargador) se pone en rojo.
struct BatteryLabel: View {
    @Environment(IslandModel.self) private var model
    @AppStorage(Setting.showMacBattery.name) private var enabled = Setting.showMacBattery.fallback

    var body: some View {
        let battery = model.battery
        if enabled, let percent = battery.percent {
            Label {
                Text(battery.isLow ? "Batería baja · \(percent) %" : "\(percent) %")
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

/// Texto de estado del agente para la fila superior.
struct AgentStatusText: View {
    @Environment(IslandModel.self) private var model

    var body: some View {
        let agent = model.agent
        Group {
            if agent.justFinished {
                Label("Tarea terminada", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                switch agent.activity {
                case .working:
                    Label {
                        Text("Trabajando · \(agent.project ?? "")")
                    } icon: {
                        Image("ClaudeLogo").resizable().scaledToFit().frame(width: 12, height: 12)
                    }
                    .foregroundStyle(Color.agent)
                case .needsInput:
                    Label("Necesita tu atención", systemImage: "exclamationmark.circle.fill").foregroundStyle(.orange)
                case .idle:
                    if let finished = agent.lastFinishedAt {
                        Text("Última tarea \(finished, format: .relative(presentation: .named))")
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Agente en reposo").foregroundStyle(.secondary)
                    }
                }
            }
        }
        .lineLimit(1)
    }
}

// MARK: - Música

struct NowPlayingCard: View {
    @Environment(IslandModel.self) private var model

    var body: some View {
        if let info = model.nowPlaying.info {
            HStack(spacing: 12) {
                Artwork(image: info.artwork, isPlaying: info.isPlaying)

                VStack(alignment: .leading, spacing: 3) {
                    Text(info.title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(info.artist ?? info.album ?? "")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    PlaybackProgress(info: info)
                        .padding(.top, 2)
                    PlaybackControls(isPlaying: info.isPlaying)
                }
            }
        } else {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(.white.opacity(0.08))
                    .frame(width: 64, height: 64)
                    .overlay { Image(systemName: "music.note").font(.title2).foregroundStyle(.secondary) }
                VStack(alignment: .leading, spacing: 3) {
                    Text("No suena nada").font(.system(size: 13, weight: .semibold))
                    Text(model.nowPlaying.isAvailable ? "Pon algo en TIDAL" : "Adaptador de música no disponible")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct Artwork: View {
    let image: NSImage?
    let isPlaying: Bool

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Color.white.opacity(0.08)
                Image(systemName: "music.note").font(.title2).foregroundStyle(.secondary)
            }
        }
        .frame(width: 64, height: 64)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .bottomTrailing) {
            MusicBarsView(isPlaying: isPlaying, height: 10)
                .padding(5)
                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 5))
                .padding(4)
        }
    }
}

struct PlaybackProgress: View {
    let info: NowPlayingInfo

    var body: some View {
        // Redibuja cada medio segundo para que avance la barra.
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let elapsed = info.elapsed(at: context.date) ?? 0
            let duration = info.duration ?? 0
            HStack(spacing: 6) {
                Text(Fmt.clock(elapsed)).monospacedDigit()
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.18))
                        Capsule().fill(.white)
                            .frame(width: duration > 0 ? proxy.size.width * min(elapsed / duration, 1) : 0)
                    }
                }
                .frame(height: 3)
                Text(Fmt.clock(duration)).monospacedDigit()
            }
            .font(.system(size: 9))
            .foregroundStyle(.secondary)
        }
    }
}

struct PlaybackControls: View {
    @Environment(IslandModel.self) private var model
    let isPlaying: Bool

    var body: some View {
        HStack(spacing: 18) {
            ControlButton(systemImage: "backward.end.fill", help: "Reiniciar canción") { model.nowPlaying.restartTrack() }
            ControlButton(systemImage: isPlaying ? "pause.fill" : "play.fill", help: isPlaying ? "Pausa" : "Reproducir") {
                model.nowPlaying.togglePlayPause()
            }
            ControlButton(systemImage: "forward.fill", help: "Siguiente") { model.nowPlaying.nextTrack() }
        }
        .padding(.top, 1)
    }
}

struct ControlButton: View {
    let systemImage: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 22, height: 18)
                .contentShape(Rectangle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: - Agente

struct AgentCard: View {
    @Environment(IslandModel.self) private var model

    var body: some View {
        Button {
            model.page = .usage
        } label: {
            HStack(spacing: 12) {
                AgentBadge(diameter: 46, lineWidth: 4)
                VStack(alignment: .leading, spacing: 2) {
                    if let five = model.usage.fiveHour {
                        Text("5 h · \(Int(five.utilization.rounded())) %")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Reinicio en \(Fmt.remaining(until: five.resetsAt))")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Uso de Claude").font(.system(size: 13, weight: .semibold))
                        Text(model.usage.problem ?? "Cargando…")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    Text("Ver detalle ›")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.agent)
                        .padding(.top, 2)
                }
                .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Franja inferior: estante / portapapeles

/// Dos iconos apilados a la izquierda para cambiar entre estante y portapapeles.
struct BottomTabPicker: View {
    @Environment(IslandModel.self) private var model
    @AppStorage(Setting.showClipboard.name) private var showClipboard = Setting.showClipboard.fallback
    @AppStorage(Setting.showTimer.name) private var showTimer = Setting.showTimer.fallback

    var body: some View {
        VStack(spacing: 4) {
            tab(.shelf, systemImage: "tray.fill", help: "Estante")
            if showClipboard { tab(.clipboard, systemImage: "doc.on.clipboard.fill", help: "Portapapeles") }
            if showTimer { tab(.timer, systemImage: "timer", help: "Temporizador") }
        }
        .frame(width: 26)
    }

    private func tab(_ tab: BottomTab, systemImage: String, help: String) -> some View {
        let selected = model.bottomTab == tab
        return Button {
            model.bottomTab = tab
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 11))
                .frame(width: 26, height: 20)
                .foregroundStyle(selected ? .white : .white.opacity(0.4))
                .background(.white.opacity(selected ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

struct ClipboardView: View {
    @Environment(IslandModel.self) private var model

    var body: some View {
        let clipboard = model.clipboard
        ZStack {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: clipboard.items.isEmpty ? [5, 4] : []))
                .foregroundStyle(.white.opacity(0.25))

            if clipboard.items.isEmpty {
                Label("Lo que copies aparecerá aquí", systemImage: "doc.on.clipboard")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
            } else {
                HStack(spacing: 0) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(clipboard.items) { entry in
                                ClipboardChip(entry: entry, copied: clipboard.copiedID == entry.id)
                            }
                        }
                        .padding(.horizontal, 10)
                    }
                    Button {
                        clipboard.clear()
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12))
                            .frame(width: 32, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Vaciar historial")
                }
            }
        }
    }
}

/// Un elemento del historial: al hacer clic vuelve a quedar copiado.
struct ClipboardChip: View {
    @Environment(IslandModel.self) private var model
    let entry: ClipboardEntry
    let copied: Bool

    var body: some View {
        Button {
            model.clipboard.copy(entry)
        } label: {
            Text(entry.preview)
                .font(.system(size: 10))
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .frame(width: 118, height: 44, alignment: .topLeading)
                .padding(6)
                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
                .overlay {
                    if copied {
                        RoundedRectangle(cornerRadius: 9).fill(.black.opacity(0.7))
                        Label("Copiado", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.green)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(entry.text.prefix(300).description)
    }
}

// MARK: - Estante

/// Zona de AirDrop: suelta archivos para enviarlos, o haz clic para enviar todo el estante.
/// Los archivos que se sueltan aquí no se guardan en el estante (este destino tiene prioridad sobre el de la isla).
struct AirDropZone: View {
    @Environment(IslandModel.self) private var model
    @State private var isTargeted = false

    var body: some View {
        let hasItems = !model.shelf.items.isEmpty
        Button {
            AirDropSender.send(model.shelf.items.map(\.url))
        } label: {
            VStack(spacing: 3) {
                Image("AirDropIcon").resizable().scaledToFit().frame(width: 20, height: 20)
                Text("AirDrop").font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(.white.opacity(isTargeted || hasItems ? 0.95 : 0.55))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white.opacity(isTargeted ? 0.18 : 0.06), in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(.white.opacity(isTargeted ? 0.9 : 0.25), lineWidth: 1.2)
            }
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .disabled(!hasItems && !isTargeted)
        .help(hasItems ? "Enviar el estante por AirDrop" : "Suelta archivos aquí para enviarlos por AirDrop")
        .dropDestination(for: URL.self) { urls, _ in
            AirDropSender.send(urls)
        } isTargeted: { targeted in
            isTargeted = targeted
            model.isDropTargeted = targeted // que la isla no se cierre mientras arrastras sobre esta zona
        }
    }
}

struct ShelfView: View {
    @Environment(IslandModel.self) private var model

    var body: some View {
        let shelf = model.shelf
        ZStack {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: shelf.items.isEmpty ? [5, 4] : []))
                .foregroundStyle(.white.opacity(model.isDropTargeted ? 0.9 : 0.25))
                .background(.white.opacity(model.isDropTargeted ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 14))

            if shelf.items.isEmpty {
                Label("Suelta archivos aquí", systemImage: "tray.and.arrow.down")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
            } else {
                HStack(spacing: 0) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(shelf.items) { item in
                                ShelfItemView(item: item)
                            }
                        }
                        .padding(.horizontal, 10)
                    }
                    Button {
                        shelf.clear()
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12))
                            .frame(width: 32, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Vaciar estante")
                }
            }
        }
        .shadow(color: .black.opacity(0.35), radius: 4)
    }
}

struct ShelfItemView: View {
    @Environment(IslandModel.self) private var model
    let item: ShelfItem

    var body: some View {
        VStack(spacing: 2) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                .resizable()
                .frame(width: 34, height: 34)
            Text(item.url.lastPathComponent)
                .font(.system(size: 9))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 58)
        }
        .help(item.url.path)
        // Arrastrar hacia fuera: entregamos el archivo real (Finder, Mail, Slack... lo aceptan).
        .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(item.url) }
        .contextMenu {
            Button("Abrir") { NSWorkspace.shared.open(item.url) }
            Button("Mostrar en Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Button("Enviar por AirDrop") { AirDropSender.send([item.url]) }
            Divider()
            Button("Quitar del estante") { model.shelf.remove(item) }
        }
    }
}
