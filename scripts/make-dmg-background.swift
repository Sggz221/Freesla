// Uso: swiftc -O scripts/make-dmg-background.swift -o /tmp/make-dmg-background && /tmp/make-dmg-background Design/dmg-background.png
// Genera el fondo de la ventana del instalador .dmg (660x400 pt) en dos resoluciones: <salida>.png (1x) y <salida>@2x.png.
// Capas: azul noche -> azul eléctrico a la derecha -> halo violeta (centro-izquierda) -> resplandor magenta (abajo-izquierda)
// -> atardecer en la parte inferior (sol coral/rosa, horizonte azul oscuro, reflejo en el agua) -> viñeta -> granulado -> flecha.
import AppKit
import CoreGraphics

let W = 660.0, H = 400.0
let outBase = (CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "dmg-background.png")
    .replacingOccurrences(of: ".png", with: "")

// Posiciones de los iconos (centro, en puntos desde arriba-izquierda). Deben coincidir con scripts/make-dmg.sh.
let appCenter = CGPoint(x: 180, y: 175), applicationsCenter = CGPoint(x: 480, y: 175)

let cs = CGColorSpace(name: CGColorSpace.sRGB)!
func hex(_ v: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: cs, components: [CGFloat((v >> 16) & 255) / 255, CGFloat((v >> 8) & 255) / 255, CGFloat(v & 255) / 255, a])!
}

