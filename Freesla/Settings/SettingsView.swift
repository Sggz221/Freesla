//
//  SettingsView.swift
//  Freesla
//
//  Ventana de ajustes. Cada control está atado con `@AppStorage` a una clave de `Setting`:
//  al cambiarlo se guarda y, donde hace falta, los servicios lo leen en el siguiente uso.
//

import Carbon.HIToolbox
import SwiftUI

struct SettingsView: View {
    let model: IslandModel
    /// Lo que la vista necesita del AppDelegate, pasado al crearla. (Buscarlo con `NSApp.delegate as? AppDelegate`
    /// no funciona: con `@NSApplicationDelegateAdaptor`, SwiftUI pone su propio objeto como delegado.)
    let updater: AppUpdater?
    let showWelcome: () -> Void

    @State private var launchAtLogin = LoginItem.isEnabled
    /// Lo guarda Sparkle en sus propias preferencias; aquí solo se refleja (se lee al aparecer la vista).
    @State private var automaticUpdates = true
    @AppStorage(Setting.permissionWaitSeconds.name) private var permissionWait = Setting.permissionWaitSeconds.fallback
    @AppStorage(Setting.permissionSound.name) private var permissionSound = Setting.permissionSound.fallback

    @AppStorage(Setting.showMacBattery.name) private var showMacBattery = Setting.showMacBattery.fallback
    @AppStorage(Setting.showBluetoothBattery.name) private var showBluetoothBattery = Setting.showBluetoothBattery.fallback
    @AppStorage(Setting.showClipboard.name) private var showClipboard = Setting.showClipboard.fallback
    @AppStorage(Setting.showTimer.name) private var showTimer = Setting.showTimer.fallback
    @AppStorage(Setting.showAirDrop.name) private var showAirDrop = Setting.showAirDrop.fallback
    @AppStorage(Setting.showSystem.name) private var showSystem = Setting.showSystem.fallback
    @AppStorage(Setting.glassEffect.name) private var glassEffect = Setting.glassEffect.fallback

    @AppStorage(Setting.lowBatteryAutoOpen.name) private var lowBatteryAutoOpen = Setting.lowBatteryAutoOpen.fallback
    @AppStorage(Setting.lowBatteryThreshold.name) private var lowBatteryThreshold = Setting.lowBatteryThreshold.fallback
    @AppStorage(Setting.autoOpenSeconds.name) private var autoOpenSeconds = Setting.autoOpenSeconds.fallback

    @AppStorage(Setting.clipboardLimit.name) private var clipboardLimit = Setting.clipboardLimit.fallback

    @AppStorage(Setting.timerFocusMinutes.name) private var focusMinutes = Setting.timerFocusMinutes.fallback
    @AppStorage(Setting.timerBreakMinutes.name) private var breakMinutes = Setting.timerBreakMinutes.fallback
    @AppStorage(Setting.timerSound.name) private var timerSound = Setting.timerSound.fallback

    @AppStorage(Setting.hotKeyEnabled.name) private var hotKeyEnabled = Setting.hotKeyEnabled.fallback
    @AppStorage(Setting.hotKeyConflict.name) private var hotKeyConflict = Setting.hotKeyConflict.fallback

