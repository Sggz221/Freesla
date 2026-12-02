//
//  AppUpdater.swift
//  Freesla
//
//  Actualizaciones automáticas con Sparkle (https://sparkle-project.org).
//
//  Cómo funciona: la app descarga `appcast.xml` (SUFeedURL en Info.plist), un RSS con las versiones publicadas.
//  Si hay una más nueva, la ofrece, descarga su .dmg y la instala.
//  Seguridad: cada .dmg va firmado con una clave EdDSA cuya parte privada solo está en el Llavero de quien
//  publica; la app lleva la pública (SUPublicEDKey) y rechaza cualquier descarga que no case con ella.
//  Además, la app nueva tiene que estar firmada con el mismo certificado de Apple que la instalada.
//  El appcast lo genera `scripts/make-appcast.sh` en cada release (ver CLAUDE.md).
//

import AppKit
import Sparkle

final class AppUpdater {
    private let updater: SPUUpdater

    init() {
        // En vez del `SPUStandardUpdaterController` de serie, montamos el actualizador con nuestra versión de las
        // ventanas (`FreeslaUserDriver`), que solo cambia los mensajes de error.
        let driver = FreeslaUserDriver(hostBundle: .main, delegate: nil)
        updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: nil)
        do {
            try updater.start()
        } catch {
            NSLog("Freesla: no se pudo arrancar el actualizador: \(error)")
            return
        }
        // Sparkle por sí solo comprueba una vez al día; además, en cada arranque. En segundo plano: solo enseña
        // algo si hay una versión nueva (sin conexión o con GitHub caído, no molesta).
        if updater.automaticallyChecksForUpdates { updater.checkForUpdatesInBackground() }
    }

    /// "Buscar actualizaciones…": comprueba ahora y enseña el resultado aunque no haya nada nuevo.
    func checkForUpdates() {
        NSApp.activate() // app sin Dock: sin esto, la ventana de Sparkle podría quedar detrás
        updater.checkForUpdates()
    }

    /// Comprobación automática en segundo plano. Se guarda en las preferencias.
    var automaticallyChecks: Bool {
        get { updater.automaticallyChecksForUpdates }
        set { updater.automaticallyChecksForUpdates = newValue }
    }
}

/// Las ventanas estándar de Sparkle, con mensajes de error propios: los de serie son genéricos
/// ("An error occurred in retrieving update information") y en inglés.
/// Heredar de una clase de Objective-C y sobrescribir un método es como en C# con `override`.
final class FreeslaUserDriver: SPUStandardUserDriver {
    private static let releasesURL = URL(string: "https://github.com/Sggz221/Freesla/releases")!

    override func showUpdaterError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        let (title, detail, offerDownload) = Self.describe(error as NSError)
        NSApp.activate()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: String(localized: "Aceptar"))
        if offerDownload { alert.addButton(withTitle: String(localized: "Abrir la página de descargas")) }
        if alert.runModal() == .alertSecondButtonReturn { NSWorkspace.shared.open(Self.releasesURL) }
        acknowledgement() // Sparkle espera a esto para dar la comprobación por terminada
    }

    /// Título, explicación y si conviene ofrecer la descarga manual. Los códigos son los de `SUError` (SUErrors.h).
    static func describe(_ error: NSError) -> (String, String, Bool) {
        let offline = (error.userInfo[NSUnderlyingErrorKey] as? NSError)?.domain == NSURLErrorDomain
            || error.domain == NSURLErrorDomain
        guard error.domain == SUSparkleErrorDomain else {
            return (String(localized: "No se pudo buscar actualizaciones"), error.localizedDescription, true)
        }
        // Sin red, el feed (1002, SUAppcastError) o la descarga (2001, SUDownloadError) fallan por eso y no por otra cosa.
        if offline && [1002, 2001].contains(error.code) {
            return (String(localized: "Sin conexión"),
                    String(localized: "No se pudo conectar con GitHub para buscar o descargar la actualización. Comprueba la conexión e inténtalo de nuevo."),
                    false)
        }
        switch error.code {
        case 1000, 1002: // SUAppcastParseError, SUAppcastError
            return (String(localized: "No se pudo consultar si hay versiones nuevas"),
                    String(localized: "La lista de versiones de Freesla (en GitHub) no responde o no se puede leer. Inténtalo más tarde o descarga la última versión a mano."),
                    true)
        case 2001: // SUDownloadError
            return (String(localized: "No se pudo descargar la actualización"), String(localized: "La descarga desde GitHub ha fallado. Inténtalo más tarde o descárgala a mano."), true)
        case 3000, 3001, 3002: // SUUnarchivingError, SUSignatureError, SUValidationError
            return (String(localized: "La actualización no se ha instalado"),
                    String(localized: "La versión descargada no supera la comprobación de firma, así que se ha descartado por seguridad. Descarga la última versión a mano desde GitHub."),
                    true)
        case 1003, 1005: // SURunningFromDiskImageError, SURunningTranslocated
            return (String(localized: "Mueve Freesla a Aplicaciones"),
                    String(localized: "Freesla se está ejecutando desde el .dmg o desde una ubicación temporal y así no se puede actualizar. Arrástrala a la carpeta Aplicaciones y ábrela desde ahí."),
                    false)
        case 4000...4012: // instalación (copiar, permisos, relanzar…)
            return (String(localized: "No se pudo instalar la actualización"),
                    String(localized: "macOS no ha dejado reemplazar la app (\(error.localizedDescription)). Descarga la última versión y sustitúyela a mano."),
                    true)
        default:
            return (String(localized: "No se pudo buscar actualizaciones"), error.localizedDescription, true)
        }
    }
}
