//
//  AppUpdater.swift
//  Freesla
//
//  Actualizaciones automáticas con Sparkle (https://sparkle-project.org).
//
//  Cómo funciona: la app descarga cada cierto tiempo `appcast.xml` (SUFeedURL en Info.plist), un RSS con las
//  versiones publicadas. Si hay una más nueva, la ofrece, descarga su .dmg y la instala.
//  Seguridad: cada .dmg va firmado con una clave EdDSA cuya parte privada solo está en el Llavero de quien
//  publica; la app lleva la pública (SUPublicEDKey) y rechaza cualquier descarga que no case con ella.
//  Además, la app nueva tiene que estar firmada con el mismo certificado de Apple que la instalada.
//  El appcast lo genera `scripts/make-appcast.sh` en cada release (ver CLAUDE.md).
//

import AppKit
import Sparkle

final class AppUpdater {
    /// El controlador "estándar" de Sparkle: trae sus propias ventanas (hay una versión nueva, progreso, reiniciar).
    private let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)

    /// "Buscar actualizaciones…": comprueba ahora y enseña el resultado aunque no haya nada nuevo.
    func checkForUpdates() {
        NSApp.activate() // app sin Dock: sin esto, la ventana de Sparkle podría quedar detrás
        controller.checkForUpdates(nil)
    }

    /// Comprobación automática en segundo plano (Sparkle la hace una vez al día). Se guarda en las preferencias.
    var automaticallyChecks: Bool {
        get { controller.updater.automaticallyChecksForUpdates }
        set { controller.updater.automaticallyChecksForUpdates = newValue }
    }
}
