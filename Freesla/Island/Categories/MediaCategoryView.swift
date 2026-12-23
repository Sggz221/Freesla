//
//  MediaCategoryView.swift
//  Freesla
//
//  Categoría Música: lo que suena y sus controles.
//

import SwiftUI

struct MediaCategoryView: View {
    var body: some View {
        NowPlayingCard()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct NowPlayingCard: View {
    @Environment(IslandModel.self) private var model

    var body: some View {
        if let info = model.nowPlaying.info {
            HStack(spacing: 16) {
                Artwork(image: info.artwork, isPlaying: info.isPlaying)

                VStack(alignment: .leading, spacing: 4) {
                    Text(info.title)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                    Text(info.artist ?? info.album ?? "")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    PlaybackProgress(info: info)
                        .padding(.top, 4)
                    PlaybackControls(isPlaying: info.isPlaying)
                        .frame(maxWidth: .infinity)
                }
            }
        } else {
            HStack(spacing: 16) {
                RoundedRectangle(cornerRadius: 12)
                    .fill(.white.opacity(0.08))
                    .frame(width: Artwork.size, height: Artwork.size)
                    .overlay { Image(systemName: "music.note").font(.title).foregroundStyle(.secondary) }
                if model.nowPlaying.isAvailable {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("No suena nada").font(.system(size: 15, weight: .semibold))
                        Text("Pon algo de música")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    // La música depende de una API privada de macOS: si se rompe, se dice claro y se puede reintentar.
                    VStack(alignment: .leading, spacing: 6) {
                        Text("La música no funciona").font(.system(size: 15, weight: .semibold))
                        Text(model.nowPlaying.unavailableReason ?? String(localized: "Adaptador de música no disponible"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Reintentar") { model.nowPlaying.retry() }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 10)
                            .frame(height: 22)
                            .background(.white.opacity(0.14), in: Capsule())
                    }
                }
            }
        }
    }
}

struct Artwork: View {
    static let size: CGFloat = 96
    let image: NSImage?
    let isPlaying: Bool

    var body: some View {
        ZStack {
            if let image {
                // `.fill` agranda la imagen hasta cubrir el cuadrado: si la portada no es cuadrada (p. ej. un vídeo
                // 16:9), sobresale por los lados. `clipShape` solo recorta el dibujo, no la zona de clic, así que
                // la parte invisible tapaba los botones de la barra de categorías. La portada no se pulsa: fuera clics.
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    .allowsHitTesting(false)
            } else {
                Color.white.opacity(0.08)
                Image(systemName: "music.note").font(.title).foregroundStyle(.secondary)
            }
        }
        .frame(width: Self.size, height: Self.size)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(alignment: .bottomTrailing) {
            MusicBarsView(isPlaying: isPlaying, height: 10)
                .padding(5)
                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 5))
                .padding(5)
        }
    }
}

/// Barra de progreso. Se puede hacer clic o arrastrar sobre ella para saltar a otra parte de la canción.
struct PlaybackProgress: View {
    @Environment(IslandModel.self) private var model
    let info: NowPlayingInfo
    /// Posición (0–1) mientras arrastras; nil si no estás arrastrando. `@State` es estado local de la vista.
    @State private var scrub: Double?

    var body: some View {
        // Redibuja cada medio segundo para que avance la barra.
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let duration = info.duration ?? 0
            let elapsed = scrub.map { $0 * duration } ?? info.elapsed(at: context.date) ?? 0
            let fraction = duration > 0 ? min(elapsed / duration, 1) : 0
            HStack(spacing: 8) {
                Text(Fmt.clock(elapsed)).monospacedDigit()
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.18))
                        Capsule().fill(.white).frame(width: proxy.size.width * fraction)
                        // Bolita: solo mientras arrastras, para ver exactamente dónde vas a soltar.
                        Circle().fill(.white)
                            .frame(width: 10, height: 10)
                            .offset(x: proxy.size.width * fraction - 5)
                            .opacity(scrub == nil ? 0 : 1)
                    }
                    .frame(height: scrub == nil ? 4 : 6)
                    .frame(maxHeight: .infinity) // centrada en una zona de clic más alta que la barra
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            scrub = min(max(drag.location.x / proxy.size.width, 0), 1)
                        }
                        .onEnded { drag in
                            let position = min(max(drag.location.x / proxy.size.width, 0), 1)
                            model.nowPlaying.seek(to: position * duration)
                            scrub = nil
                        })
                    .animation(.easeOut(duration: 0.15), value: scrub == nil)
                }
                .frame(height: 14)
                .disabled(duration <= 0)
                Text("-" + Fmt.clock(max(duration - elapsed, 0))).monospacedDigit()
            }
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
        }
    }
}

struct PlaybackControls: View {
    @Environment(IslandModel.self) private var model
    let isPlaying: Bool
    /// Segundos que avanzan/retroceden los botones de salto.
    private static let skipSeconds: TimeInterval = 10

    var body: some View {
        let player = model.nowPlaying
        HStack(spacing: 22) {
            // Clic: al principio de la canción. Doble clic: canción anterior.
            // `exclusively(before:)` hace que el clic simple espere a ver si llega el segundo
            // (por eso responde con un pequeño retraso, el mismo que el doble clic del sistema).
            ControlIcon(systemImage: "backward.end.fill")
                .gesture(TapGesture(count: 2).onEnded { player.previousTrack() }
                    .exclusively(before: TapGesture().onEnded { player.restartTrack() }))
                .help("Clic: volver al inicio · Doble clic: canción anterior")
            ControlButton(systemImage: "gobackward.10", help: String(localized: "Retroceder \(Int(Self.skipSeconds)) s")) {
                player.skip(by: -Self.skipSeconds)
            }
            ControlButton(systemImage: isPlaying ? "pause.fill" : "play.fill", help: isPlaying ? String(localized: "Pausa") : String(localized: "Reproducir"), size: 20) {
                player.togglePlayPause()
            }
            ControlButton(systemImage: "goforward.10", help: String(localized: "Avanzar \(Int(Self.skipSeconds)) s")) {
                player.skip(by: Self.skipSeconds)
            }
            ControlButton(systemImage: "forward.end.fill", help: String(localized: "Siguiente canción")) { player.nextTrack() }
        }
        .padding(.top, 2)
    }
}

/// El icono de un control, con su zona de clic. Lo comparten `ControlButton` y los controles con gestos propios.
struct ControlIcon: View {
    let systemImage: String
    var size: CGFloat = 14

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size, weight: .semibold))
            .frame(width: size + 14, height: size + 10)
            .contentShape(Rectangle())
            .contentTransition(.symbolEffect(.replace))
    }
}

struct ControlButton: View {
    let systemImage: String
    let help: String
    var size: CGFloat = 14
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ControlIcon(systemImage: systemImage, size: size)
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
