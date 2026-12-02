//
//  FullScreenDetector.swift
//  Freesla
//
//  ¿Hay algo a pantalla completa en esta pantalla? (vídeo, app con el botón verde, presentación, juego)
//
//  macOS no tiene una API pública para preguntarlo, así que miramos la lista de ventanas visibles
//  (`CGWindowListCopyWindowInfo`; para tamaños, capas y dueños no hace falta ningún permiso):
//  - Una ventana que tapa la pantalla entera, barra de menús incluida: presentaciones, juegos y apps
//    a pantalla completa en pantallas sin notch. Si es una ventana normal (capa 0), solo cuenta si la barra
//    de menús no se ve: algunas apps maximizadas (Discord) ocupan también su hueco sin estar a pantalla completa.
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
        return isFullScreen(windows: windows, display: CGDisplayBounds(displayID), notchHeight: screen.safeAreaInsets.top,
                            ownPID: ProcessInfo.processInfo.processIdentifier)
    }

    /// La decisión, sin tocar el sistema (los tests le pasan listas de ventanas inventadas).
    /// - Una ventana **por encima** de la barra de menús que tapa la pantalla (presentación, juego): pantalla completa.
    /// - Una ventana **normal** que tapa la pantalla, o todo menos la franja del notch: solo si la barra de menús no
    ///   se ve. Hay apps (Discord, otras de Electron) que al maximizarlas ocupan también el hueco de la barra de menús
    ///   aunque esta siga encima; contarlas como pantalla completa escondía la isla y dejaba de recibir clics.
    static func isFullScreen(windows: [[String: Any]], display: CGRect, notchHeight: CGFloat, ownPID: Int32) -> Bool {
        let tolerance: CGFloat = 1

        var menuBarVisible = false
        var coversAllFromAbove = false // tapa la pantalla entera, barra de menús incluida
        var coversAllBelow = false // tapa la pantalla entera, pero por debajo de la barra de menús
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
                if layer > menuBarLayer { coversAllFromAbove = true } else { coversAllBelow = true }
            } else if notchHeight > 0, bounds.minY <= display.minY + notchHeight + tolerance {
                coversBelowNotch = true
            }
        }
        return coversAllFromAbove || ((coversAllBelow || coversBelowNotch) && !menuBarVisible)
    }
}
