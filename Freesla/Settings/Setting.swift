//
//  Setting.swift
//  Freesla
//
//  Ajustes del usuario. Cada ajuste es una clave de UserDefaults con su valor por defecto, definidos una sola vez aquí.
//  - Las vistas los leen con `@AppStorage(Setting.x.name)`, que repinta solo al cambiar.
//  - Los servicios los leen con `UserDefaults.standard.value(Setting.x)`.
//  Así no hay que pasar un objeto de ajustes de un lado a otro.
//

import Carbon.HIToolbox
import Foundation
import ServiceManagement

nonisolated struct SettingKey<Value: Sendable>: Sendable {
    let name: String
    let fallback: Value
}

nonisolated enum Setting {
    // Módulos
    static let showMacBattery = SettingKey(name: "showMacBattery", fallback: true)
    static let showBluetoothBattery = SettingKey(name: "showBluetoothBattery", fallback: true)
    static let showClipboard = SettingKey(name: "showClipboard", fallback: true)
    static let showTimer = SettingKey(name: "showTimer", fallback: true)
    static let showAirDrop = SettingKey(name: "showAirDrop", fallback: true)
    /// Franja de cristal (Liquid Glass) en el borde inferior de la isla expandida. Apagada, todo negro (consume menos).
    static let glassEffect = SettingKey(name: "glassEffect", fallback: true)
    /// Categoría Sistema (gráficas de CPU, GPU, memoria y red). Apagada, no se muestrea nada.
    static let showSystem = SettingKey(name: "showSystem", fallback: true)

    // Avisos
    static let lowBatteryAutoOpen = SettingKey(name: "lowBatteryAutoOpen", fallback: true)
    /// % por debajo del cual la batería está "baja". El aviso urgente salta a la mitad (mínimo 5 %).
    static let lowBatteryThreshold = SettingKey(name: "lowBatteryThreshold", fallback: 20)
    /// Segundos que se queda abierta la isla cuando se abre sola (batería baja, temporizador terminado).
    static let autoOpenSeconds = SettingKey(name: "autoOpenSeconds", fallback: 10)

    // Permisos de Claude Code
    /// Segundos que el hook espera tu respuesta antes de dejar que Claude Code pregunte en el terminal.
    static let permissionWaitSeconds = SettingKey(name: "permissionWaitSeconds", fallback: 30)
    static let permissionSound = SettingKey(name: "permissionSound", fallback: true)

    // Portapapeles
    static let clipboardLimit = SettingKey(name: "clipboardLimit", fallback: 10)

    // Temporizador
    static let timerFocusMinutes = SettingKey(name: "timerFocusMinutes", fallback: 25)
    static let timerBreakMinutes = SettingKey(name: "timerBreakMinutes", fallback: 5)
    static let timerCustomMinutes = SettingKey(name: "timerCustomMinutes", fallback: 10)
    static let timerSound = SettingKey(name: "timerSound", fallback: true)

    // Mantener despierto
    /// Que el Mac no se duerma mientras un agente trabaja.
    static let keepAwakeWithAgents = SettingKey(name: "keepAwakeWithAgents", fallback: false)

    // Atajo global (códigos de Carbon; la etiqueta es solo para mostrarla)
    static let hotKeyEnabled = SettingKey(name: "hotKeyEnabled", fallback: true)
    static let hotKeyCode = SettingKey(name: "hotKeyCode", fallback: kVK_ANSI_N)
    static let hotKeyModifiers = SettingKey(name: "hotKeyModifiers", fallback: controlKey | optionKey)
    static let hotKeyLabel = SettingKey(name: "hotKeyLabel", fallback: "⌃⌥N")
    /// Lo escribe el AppDelegate: true si macOS rechazó el atajo (normalmente porque otra app ya lo usa).
    /// La bienvenida del primer arranque ya se mostró (no vuelve a salir sola).
    static let welcomeShown = SettingKey(name: "welcomeShown", fallback: false)
    static let hotKeyConflict = SettingKey(name: "hotKeyConflict", fallback: false)

    static var criticalBatteryThreshold: Int {
        max(5, UserDefaults.standard.value(lowBatteryThreshold) / 2)
    }
}

extension UserDefaults {
    nonisolated func value<Value>(_ key: SettingKey<Value>) -> Value {
        object(forKey: key.name) as? Value ?? key.fallback
    }
}

/// "Abrir al iniciar sesión" (lo usan el menú de la barra y la ventana de ajustes).
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    /// Devuelve el estado real tras intentarlo (por si macOS lo rechaza).
    @discardableResult
    static func set(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                try SMAppService.mainApp.register()
                UserDefaults.standard.set(Bundle.main.bundleURL.path, forKey: "loginItemRegisteredPath")
            } else {
                try SMAppService.mainApp.unregister()
                UserDefaults.standard.removeObject(forKey: "loginItemRegisteredPath")
            }
        } catch {
            NSLog("Freesla: no se pudo cambiar el inicio de sesión: \(error)")
        }
        return isEnabled
    }
}