    var body: some View {
        Form {
            Section("General") {
                Toggle("Abrir al iniciar sesión", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in launchAtLogin = LoginItem.set(enabled) }

                Toggle("Buscar actualizaciones automáticamente", isOn: $automaticUpdates)
                    .onChange(of: automaticUpdates) { _, enabled in
                        updater?.automaticallyChecks = enabled
                    }

                Toggle("Atajo global para expandir la isla", isOn: $hotKeyEnabled)
                if hotKeyEnabled {
                    LabeledContent("Combinación") { HotKeyRecorder() }
                    if hotKeyConflict {
                        Label("macOS no ha podido registrar esa combinación (¿la usa otra app?). Prueba con otra.",
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            }

            Section("Qué se muestra") {
                Toggle("Batería del Mac", isOn: $showMacBattery)
                Toggle("Batería de dispositivos Bluetooth", isOn: $showBluetoothBattery)
                Toggle("Portapapeles", isOn: $showClipboard)
                Toggle("Temporizador", isOn: $showTimer)
                Toggle("Zona AirDrop junto al estante", isOn: $showAirDrop)
                Toggle("Monitor del sistema (CPU, GPU, memoria, red)", isOn: $showSystem)
                Toggle("Efecto cristal en el borde inferior", isOn: $glassEffect)
            }

            Section("Avisos") {
                Toggle("Abrir la isla con batería baja", isOn: $lowBatteryAutoOpen)
                Stepper("Batería baja por debajo del \(lowBatteryThreshold) %", value: $lowBatteryThreshold, in: 10...50, step: 5)
                Stepper("Isla abierta durante \(autoOpenSeconds) s", value: $autoOpenSeconds, in: 3...30)
                Text("Es el tiempo que se queda abierta cuando se abre sola (batería baja o temporizador terminado).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                ForEach(AgentHookInstaller.all, id: \.kind) { installer in
                    AgentIntegrationRow(installer: installer, lastEvent: model.agent.lastEventAt[installer.kind])
                }
                Stepper("Esperar mi respuesta a un permiso \(permissionWait) s", value: $permissionWait, in: 10...90, step: 5)
                    .onChange(of: permissionWait) { _, seconds in AgentHookInstaller.writeWait(seconds: seconds) }
                Toggle("Sonido al llegar un permiso", isOn: $permissionSound)
            } header: {
                Text("Agentes de código")
            } footer: {
                Text("Freesla añade sus hooks a la configuración de cada agente (con una copia del archivo original la primera vez). Si no contestas un permiso a tiempo, o Freesla no está abierto, el agente te lo pregunta en el terminal como siempre. Reinicia las sesiones abiertas para que apliquen los cambios.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Portapapeles") {
                Stepper("Guardar los últimos \(clipboardLimit) textos", value: $clipboardLimit, in: 5...30)
                Button("Vaciar historial", role: .destructive) { model.clipboard.clear() }
            }

            Section("Temporizador") {
                Stepper("Enfoque: \(focusMinutes) min", value: $focusMinutes, in: 1...120)
                Stepper("Descanso: \(breakMinutes) min", value: $breakMinutes, in: 1...60)
                Toggle("Sonido al terminar", isOn: $timerSound)
            }

            Section {
                LabeledContent("Versión", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—")
                Button("Ver la bienvenida", action: showWelcome)
                Button("Desinstalar Freesla…", role: .destructive) { Uninstaller.confirmAndUninstall(model: model) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 620)
        .onAppear {
            launchAtLogin = LoginItem.isEnabled
            automaticUpdates = updater?.automaticallyChecks ?? true
        }
    }
}

/// Un agente de código en ajustes: si está instalado, si sus hooks están puestos y funcionan, y los dos interruptores
/// (estado en la isla y contestar permisos). Cada interruptor escribe en la configuración del agente al cambiarlo.
struct AgentIntegrationRow: View {
    let installer: AgentHookInstaller
    let lastEvent: Date?

    @State private var connected = false
    @State private var permissions = false
    @State private var error: String?

    private var kind: AgentKind { installer.kind }
    private var isInstalled: Bool {
        FileManager.default.fileExists(atPath: installer.settingsURL.deletingLastPathComponent().path)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                AgentLogoImage(kind: kind).frame(width: 16, height: 16)
                Text(kind.displayName).fontWeight(.semibold)
                Spacer()
                status.font(.caption)
            }
            Toggle("Mostrar su estado en la isla", isOn: binding($connected) { try installer.setConnected($0) })
            Toggle("Contestar sus permisos desde la isla", isOn: binding($permissions) { try installer.setAnswersPermissions($0) })
            if installer.needsTrustInAgent && (connected || permissions) {
                Label("Codex solo carga los hooks al empezar una sesión, y no los ejecuta hasta que los aceptas: cierra las sesiones de Codex abiertas, abre una nueva, escribe /hooks y acepta los de Freesla. Solo hace falta una vez.",
                      systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if kind == .codex {
                Text("Codex no tiene «Permitir siempre»: desde la isla solo se puede permitir o denegar cada vez.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 4)
        .onAppear(perform: reload)
    }

    @ViewBuilder
    private var status: some View {
        if !isInstalled {
            Text("No instalado").foregroundStyle(.secondary)
        } else if let lastEvent {
            Text("Último evento \(lastEvent, format: .relative(presentation: .named))").foregroundStyle(.green)
        } else if connected {
            Text("Conectado · sin eventos aún").foregroundStyle(.secondary)
        } else {
            Text("No conectado").foregroundStyle(.secondary)
        }
    }

    /// Un Binding hecho a mano: al cambiar el interruptor escribe en el archivo del agente y, si falla,
    /// muestra el error y vuelve al estado real.
    private func binding(_ state: Binding<Bool>, apply: @escaping (Bool) throws -> Void) -> Binding<Bool> {
        Binding {
            state.wrappedValue
        } set: { value in
            do {
                try apply(value)
                error = nil
            } catch {
                self.error = error.localizedDescription
            }
            reload()
        }
    }

    private func reload() {
        connected = installer.isConnected
        permissions = installer.answersPermissions
    }
}

/// Botón que graba la siguiente combinación de teclas que pulses (exige al menos ⌃, ⌥ o ⌘; Esc cancela).
struct HotKeyRecorder: View {
    @AppStorage(Setting.hotKeyCode.name) private var keyCode = Setting.hotKeyCode.fallback
    @AppStorage(Setting.hotKeyModifiers.name) private var modifiers = Setting.hotKeyModifiers.fallback
    @AppStorage(Setting.hotKeyLabel.name) private var label = Setting.hotKeyLabel.fallback

    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        Button(recording ? String(localized: "Pulsa la combinación… (Esc cancela)") : label) {
            recording ? stop() : start()
        }
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        // Monitor local: ve las teclas que recibe esta ventana (no hace falta ningún permiso).
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) { stop(); return nil }

            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            var carbon = 0
            var symbols = ""
            if flags.contains(.control) { carbon |= controlKey; symbols += "⌃" }
            if flags.contains(.option) { carbon |= optionKey; symbols += "⌥" }
            if flags.contains(.shift) { carbon |= shiftKey; symbols += "⇧" }
            if flags.contains(.command) { carbon |= cmdKey; symbols += "⌘" }
            // Sin ⌃, ⌥ o ⌘ el atajo se activaría al escribir con normalidad.
            guard flags.contains(.control) || flags.contains(.option) || flags.contains(.command) else {
                NSSound.beep()
                return nil
            }

            keyCode = Int(event.keyCode)
            modifiers = carbon
            label = symbols + Self.keyName(for: event)
            stop()
            return nil // la tecla se consume: no llega al resto de la ventana
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private static func keyName(for event: NSEvent) -> String {
        switch Int(event.keyCode) {
        case kVK_Space: "Espacio"
        case kVK_Return: "↩"
        case kVK_Tab: "⇥"
        case kVK_Delete: "⌫"
        case kVK_LeftArrow: "←"
        case kVK_RightArrow: "→"
        case kVK_UpArrow: "↑"
        case kVK_DownArrow: "↓"
        default: event.charactersIgnoringModifiers?.uppercased() ?? "?"
        }
    }
}
