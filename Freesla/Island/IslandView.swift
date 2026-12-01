//
//  IslandView.swift
//  Freesla
//
//  Vista raíz: la forma negra que cambia de tamaño con un spring.
//  Contraída muestra las "orejas" (música y agente); expandida, la categoría elegida (o un permiso).
//

import SwiftUI

struct IslandView: View {
    @Environment(IslandModel.self) private var model

    var body: some View {
        let size = model.currentSize
        let shape = NotchShape(topRadius: model.shoulder, bottomRadius: model.isExpanded ? 30 : 12)

        ZStack(alignment: .top) {
            IslandBackground(isExpanded: model.isExpanded, islandHeight: size.height)

            Group {
                if model.isExpanded {
                    switch model.activePage {
                    case .category: ExpandedIslandView()
                    case .permission: PermissionView()
                    }
                } else {
                    CollapsedIslandView()
                }
            }
            .padding(.horizontal, model.shoulder)
            .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .top)))
        }
        .frame(width: size.width + 2 * model.shoulder, height: size.height)
        .overlay {
            if model.isExpanded { IslandRim(shape: shape).transition(.opacity) }
        }
        .clipShape(shape)
        .contentShape(shape)
        // Soltar archivos sobre la isla los añade al estante.
        .dropDestination(for: URL.self) { urls, _ in
            model.shelf.add(urls)
            return !urls.isEmpty
        } isTargeted: { targeted in
            model.isDropTargeted = targeted
            if targeted {
                // al arrastrar un archivo, enseña el estante
                model.category = .files
                model.filesTab = .shelf
                model.expand()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        // Anima cualquier cambio de tamaño/página con un spring.
        .animation(.spring(response: 0.42, dampingFraction: 0.8), value: model.isExpanded)
        .animation(.spring(response: 0.42, dampingFraction: 0.8), value: model.activePage)
        .animation(.spring(response: 0.42, dampingFraction: 0.8), value: model.collapsedSize)
        .animation(.spring(response: 0.42, dampingFraction: 0.8), value: model.shoulder)
    }
}

/// Fondo: negro puro (#000000, como el notch físico). Expandida, una franja fina abajo se funde en
/// el cristal del sistema (`glassEffect`), solo bajo el margen inferior: el contenido queda siempre
/// sobre negro y se lee bien, sea lo que sea lo que haya detrás de la isla.
///
/// Consumo: el cristal es lo único caro de la isla (macOS vuelve a muestrear y desenfocar lo que
/// hay detrás cada vez que cambia). Para mantenerlo al mínimo:
/// - Solo existe con la isla expandida, y se puede apagar en ajustes (o con "Reducir transparencia").
/// - Ocupa una franja estrecha (unos 40 pt), no un cuarto de la isla: menos píxeles que procesar.
/// - Sin `.mask` ni `GeometryReader`: el fundido es un degradado negro pintado encima, que se compone
///   directamente en vez de obligar a renderizar el cristal en una capa aparte y recortarla.
struct IslandBackground: View {
    let isExpanded: Bool
    let islandHeight: CGFloat
    @AppStorage(Setting.glassEffect.name) private var glassEnabled = Setting.glassEffect.fallback
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// Alto de la franja de cristal: algo más que el margen inferior, para que el fundido tenga recorrido,
    /// más un 3 % del alto de la isla (en las categorías altas la franja crece un poco con ella).
    private var glassHeight: CGFloat { 34 + islandHeight * 0.03 }

    var body: some View {
        if isExpanded && glassEnabled && !reduceTransparency {
            VStack(spacing: 0) {
                Color.black
                ZStack {
                    Rectangle()
                        .fill(.clear)
                        // El tinte oscuro rebaja el contraste y la refracción de lo que hay detrás.
                        .glassEffect(.regular.tint(.black.opacity(0.35)), in: Rectangle())
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0),
                            .init(color: .black.opacity(0.6), location: 0.45),
                            .init(color: .clear, location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .frame(height: glassHeight)
            }
        } else {
            Color.black
        }
    }
}

/// Reflejo del borde, como el canto iluminado de las ventanas y el cristal de macOS: una línea fina
/// que delimita la silueta. Invisible arriba (ahí la isla se funde con el borde de la pantalla) y se
/// va encendiendo hacia abajo, más intensa donde está el cristal.
/// Coste: un trazo vectorial, nada que ver con el cristal (no lee lo que hay detrás de la ventana).
struct IslandRim: View {
    let shape: NotchShape

    var body: some View {
        shape
            // El trazo va centrado sobre el contorno y `clipShape` recorta la mitad de fuera:
            // con 2 pt queda una línea de 1 pt por dentro.
            .stroke(
                LinearGradient(
                    stops: [
                        .init(color: .white.opacity(0), location: 0),
                        .init(color: .white.opacity(0.10), location: 0.45),
                        .init(color: .white.opacity(0.38), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 2
            )
            // `plusLighter` suma luz en vez de pintar encima: sobre el cristal parece un brillo, no una raya gris.
            .blendMode(.plusLighter)
            .allowsHitTesting(false)
    }
}

/// Forma de la isla: hombros cóncavos arriba (como el notch real) y esquinas redondeadas abajo.
/// `animatableData` le dice a SwiftUI qué números interpolar durante la animación.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set {
            topRadius = newValue.first
            bottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let top = topRadius
        let bottom = min(bottomRadius, rect.height / 2)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.minX + top, y: rect.minY + top),
                          control: CGPoint(x: rect.minX + top, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + top, y: rect.maxY - bottom))
        path.addQuadCurve(to: CGPoint(x: rect.minX + top + bottom, y: rect.maxY),
                          control: CGPoint(x: rect.minX + top, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - top - bottom, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - top, y: rect.maxY - bottom),
                          control: CGPoint(x: rect.maxX - top, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - top, y: rect.minY + top))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                          control: CGPoint(x: rect.maxX - top, y: rect.minY))
        path.closeSubpath()
        return path
    }
}
