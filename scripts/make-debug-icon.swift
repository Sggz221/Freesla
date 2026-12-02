// Uso: swift scripts/make-debug-icon.swift
// Genera el icono de las compilaciones Debug (AppIcon-Debug) a partir del de Release (AppIcon): el mismo icono con
// una franja naranja "DEBUG" abajo, para distinguirlas de la instalada en Spotlight, el Dock o el Finder.
// Vuelve a ejecutarlo si cambia el icono de la app.
import AppKit

let assets = URL(fileURLWithPath: "Freesla/Assets.xcassets")
let source = assets.appending(path: "AppIcon.appiconset")
let target = assets.appending(path: "AppIcon-Debug.appiconset")

guard let icon = NSImage(contentsOf: source.appending(path: "icon_1024.png")),
      let cgIcon = icon.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fatalError("No encuentro \(source.path)/icon_1024.png (ejecútalo desde la raíz del repo)")
}

let size = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let full = CGRect(x: 0, y: 0, width: size, height: size)
ctx.draw(cgIcon, in: full)

// Franja: `.sourceAtop` solo pinta donde el icono ya es opaco, así respeta sus esquinas redondeadas.
// (En CoreGraphics la Y crece hacia arriba: la franja va sobre el borde inferior del cuerpo del icono.)
let band = CGRect(x: 0, y: 127, width: size, height: 200)
ctx.saveGState()
ctx.setBlendMode(.sourceAtop)
ctx.setFillColor(CGColor(red: 1, green: 0.55, blue: 0.1, alpha: 1))
ctx.fill(band)
ctx.restoreGState()

// Texto "DEBUG" centrado en la franja.
let ns = NSGraphicsContext(cgContext: ctx, flipped: false)
NSGraphicsContext.current = ns
let text = NSAttributedString(string: "DEBUG", attributes: [
    .font: NSFont.systemFont(ofSize: 120, weight: .heavy),
    .foregroundColor: NSColor.white,
    .kern: 6,
])
let textSize = text.size()
text.draw(at: NSPoint(x: (CGFloat(size) - textSize.width) / 2, y: band.midY - textSize.height / 2 + 6))
NSGraphicsContext.current = nil

let master = ctx.makeImage()!
try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
let masterURL = target.appending(path: "icon_1024.png")
let rep = NSBitmapImageRep(cgImage: master)
try! rep.representation(using: .png, properties: [:])!.write(to: masterURL)

// Resto de tamaños (los mismos archivos y el mismo Contents.json que AppIcon).
for px in [16, 32, 64, 128, 256, 512] {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/sips")
    process.arguments = ["-z", "\(px)", "\(px)", masterURL.path, "--out", target.appending(path: "icon_\(px).png").path]
    process.standardOutput = FileHandle.nullDevice
    try! process.run()
    process.waitUntilExit()
}
try? FileManager.default.removeItem(at: target.appending(path: "Contents.json"))
try! FileManager.default.copyItem(at: source.appending(path: "Contents.json"), to: target.appending(path: "Contents.json"))
print("Listo: \(target.path)")
