//
//  Uninstaller.swift
//  Freesla
//
//  "Desinstalar Freesla…": deja el Mac como estaba antes de instalarla.
//  Borrar la app no basta: quedan sus hooks en la configuración de los agentes (que seguirían guardando
//  eventos), sus datos en Application Support, sus preferencias y el registro de "Abrir al iniciar sesión".
//

import AppKit

enum Uninstaller {
    /// Pide confirmación y, si se acepta, desinstala y cierra la app.
    static func confirmAndUninstall(model: IslandModel) {
        NSApp.activate() // app sin Dock: sin esto, el aviso podría quedar detrás de otras ventanas
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "¿Desinstalar Freesla?")
        alert.informativeText = """
        Se quitarán sus hooks de Claude Code y Codex (el resto de su configuración no se toca), \
        se desactivará «Abrir al iniciar sesión», se borrarán sus datos y ajustes, y la app irá a la Papelera.
        """
        alert.addButton(withTitle: String(localized: "Desinstalar")).hasDestructiveAction = true
        alert.addButton(withTitle: String(localized: "Cancelar"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let problems = uninstall(model: model)
        if !problems.isEmpty {
            let report = NSAlert()
            report.messageText = String(localized: "Freesla se ha desinstalado, salvo esto:")
            report.informativeText = problems.joined(separator: "\n\n")
            report.runModal()
        }
        NSApp.terminate(nil) // las preferencias se borran al final del cierre (ver `AppDelegate.applicationWillTerminate`)
    }

    /// Hace la desinstalación. Devuelve lo que no se pudo hacer (para contárselo al usuario).
    private static func uninstall(model: IslandModel) -> [String] {
        var problems: [String] = []
        model.nowPlaying.stop() // cierra el adaptador de música

        // 1. Hooks: solo en los agentes cuyo archivo existe (si no, el instalador crearía uno vacío).
        for installer in AgentHookInstaller.all
        where FileManager.default.fileExists(atPath: installer.settingsURL.path) {
            do {
                try installer.setConnected(false)
                try installer.setAnswersPermissions(false)
            } catch {
                problems.append(String(localized: "\(installer.kind.displayName): \(error.localizedDescription) Quita a mano los hooks que mencionan Freesla."))
            }
        }

        // 2. Inicio de sesión.
        if LoginItem.isEnabled && LoginItem.set(false) {
            problems.append(String(localized: "No se pudo quitar «Abrir al iniciar sesión»: quítalo en Ajustes del Sistema → General → Ítems de inicio."))
        }

        // 3. Datos: adaptador de música, scripts de los hooks, eventos y peticiones de permiso; y la caché
        //    (descargas de Sparkle).
        var folders = [URL.applicationSupportDirectory.appending(path: "Freesla", directoryHint: .isDirectory)]
        if let bundleID = Bundle.main.bundleIdentifier {
            folders.append(URL.cachesDirectory.appending(path: bundleID, directoryHint: .isDirectory))
        }
        for folder in folders where FileManager.default.fileExists(atPath: folder.path) {
            do { try FileManager.default.removeItem(at: folder) } catch {
                problems.append(String(localized: "No se pudo borrar \((folder.path as NSString).abbreviatingWithTildeInPath): \(error.localizedDescription)"))
            }
        }

        // 4. La app, a la Papelera (se puede mover aunque esté abierta). Una compilación de Xcode se deja donde está.
        let app = Bundle.main.bundleURL
        if !app.path.contains("/DerivedData/") {
            do { try FileManager.default.trashItem(at: app, resultingItemURL: nil) } catch {
                problems.append(String(localized: "No se pudo mover la app a la Papelera: arrástrala tú desde \(app.deletingLastPathComponent().path)."))
            }
        }

        // 5. Preferencias: se borran al cerrar, porque SwiftUI y AppKit aún guardan cosas mientras la app se cierra.
        isUninstalling = true
        return problems
    }

    /// true tras desinstalar: el AppDelegate borra las preferencias justo antes de salir.
    private(set) static var isUninstalling = false

    static func removePreferences() {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        UserDefaults.standard.removePersistentDomain(forName: bundleID)
    }
}
