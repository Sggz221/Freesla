//
//  FullScreenDetector.swift
//  Freesla
//
//  ¿Hay algo a pantalla completa en esta pantalla? (vídeo, app con el botón verde, presentación, juego)
//
//  macOS no tiene una API pública para preguntarlo, así que miramos la lista de ventanas visibles
//  (`CGWindowListCopyWindowInfo`; para tamaños, capas y dueños no hace falta ningún permiso):
//  - Una ventana que tapa la pantalla entera, barra de menús incluida: presentaciones, juegos y apps
//    a pantalla completa en pantallas sin notch.
//  - En pantallas con notch, las apps a pantalla completa se quedan debajo del notch, a la misma altura
//    que una ventana maximizada. La diferencia es que en pantalla completa macOS esconde la barra de
//    menús (una ventana de capa 24 de "Window Server"): si no está, es pantalla completa.
//

import AppKit

enum FullScreenDetector {
    /// Capa de la barra de menús en la lista de ventanas (kCGMainMenuWindowLevel).
    private static let menuBarLayer = Int(CGWindowLevelForKey(.mainMenuWindow))
    /// Por encima de esta capa están las ventanas del sistema (Dock, barra de menús, nuestro panel...);
    /// las presentaciones y juegos que tapan todo usan capas aún más altas.
    private static let systemLayers = 1...Int(CGWindowLevelForKey(.statusWindow))
    /// Procesos del sistema con ventanas transparentes enormes que no cuentan como pantalla completa.
    private static let ignoredOwners: Set<String> = ["Window Server", "Dock", "WindowManager"]

    static func isFullScreen(on screen: NSScreen) -> Bool {
        guard let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        // Coordenadas de la lista de ventanas: origen arriba a la izquierda de la pantalla principal (al revés que NSScreen).
        let display = CGDisplayBounds(displayID)
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let tolerance: CGFloat = 1

        var menuBarVisible = false
        var coversAll = false // tapa la pantalla entera
        var coversBelowNotch = false // tapa todo menos la franja del notch

        for window in windows {
            guard let layer = window[kCGWindowLayer as String] as? Int,
                  let boundsDict = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else { continue }
            let owner = window[kCGWindowOwnerName as String] as? String ?? ""

            if layer == menuBarLayer && owner == "Window Server" && display.contains(CGPoint(x: bounds.midX, y: bounds.midY)) {
                menuBarVisible = true
                continue
            }
            guard !systemLayers.contains(layer), layer >= 0,
                  window[kCGWindowOwnerPID as String] as? Int32 != ownPID,
                  !ignoredOwners.contains(owner),
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { continue }

            let fillsWidthAndBottom = bounds.minX <= display.minX + tolerance
                && bounds.maxX >= display.maxX - tolerance
                && bounds.maxY >= display.maxY - tolerance
            guard fillsWidthAndBottom else { continue }
            if bounds.minY <= display.minY + tolerance {
                coversAll = true
            } else if screen.safeAreaInsets.top > 0, bounds.minY <= display.minY + screen.safeAreaInsets.top + tolerance {
                coversBelowNotch = true
            }
        }
        return coversAll || (coversBelowNotch && !menuBarVisible)
    }
}