func render(scale: Int) -> CGImage {
    let w = Int(W) * scale, h = Int(H) * scale
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // Coordenadas en puntos con el origen ARRIBA-izquierda.
    ctx.translateBy(x: 0, y: CGFloat(h))
    ctx.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
    ctx.interpolationQuality = .high

    /// Resplandor radial elíptico: color central -> transparente.
    func glow(_ c: CGPoint, rx: CGFloat, ry: CGFloat, stops: [(CGFloat, UInt32, CGFloat)], clip: CGRect? = nil) {
        ctx.saveGState()
        if let clip { ctx.clip(to: clip) }
        let colors = stops.map { hex($0.1, $0.2) } as CFArray
        let locs = stops.map { $0.0 }
        let g = CGGradient(colorsSpace: cs, colors: colors, locations: locs)!
        ctx.translateBy(x: c.x, y: c.y)
        ctx.scaleBy(x: rx, y: ry)
        ctx.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1,
                               options: [.drawsAfterEndLocation])
        ctx.restoreGState()
    }

    // 1) Base: azul casi negro.
    ctx.setFillColor(hex(0x080B20)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
    let base = CGGradient(colorsSpace: cs, colors: [hex(0x0A1030), hex(0x070A1C)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(base, start: .zero, end: CGPoint(x: 0, y: H), options: [])

    // 2) Derecha: predomina el azul eléctrico.
    glow(CGPoint(x: 700, y: 150), rx: 460, ry: 330, stops: [(0, 0x2878F6, 0.95), (0.4, 0x2060E0, 0.62), (0.75, 0x182F83, 0.35), (1, 0x182F83, 0)])
    glow(CGPoint(x: 640, y: 70), rx: 230, ry: 150, stops: [(0, 0x00C8F5, 0.20), (1, 0x00C8F5, 0)])

    // 3) Centro-izquierda: halo violeta.
    glow(CGPoint(x: 20, y: 190), rx: 340, ry: 260, stops: [(0, 0x8246F5, 0.55), (0.5, 0x5436C9, 0.40), (1, 0x5436C9, 0)])

    // 4) Abajo-izquierda: resplandor magenta.
    glow(CGPoint(x: 30, y: 400), rx: 330, ry: 220, stops: [(0, 0xD055D0, 0.95), (0.5, 0xB34CBA, 0.50), (1, 0xB34CBA, 0)])

    // 5) Atardecer en la parte inferior.
    let horizon: CGFloat = 338
    let sky = CGRect(x: 0, y: 0, width: W, height: horizon)
    let water = CGRect(x: 0, y: horizon, width: W, height: H - horizon)
    let sun = CGPoint(x: 330, y: horizon)
    // Laterales: violeta a la derecha (la izquierda ya tiene el magenta).
    glow(CGPoint(x: 660, y: 400), rx: 300, ry: 170, stops: [(0, 0x8246F5, 0.50), (1, 0x8246F5, 0)])
    // Cielo cálido: magenta/violeta ancho -> rosa -> coral -> luz cálida junto al sol.
    glow(sun, rx: 430, ry: 150, stops: [(0, 0xB34CBA, 0.55), (0.6, 0x8246F5, 0.28), (1, 0x8246F5, 0)], clip: sky)
    glow(sun, rx: 250, ry: 95, stops: [(0, 0xE56AAE, 0.80), (0.6, 0xE56AAE, 0.35), (1, 0xE56AAE, 0)], clip: sky)
    glow(sun, rx: 140, ry: 60, stops: [(0, 0xFFAD9D, 0.90), (0.6, 0xFFAD9D, 0.40), (1, 0xFFAD9D, 0)], clip: sky)
    glow(sun, rx: 62, ry: 34, stops: [(0, 0xF9D3C0, 1.00), (0.5, 0xF9D3C0, 0.55), (1, 0xF9D3C0, 0)], clip: sky)
    // Sol: semicírculo recortado por el horizonte.
    ctx.saveGState(); ctx.clip(to: sky)
    ctx.setFillColor(hex(0xF9D3C0, 0.95)); ctx.fillEllipse(in: CGRect(x: sun.x - 22, y: sun.y - 22, width: 44, height: 44))
    ctx.restoreGState()
    // Banda de horizonte azul oscuro.
    let hz = CGGradient(colorsSpace: cs, colors: [hex(0x101A46, 0), hex(0x101A46, 0.95)] as CFArray, locations: [0, 1])!
    ctx.saveGState(); ctx.clip(to: CGRect(x: 0, y: horizon - 7, width: W, height: 7))
    ctx.drawLinearGradient(hz, start: CGPoint(x: 0, y: horizon - 7), end: CGPoint(x: 0, y: horizon), options: [])
    ctx.restoreGState()
    // Agua: azul profundo menos oscuro, con brillo cálido bajo el sol que se apaga hacia abajo.
    let wg = CGGradient(colorsSpace: cs, colors: [hex(0x24307A, 0.97), hex(0x141C52, 0.97), hex(0x0A0F2C, 0.97)] as CFArray, locations: [0, 0.45, 1])!
    ctx.saveGState(); ctx.clip(to: water)
    ctx.drawLinearGradient(wg, start: CGPoint(x: 0, y: horizon), end: CGPoint(x: 0, y: H), options: [])
    // Luz del cielo reflejada: halo ancho rosa/violeta y columna cálida bajo el sol.
    glow(CGPoint(x: sun.x, y: horizon), rx: 330, ry: 70, stops: [(0, 0xB34CBA, 0.45), (0.6, 0x8246F5, 0.20), (1, 0x8246F5, 0)], clip: water)
    glow(CGPoint(x: sun.x, y: horizon), rx: 90, ry: 62, stops: [(0, 0xFFAD9D, 0.70), (0.5, 0xE56AAE, 0.30), (1, 0xE56AAE, 0)], clip: water)
    // Ondas: tiras horizontales suaves y desiguales (pseudoaleatorias con semilla fija) que se rompen y desvanecen con la distancia.
    var seed: UInt64 = 0x5EED
    func rnd() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat((seed >> 33) & 0xFFFF) / 65535 }
    ctx.setShadow(offset: .zero, blur: 2.2, color: hex(0xFFFFFF, 0.0))
    var y = horizon + 2.5
    var row = 0
    while y < H - 1 {
        let t = (y - horizon) / (H - horizon)            // 0 en el horizonte, 1 abajo
        let fade = pow(1 - t, 0.8)
        // Reflejo del sol: segmentos centrados cerca de sun.x, más cortos y partidos al alejarse.
        let segs = 1 + Int(t * 3.2)
        for _ in 0..<segs {
            let bw = (230 - 150 * t) * (0.35 + 0.65 * rnd()) / CGFloat(segs > 1 ? 1.4 : 1)
            let cx = sun.x + (rnd() - 0.5) * (40 + 150 * t)
            let th = 1.1 + 1.6 * (1 - t) * rnd()
            let warm = rnd() < 0.55 * (1 - t)
            let col: UInt32 = warm ? 0xF9C9C0 : (rnd() < 0.5 ? 0x8FA2FF : 0x7B5CF0)
            ctx.setFillColor(hex(col, (warm ? 0.60 : 0.42) * fade))
            ctx.addPath(CGPath(roundedRect: CGRect(x: cx - bw / 2, y: y, width: bw, height: th), cornerWidth: th / 2, cornerHeight: th / 2, transform: nil))
            ctx.fillPath()
        }
        // Ondas tenues repartidas por todo el ancho.
        if row % 2 == 0 {
            let bw = 60 + 160 * rnd(), cx = W * rnd()
            ctx.setFillColor(hex(0x5C74F0, 0.20 * fade))
            ctx.addPath(CGPath(roundedRect: CGRect(x: cx - bw / 2, y: y + 1.5, width: bw, height: 1.2), cornerWidth: 0.6, cornerHeight: 0.6, transform: nil))
            ctx.fillPath()
        }
        y += 3.6 + 3.2 * t; row += 1
    }
    ctx.restoreGState()

    // 6) Viñeta: las esquinas quedan muy oscuras.
    glow(CGPoint(x: W / 2, y: H / 2), rx: W * 0.78, ry: H * 0.98,
         stops: [(0, 0x050711, 0), (0.55, 0x050711, 0), (0.8, 0x050711, 0.60), (1, 0x050711, 0.96)])

    // 7) Granulado monocromo (también evita el banding de los degradados).
    var rng = SystemRandomNumberGenerator()
    var px = [UInt8](repeating: 0, count: w * h * 4)
    for i in 0..<(w * h) {
        let n = UInt8.random(in: 0...255, using: &rng)
        let a = UInt8.random(in: 0...15, using: &rng) // alfa bajo: grano fino y sutil
        let v = UInt8(Int(n) * Int(a) / 255)          // premultiplicado
        px[i * 4] = v; px[i * 4 + 1] = v; px[i * 4 + 2] = v; px[i * 4 + 3] = a
    }
    let grain = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
    ctx.saveGState()
    ctx.scaleBy(x: 1 / CGFloat(scale), y: 1 / CGFloat(scale)) // el grano va en píxeles reales
    ctx.scaleBy(x: 1, y: -1); ctx.translateBy(x: 0, y: -CGFloat(h))
    ctx.setBlendMode(.overlay)
    ctx.draw(grain, in: CGRect(x: 0, y: 0, width: w, height: h))
    ctx.setBlendMode(.screen); ctx.setAlpha(0.35)
    ctx.draw(grain, in: CGRect(x: 0, y: 0, width: w, height: h))
    ctx.restoreGState()

    // 7b) Pastillas claras bajo las etiquetas: Finder pinta el texto en negro, así que necesita fondo claro.
    for c in [appCenter, applicationsCenter] {
        let r = CGRect(x: c.x - 62, y: c.y + 60, width: 124, height: 26)
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: 13, cornerHeight: 13, transform: nil))
        ctx.setFillColor(hex(0xFFFFFF, 0.55)); ctx.fillPath()
    }

    // 8) Flecha: trazo fino, ángulos rectos, extremos y vértices redondeados, blanco con transparencia media.
    let ax0 = appCenter.x + 78, ax1 = applicationsCenter.x - 78, ay = appCenter.y - 6, head: CGFloat = 13
    ctx.setStrokeColor(hex(0xFFFFFF, 0.55)); ctx.setLineWidth(3); ctx.setLineCap(.round); ctx.setLineJoin(.round)
    ctx.move(to: CGPoint(x: ax0, y: ay)); ctx.addLine(to: CGPoint(x: ax1, y: ay))
    ctx.move(to: CGPoint(x: ax1 - head, y: ay - head)); ctx.addLine(to: CGPoint(x: ax1, y: ay)); ctx.addLine(to: CGPoint(x: ax1 - head, y: ay + head))
    ctx.strokePath()

    return ctx.makeImage()!
}

func save(_ img: CGImage, _ path: String, dpi: Double) {
    let rep = NSBitmapImageRep(cgImage: img)
    rep.size = NSSize(width: W, height: H) // 2x: 1320 px declarados como 660 pt
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
save(render(scale: 1), "\(outBase).png", dpi: 72)
save(render(scale: 2), "\(outBase)@2x.png", dpi: 144)
print("OK \(outBase).png y \(outBase)@2x.png")
