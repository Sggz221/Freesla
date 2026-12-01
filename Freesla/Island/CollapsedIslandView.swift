//
//  CollapsedIslandView.swift
//  Freesla
//
//  Isla contraída: a la izquierda del notch la portada y las barras de música, a la derecha los agentes
//  (hasta dos sesiones en marcha, y "+N" si hay más).
//  En monitores sin notch, la hora del sistema va centrada.
//

import SwiftUI

struct CollapsedIslandView: View {
    @Environment(IslandModel.self) private var model

    var body: some View {
        ZStack {
            ears
            if !model.hasNotch { ClockView(height: model.notchSize.height) }
        }
        .frame(height: model.notchSize.height)
    }

    private var ears: some View {
        HStack(spacing: 0) {
            // Oreja izquierda: portada y barras de música, y/o cuenta atrás del temporizador.
            HStack(spacing: 6) {
                if model.showsMusicEar, let info = model.nowPlaying.info {
                    HStack(spacing: 5) {
                        if let artwork = info.artwork {
                            EarArtwork(image: artwork, size: model.notchSize.height - 12)
                        }
                        MusicBarsView(isPlaying: info.isPlaying, height: 13)
                    }
                    .transition(.scale.combined(with: .opacity))
                }
                if model.showsTimerEar {
                    TimerEar()
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(width: model.earWidth)

            Spacer(minLength: model.notchSize.width)

            ZStack {
                if model.showsAgentEar {
                    AgentEar().transition(.scale.combined(with: .opacity))
                }
            }
            .frame(width: model.earWidth)
        }
    }
}

/// Oreja derecha: una insignia por sesión en marcha, la más urgente primero, hasta `maxBadges`; si hay más,
/// "+N" al lado. Sin nada en marcha, una sola insignia del último agente (con ✓ si acaba de terminar).
struct AgentEar: View {
    @Environment(IslandModel.self) private var model

    static let maxBadges = 2
    static let spacing: CGFloat = 4
    /// Ancho reservado para el "+N".
    static let extraWidth: CGFloat = 18

    var body: some View {
        let agent = model.agent
        let active = agent.activeSessions
        let diameter = model.notchSize.height - 10

        HStack(spacing: Self.spacing) {
            if active.isEmpty {
                AgentBadge(kind: agent.primaryKind, activity: .idle, showsFinished: agent.justFinished,
                           diameter: diameter, lineWidth: 2.5)
            } else {
                // `ForEach` identifica cada sesión por su `id`: si cambia de puesto, SwiftUI la mueve en vez de
                // redibujarla, y anima solo las que entran o salen.
                ForEach(active.prefix(Self.maxBadges)) { session in
                    AgentBadge(kind: session.kind, activity: session.activity, diameter: diameter, lineWidth: 2.5)
                        .transition(.scale.combined(with: .opacity))
                }
                if active.count > Self.maxBadges {
                    Text("+\(active.count - Self.maxBadges)")
                        .font(.system(size: 10, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: Self.extraWidth)
                }
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: active.map(\.id))
    }

    /// Ancho que necesita la oreja con `active` sesiones en marcha (el modelo lo usa para dimensionar la isla).
    static func width(active: Int, notchHeight: CGFloat) -> CGFloat {
        let diameter = notchHeight - 10
        let badges = min(max(active, 1), maxBadges)
        var width = CGFloat(badges) * diameter + CGFloat(badges - 1) * spacing + 22 // 22: margen, como antes
        if active > maxBadges { width += spacing + extraWidth }
        return width
    }
}

/// Miniatura de la portada para la oreja. Al cambiar de canción, la nueva entra con un fundido
/// (`.id` hace que SwiftUI la trate como una vista distinta y aplique la transición).
struct EarArtwork: View {
    let image: NSImage
    let size: CGFloat

    var body: some View {
        Image(nsImage: image)
            .resizable()
            .interpolation(.medium) // la portada original es grande: suavizado al reducirla
            .aspectRatio(contentMode: .fill)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .allowsHitTesting(false) // una portada no cuadrada sobresale (invisible) y no debe robar clics
            .id(ObjectIdentifier(image))
            .transition(.opacity)
    }
}

/// Hora del sistema (respeta el formato 12/24 h de macOS); se actualiza cada minuto.
/// Estilo del reloj de la pantalla de bloqueo: números gruesos y estrechos (parecen más altos)
/// y blancos translúcidos, como cristal.
struct ClockView: View {
    /// Alto disponible (el de la isla contraída); la fuente se escala a partir de él.
    var height: CGFloat = 32

    var body: some View {
        TimelineView(.everyMinute) { context in
            Text(context.date.formatted(date: .omitted, time: .shortened))
                // `.fontWidth(.compressed)` usa la variante estrecha de SF Pro: con el mismo tamaño
                // los dígitos se ven más altos. `.heavy` los hace gruesos.
                .font(.system(size: height * 0.72, weight: .heavy))
                .fontWidth(.compressed)
                .monospacedDigit()
                // Translúcido: degradado de blanco semitransparente (más claro arriba, como un reflejo).
                .foregroundStyle(
                    LinearGradient(colors: [.white.opacity(0.9), .white.opacity(0.55)],
                                   startPoint: .top, endPoint: .bottom)
                )
                // Brillo suave alrededor para dar sensación de cristal sobre el fondo negro.
                .shadow(color: .white.opacity(0.25), radius: 2)
        }
    }
}

/// Las tres barras animadas de "está sonando música", como en el iPhone.
/// `TimelineView(.animation)` redibuja en cada fotograma; la altura de cada barra sigue
/// una onda seno con velocidad y fase distintas. En pausa, las barras quedan bajas y quietas.
struct MusicBarsView: View {
    let isPlaying: Bool
    var height: CGFloat = 14
    var color: Color = .white

    private let speeds: [Double] = [5.1, 6.7, 4.3]
    private let phases: [Double] = [0, 1.7, 3.1]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !isPlaying)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2.5) {
                ForEach(0..<3, id: \.self) { index in
                    let level = isPlaying ? 0.3 + 0.7 * abs(sin(time * speeds[index] + phases[index])) : 0.25
                    Capsule()
                        .fill(color)
                        .frame(width: 3, height: height * level)
                }
            }
            .frame(height: height)
        }
    }
}
