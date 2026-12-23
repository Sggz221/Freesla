//
//  FreeslaApp.swift
//  Freesla
//
//  Created by Samuel Gómez Gutiérrez on 01/11/2026.
//

import ServiceManagement
import SwiftUI

@main
struct FreeslaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var launchAtLogin = LoginItem.isEnabled
    @AppStorage(Setting.hotKeyLabel.name) private var hotKeyLabel = Setting.hotKeyLabel.fallback
    @AppStorage(Setting.hotKeyEnabled.name) private var hotKeyEnabled = Setting.hotKeyEnabled.fallback
    
    private static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    var body: some Scene {
        
        // "MenuBarIcon" es una imagen "template": macOS usa solo su silueta y la pinta en blanco o negro
        // según el modo claro/oscuro, así que basta una versión del logo.
        MenuBarExtra("Freesla", image: "MenuBarIcon") {
            // Dos textos completos (no "texto" + atajo): concatenar da un `String`, que ya no se traduce.
            Button(hotKeyEnabled ? String(localized: "Expandir / contraer isla  (\(hotKeyLabel))") : String(localized: "Expandir / contraer isla"),
                   systemImage: "rectangle.expand.vertical") {
                appDelegate.toggleIsland()
            }
            Button("Actualizar uso de los agentes", systemImage: "arrow.clockwise") {
                appDelegate.model.claude.refreshUsage(force: true)
                appDelegate.model.codex.refreshUsage(force: true)
            }
            Button("Vaciar estante", systemImage: "trash") {
                appDelegate.model.shelf.clear()
            }
            Toggle("Mantener el Mac despierto", isOn: Binding {
                appDelegate.model.keepAwake.manual != .off
            } set: { enabled in
                enabled ? appDelegate.model.keepAwake.keep(minutes: nil) : appDelegate.model.keepAwake.stop()
            })
            .disabled(appDelegate.model.battery.isLow)
            Toggle("Abrir al iniciar sesión", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, enabled in
                    launchAtLogin = LoginItem.set(enabled) // si macOS lo rechaza, volvemos al estado real
                }
            Divider()
            Button("Ajustes…", systemImage: "gearshape") {
                appDelegate.showSettings()
            }
            .keyboardShortcut(",")
            // Lo que se usa poco, aparte en un submenú para que el menú principal quede corto.
            Menu("Freesla \(Self.version)") {
                Button("Buscar actualizaciones…", systemImage: "arrow.down.circle") {
                    appDelegate.updater?.checkForUpdates()
                }
                Divider()
                Button("Desinstalar Freesla…", systemImage: "xmark.bin") {
                    Uninstaller.confirmAndUninstall(model: appDelegate.model)
                }
            }
            Divider()
            // sender nil (null) porque no importa; atajo ⌘Q (solo con el menú abierto: la app es agent)
            Button("Salir", systemImage: "power") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q")
        }
    }
}
