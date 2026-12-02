//
//  LayerAnimations.swift
//  Freesla
//
//  Animaciones en bucle que no gastan CPU: las hace Core Animation, no SwiftUI.
//
//  Una animación de SwiftUI (`TimelineView(.animation)`, `phaseAnimator`, `.animation(...)`) recalcula la vista
//  en NUESTRO proceso en cada fotograma: con la isla abierta todo el día eso es CPU constante.
//  Una animación de Core Animation (`CABasicAnimation` sobre una capa) se le describe una vez al sistema
//  ("escala de 0,3 a 1 en 0,3 s, ida y vuelta, para siempre") y la ejecuta el servidor de render de macOS:
//  nuestra app no hace nada mientras tanto.
//  SwiftUI no deja tocar las capas de sus vistas, así que estas vistas son de AppKit (`NSView`) metidas en
//  SwiftUI con `NSViewRepresentable` (parecido a alojar un control de WinForms en WPF).
//

import AppKit
import SwiftUI

// MARK: - Barras de música

/// Las tres barras animadas de "está sonando música", como en el iPhone. En pausa, quedan bajas y quietas.
struct MusicBarsView: NSViewRepresentable {
    let isPlaying: Bool
    var height: CGFloat = 14
    var color: Color = .white

    func makeNSView(context: Context) -> MusicBarsNSView { MusicBarsNSView() }

    /// SwiftUI la llama al crear la vista y cada vez que cambia alguna propiedad (como un binding).
    func updateNSView(_ view: MusicBarsNSView, context: Context) {
        view.configure(isPlaying: isPlaying, height: height, color: NSColor(color))
    }

    /// Tamaño fijo: si no, una `NSView` se estira para ocupar todo el sitio que le ofrezcan.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: MusicBarsNSView, context: Context) -> CGSize? {
        CGSize(width: MusicBarsNSView.width, height: height)
    }
}

final class MusicBarsNSView: NSView {
    static let barWidth: CGFloat = 3
    static let spacing: CGFloat = 2.5
    static var width: CGFloat { 3 * barWidth + 2 * spacing }

    /// Cada barra sube y baja a su ritmo (tiempo de subida, en segundos) y empieza en otro punto del ciclo,
    /// para que no vayan sincronizadas.
    private static let riseDurations: [CFTimeInterval] = [0.31, 0.23, 0.37]
    private static let phases: [CFTimeInterval] = [0, 0.15, 0.3]
    /// Altura relativa: mínima y máxima mientras suena, y fija en pausa.
    private static let low: CGFloat = 0.3
    private static let high: CGFloat = 1
    private static let paused: CGFloat = 0.25

    private let bars = (0..<3).map { _ in CALayer() }
    private var state: (isPlaying: Bool, height: CGFloat)?

    init() {
        super.init(frame: .zero)
        wantsLayer = true // la vista tiene capa propia y las barras son subcapas suyas
        for bar in bars { layer?.addSublayer(bar) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }

    func configure(isPlaying: Bool, height: CGFloat, color: NSColor) {
        // Cambios inmediatos: sin esto, Core Animation animaría solo cada cambio de color o de tamaño.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() } // `defer` se ejecuta al salir de la función, pase lo que pase

        for (index, bar) in bars.enumerated() {
            bar.backgroundColor = color.cgColor
            bar.cornerRadius = Self.barWidth / 2
            // Centradas en vertical: escalar en Y desde el centro las hace crecer hacia arriba y hacia abajo.
            bar.bounds = CGRect(x: 0, y: 0, width: Self.barWidth, height: height)
            bar.position = CGPoint(x: CGFloat(index) * (Self.barWidth + Self.spacing) + Self.barWidth / 2, y: height / 2)
        }

        // Solo se rehacen las animaciones si cambia algo que les afecte (SwiftUI llama aquí a menudo).
        guard state?.isPlaying != isPlaying || state?.height != height else { return }
        state = (isPlaying, height)
        startAnimations(isPlaying: isPlaying)
    }

    private func startAnimations(isPlaying: Bool) {
        for (index, bar) in bars.enumerated() {
            bar.removeAllAnimations()
            guard isPlaying else {
                bar.transform = CATransform3DMakeScale(1, Self.paused, 1)
                continue
            }
            bar.transform = CATransform3DMakeScale(1, Self.low, 1)
            let animation = CABasicAnimation(keyPath: "transform.scale.y")
            animation.fromValue = Self.low
            animation.toValue = Self.high
            animation.duration = Self.riseDurations[index]
            animation.autoreverses = true // sube y vuelve a bajar
            animation.repeatCount = .infinity
            animation.timeOffset = Self.phases[index] // empieza a mitad de ciclo, desfasada de las otras
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            bar.add(animation, forKey: "bounce")
        }
    }

    /// Como en `PulsingImageNSView`: al esconder y volver a mostrar el panel (pantalla completa) o al mover la
    /// vista de ventana, AppKit puede quitar las animaciones de las capas y las barras se quedaban quietas.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, let isPlaying = state?.isPlaying else { return }
        startAnimations(isPlaying: isPlaying)
    }
}

// MARK: - Logo que "respira"

/// Imagen cuya opacidad sube y baja en bucle mientras `isPulsing` (el logo del agente mientras trabaja).
struct PulsingImage: NSViewRepresentable {
    let image: NSImage?
    let isPulsing: Bool

    func makeNSView(context: Context) -> PulsingImageNSView { PulsingImageNSView() }

    func updateNSView(_ view: PulsingImageNSView, context: Context) {
        view.image = image
        view.setPulsing(isPulsing)
    }
}

final class PulsingImageNSView: NSImageView {
    private var isPulsing = false

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        imageScaling = .scaleProportionallyUpOrDown
        // Que SwiftUI pueda hacerla tan pequeña como quiera (el `.frame` de fuera manda).
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        setContentCompressionResistancePriority(.defaultLow, for: .vertical)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }

    /// El tamaño lo decide SwiftUI, no el de la imagen original.
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric) }

    func setPulsing(_ pulsing: Bool) {
        guard pulsing != isPulsing else { return }
        isPulsing = pulsing
        guard let layer else { return }
        layer.removeAnimation(forKey: "pulse")
        guard pulsing else { return }
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = 1
        animation.toValue = 0.45
        animation.duration = 0.9
        animation.autoreverses = true
        animation.repeatCount = .infinity
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(animation, forKey: "pulse")
    }

    /// AppKit puede rehacer la capa al mover la vista de ventana; entonces se pierde la animación.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard isPulsing else { return }
        isPulsing = false
        setPulsing(true)
    }
}
