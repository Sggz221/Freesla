//
//  ToolsCategoryView.swift
//  Freesla
//
//  Categoría Herramientas: por ahora el temporizador (su "oreja" de la isla contraída y su panel).
//  Cuando haya más herramientas, añadir un enum de pestañas y un `SubTabPicker`, como en Archivos.
//

import SwiftUI

struct ToolsCategoryView: View {
    var body: some View {
        TimerView()
    }
}

/// Cuenta atrás compacta que cabe en una oreja del notch. Se actualiza cada segundo.
struct TimerEar: View {
    @Environment(IslandModel.self) private var model

    var body: some View {
        let timer = model.timer
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Group {
                if timer.state == .finished {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Text(Fmt.countdown(timer.remaining(at: context.date)))
                        .monospacedDigit()
                        .foregroundStyle(timer.state == .paused ? .secondary : .primary)
                }
            }
            .font(.system(size: 11, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
    }
}

/// Panel del temporizador dentro de Herramientas.
struct TimerView: View {
    @Environment(IslandModel.self) private var model

    @AppStorage(Setting.timerFocusMinutes.name) private var focusMinutes = Setting.timerFocusMinutes.fallback
    @AppStorage(Setting.timerBreakMinutes.name) private var breakMinutes = Setting.timerBreakMinutes.fallback
    @AppStorage(Setting.timerCustomMinutes.name) private var customMinutes = Setting.timerCustomMinutes.fallback

    var body: some View {
        let timer = model.timer
        ZStack {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(.white.opacity(0.25), lineWidth: 1.2)

            switch timer.state {
            case .idle: idle(timer)
            case .running, .paused: counting(timer)
            case .finished: finished(timer)
            }
        }
    }

    // MARK: Estados

    private func idle(_ timer: TimerService) -> some View {
        HStack(spacing: 10) {
            presetButton("Enfoque", minutes: focusMinutes, systemImage: "brain.head.profile") {
                timer.start(minutes: focusMinutes, kind: .focus)
            }
            presetButton("Descanso", minutes: breakMinutes, systemImage: "cup.and.saucer.fill") {
                timer.start(minutes: breakMinutes, kind: .rest)
            }

            Rectangle().fill(.white.opacity(0.12)).frame(width: 1, height: 36)

            HStack(spacing: 6) {
                iconButton("minus", help: String(localized: "Menos tiempo")) { customMinutes = customMinutes <= 5 ? max(1, customMinutes - 1) : customMinutes - 5 }
                Text("\(customMinutes) min")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .frame(width: 52)
                iconButton("plus", help: String(localized: "Más tiempo")) { customMinutes = min(240, customMinutes < 5 ? customMinutes + 1 : customMinutes + 5) }
                iconButton("play.fill", help: String(localized: "Iniciar")) { timer.start(minutes: customMinutes, kind: .custom) }
            }
        }
        .padding(.horizontal, 12)
    }

    private func counting(_ timer: TimerService) -> some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let remaining = timer.remaining(at: context.date)
            HStack(spacing: 14) {
                ZStack {
                    Circle().stroke(.white.opacity(0.15), lineWidth: 4)
                    Circle()
                        .trim(from: 0, to: timer.progress(at: context.date))
                        .stroke(Color.agent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 1) {
                    Text(Fmt.countdownLong(remaining))
                        .font(.system(size: 24, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(timer.state == .paused ? .secondary : .primary)
                    Text(timer.state == .paused ? String(localized: "\(timer.kind.title) · en pausa") : timer.kind.title)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)

                iconButton(timer.state == .paused ? "play.fill" : "pause.fill", help: timer.state == .paused ? String(localized: "Reanudar") : String(localized: "Pausa")) {
                    timer.state == .paused ? timer.resume() : timer.pause()
                }
                iconButton("plus.circle", help: String(localized: "Añadir 1 minuto")) { timer.addMinute() }
                iconButton("stop.fill", help: String(localized: "Cancelar")) { timer.reset() }
            }
            .padding(.horizontal, 14)
        }
    }

    private func finished(_ timer: TimerService) -> some View {
        HStack(spacing: 12) {
            Label("¡Tiempo!", systemImage: "checkmark.circle.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.green)
            Spacer(minLength: 0)
            if timer.kind == .focus {
                presetButton("Descanso", minutes: breakMinutes, systemImage: "cup.and.saucer.fill") {
                    timer.start(minutes: breakMinutes, kind: .rest)
                }
            }
            iconButton("xmark", help: String(localized: "Cerrar")) { timer.reset() }
        }
        .padding(.horizontal, 14)
    }

    // MARK: Piezas

    // `LocalizedStringKey`: el título se busca en el catálogo de idiomas (con `String`, `Text` lo mostraría tal cual).
    private func presetButton(_ title: LocalizedStringKey, minutes: Int, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage).font(.system(size: 12))
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.system(size: 11, weight: .semibold))
                    Text("\(minutes) min").font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 38)
            .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func iconButton(_ systemImage: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
